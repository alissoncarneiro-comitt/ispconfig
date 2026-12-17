#!/usr/bin/env bash
# Firewall ufw. Idempotente: roda antes E depois do ISPConfig (25-firewall.sh).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
command -v ufw >/dev/null || { apt-get update -qq; apt_install ufw; }

ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null

# Portas publicas
for p in 21/tcp "${FTP_PASV_RANGE/-/:}/tcp"; do ufw allow "$p" >/dev/null; done
if [[ "$CLOUDFLARE_ONLY" == "y" ]]; then
  # 443 so a partir da Cloudflare (lista oficial). A 80 fica ABERTA: o Let's Encrypt (HTTP-01) precisa dela
  # para nomes em nuvem cinza (hostname do servidor, mail). Falha forte para nao abrir/fechar por engano.
  ufw allow 80/tcp >/dev/null
  for fam in ips-v4 ips-v6; do
    list=$(curl -fsS --max-time 20 "https://www.cloudflare.com/${fam}") || err "Nao consegui baixar ${fam} da Cloudflare"
    while read -r cidr; do
      [[ $cidr =~ ^[0-9a-fA-F:.]+/[0-9]+$ ]] || err "CIDR invalido da Cloudflare: $cidr"
      ufw allow from "$cidr" to any port 443 proto tcp >/dev/null
    done <<<"$list"
  done
else
  ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null
fi
if [[ "$INSTALL_MAIL" == "y" ]]; then
  for p in 25 110 143 465 587 993 995; do ufw allow "${p}/tcp" >/dev/null; done
fi
if [[ "$INSTALL_DNS" == "y" ]]; then ufw allow 53/tcp >/dev/null; ufw allow 53/udp >/dev/null; fi

# Administrativas: SSH, painel 8080, apps 8081 (phpMyAdmin)
if [[ -n "$ADMIN_IPS" ]]; then
  for ip in $ADMIN_IPS; do
    ufw allow from "$ip" to any port "$SSH_PORT" proto tcp >/dev/null
    ufw allow from "$ip" to any port 8080 proto tcp >/dev/null
    ufw allow from "$ip" to any port 8081 proto tcp >/dev/null
  done
else
  warn "ADMIN_IPS vazio: SSH, 8080 e 8081 ficam abertos para o mundo."
  ufw allow "${SSH_PORT}/tcp" >/dev/null
  ufw allow 8080/tcp >/dev/null
  ufw allow 8081/tcp >/dev/null
fi
ufw --force enable >/dev/null
ufw status | head -30
