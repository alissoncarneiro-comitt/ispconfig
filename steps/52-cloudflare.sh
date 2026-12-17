#!/usr/bin/env bash
# Cloudflare na frente: restaura o IP real (CF-Connecting-IP) so para conexoes vindas dos ranges oficiais.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
[[ "$CLOUDFLARE" == "y" ]] || { info "CLOUDFLARE=n; pulando."; exit 0; }
DEST=/etc/nginx/conf.d/05-cloudflare-realip.conf
tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
echo "# Gerado por steps/52-cloudflare.sh em $(date -Is) - ranges oficiais da Cloudflare" > "$tmp"
for fam in ips-v4 ips-v6; do
  list=$(curl -fsS --max-time 20 "https://www.cloudflare.com/${fam}") || err "Falha ao baixar ${fam}"
  while read -r cidr; do
    [[ $cidr =~ ^[0-9a-fA-F:.]+/[0-9]+$ ]] || err "CIDR invalido: $cidr"
    echo "set_real_ip_from ${cidr};" >> "$tmp"
  done <<<"$list"
done
printf 'real_ip_header CF-Connecting-IP;\nreal_ip_recursive on;\n' >> "$tmp"
install_dropin "$tmp" "$DEST" "nginx -t" "systemctl reload nginx" || err "nginx -t falhou com os ranges da Cloudflare (revertido)"
# Atualiza semanalmente (os ranges mudam raramente)
echo "0 4 * * 1 root ${ROOT_DIR}/install.sh 52 $([[ $CLOUDFLARE_ONLY == y ]] && echo 15) >> /var/log/ispconfig-stack/cloudflare.log 2>&1" > /etc/cron.d/ispconfig-stack-cloudflare
info "Cloudflare real-IP ok ($(grep -c set_real_ip_from "$DEST") ranges). No DNS da Cloudflare: painel, mail, imap, smtp, ftp = nuvem CINZA (DNS only)."
