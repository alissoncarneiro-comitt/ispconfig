#!/usr/bin/env bash
# Site padrao (catch-all) nas portas 80/443: pagina 404 neutra para hosts sem vhost.
# Sem isso, um dominio ainda sem bloco 443 cai no primeiro server 443 carregado (ex.: Grafana).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
DEST=/etc/nginx/conf.d/06-default-site.conf
WEBROOT=/var/www/default-error
CERTDIR=/etc/ssl/default-site

install -d -m 0755 "$WEBROOT" "$CERTDIR"
install -m 0644 "${ROOT_DIR}/nginx/error-pages/default.html" "${WEBROOT}/index.html"

# Certificado autoassinado: so serve para hosts desconhecidos (nenhum visitante legitimo cai aqui).
if [[ ! -s ${CERTDIR}/default.key ]]; then
  openssl req -x509 -nodes -newkey rsa:2048 -days 3650 -subj "/CN=default.invalid" \
    -keyout "${CERTDIR}/default.key" -out "${CERTDIR}/default.crt" 2>/dev/null
  chmod 600 "${CERTDIR}/default.key"
fi

# O site padrao do Debian tambem usa default_server na 80: duas declaracoes quebram o nginx -t.
if [[ -e /etc/nginx/sites-enabled/default ]]; then
  install -d /root/ispconfig-stack-backup
  mv /etc/nginx/sites-enabled/default /root/ispconfig-stack-backup/nginx-sites-enabled-default.disabled
fi

install_dropin "${ROOT_DIR}/nginx/conf.d/06-default-site.conf" "$DEST" "nginx -t" "systemctl reload nginx" \
  || err "nginx -t falhou com o site padrao (revertido)"
info "Site padrao ativo: hosts desconhecidos recebem a pagina 404 de ${WEBROOT}."
