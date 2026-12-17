#!/usr/bin/env bash
# Firewall ufw. Idempotente: roda antes E depois do ISPConfig (25-firewall.sh).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
command -v ufw >/dev/null || { apt-get update -qq; apt_install ufw; }

ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null

# Portas publicas
for p in 80/tcp 443/tcp 21/tcp "${FTP_PASV_RANGE/-/:}/tcp"; do ufw allow "$p" >/dev/null; done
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
