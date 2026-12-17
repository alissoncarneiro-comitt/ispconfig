#!/usr/bin/env bash
# Grafana por HTTPS em um subdominio proprio (GRAFANA_FQDN), so para ADMIN_IPS, sem abrir porta nova (usa 80/443).
# Vhost proprio em /etc/nginx/conf.d: o ISPConfig nao regenera nem sobrescreve isso (ao contrario do vhost do painel).
# Certificado Let's Encrypt via o acme.sh que o ISPConfig ja instalou. DNS do nome: nuvem CINZA (DNS only) apontando para este servidor.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
[[ -n "${GRAFANA_FQDN:-}" ]] || { info "GRAFANA_FQDN vazio; pulando."; exit 0; }
[[ "$INSTALL_MONITORING" == "y" ]] || { info "INSTALL_MONITORING=n; pulando."; exit 0; }
validate_fqdn "$GRAFANA_FQDN"
[[ -n "$ADMIN_IPS" ]] || err "ADMIN_IPS vazio: nao exponho o Grafana sem restringir por IP."
ACME=/root/.acme.sh/acme.sh
[[ -x "$ACME" ]] || err "acme.sh nao encontrado (passo 20 instala junto com o ISPConfig)."

LOCAL_IP=$(ip -4 route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')
DNS_IP=$(dig +short A "$GRAFANA_FQDN" @1.1.1.1 | tail -1)
[[ "$DNS_IP" == "$LOCAL_IP" ]] || err "DNS de ${GRAFANA_FQDN} = '${DNS_IP:-vazio}', esperado ${LOCAL_IP} (nuvem cinza/DNS only na Cloudflare)."

WEBROOT=/var/www/acme-grafana; CERTDIR=/etc/ssl/grafana
install -d -m 755 "$WEBROOT"; install -d -m 750 "$CERTDIR"
CONF=/etc/nginx/conf.d/91-grafana.conf
ALLOW=""; for ip in $ADMIN_IPS; do ALLOW+="    allow ${ip};"$'\n'; done
tmp=$(mktemp)

# 1) vhost HTTP (desafio ACME + redirecionamento)
cat > "$tmp" <<CONF
server {
    listen 80; listen [::]:80;
    server_name ${GRAFANA_FQDN};
    location /.well-known/acme-challenge/ { root ${WEBROOT}; }
    location / { return 301 https://\$host\$request_uri; }
}
CONF
if [[ ! -s "$CERTDIR/fullchain.pem" ]]; then
  install_dropin "$tmp" "$CONF" "nginx -t" "systemctl reload nginx" || err "vhost HTTP invalido"
  "$ACME" --issue --server letsencrypt -d "$GRAFANA_FQDN" -w "$WEBROOT" --home /root/.acme.sh || err "Let's Encrypt falhou (DNS cinza? porta 80 aberta?)"
  "$ACME" --install-cert -d "$GRAFANA_FQDN" --home /root/.acme.sh \
    --key-file "$CERTDIR/key.pem" --fullchain-file "$CERTDIR/fullchain.pem" --reloadcmd "systemctl reload nginx"
  chmod 600 "$CERTDIR/key.pem"
fi

# 2) vhost HTTPS: so ADMIN_IPS (IP real, vide Cloudflare real-IP) + login do Grafana
cat >> "$tmp" <<CONF

server {
    listen 443 ssl; listen [::]:443 ssl; http2 on;
    server_name ${GRAFANA_FQDN};
    ssl_certificate     ${CERTDIR}/fullchain.pem;
    ssl_certificate_key ${CERTDIR}/key.pem;
${ALLOW}    deny all;
    add_header Strict-Transport-Security "max-age=31536000" always;
    add_header X-Robots-Tag "noindex" always;
    location / {
        proxy_pass http://127.0.0.1:3030;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
CONF
install_dropin "$tmp" "$CONF" "nginx -t" "systemctl reload nginx" || err "vhost HTTPS invalido (revertido)"
rm -f "$tmp"

# 3) Grafana sabe da URL publica (cookies/redirects corretos)
install -d /etc/systemd/system/grafana-server.service.d
printf '[Service]\nEnvironment=GF_SERVER_DOMAIN=%s\nEnvironment=GF_SERVER_ROOT_URL=https://%s/\nEnvironment=GF_SECURITY_COOKIE_SECURE=true\n' \
  "$GRAFANA_FQDN" "$GRAFANA_FQDN" > /etc/systemd/system/grafana-server.service.d/proxy.conf
systemctl daemon-reload; systemctl restart grafana-server

# 4) Renovacao (so este nome; o ISPConfig renova os dos sites dele)
cat > /etc/cron.d/ispconfig-stack-grafana-cert <<CRON
# Renova o certificado do Grafana (acme.sh pula se ainda nao venceu)
17 3 * * * root ${ACME} --renew --ecc -d ${GRAFANA_FQDN} --home /root/.acme.sh >/dev/null 2>&1
CRON
chmod 644 /etc/cron.d/ispconfig-stack-grafana-cert
info "Grafana em https://${GRAFANA_FQDN} (so de: ${ADMIN_IPS}). Login admin/admin na 1a vez: TROQUE a senha."
