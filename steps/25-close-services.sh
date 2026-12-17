#!/usr/bin/env bash
# Fecha no proprio servico o que o ISPConfig deixa escutando em todas as interfaces (o ufw ja bloqueia,
# aqui e a 2a camada): Monit web (2812), Managesieve (4190) e bind9 (53). Idempotente.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

# Monit: web UI so em localhost (acesso: ssh -L 2812:127.0.0.1:2812)
if [[ -f /etc/monit/conf-available/webui ]]; then
  grep -q 'use address' /etc/monit/conf-available/webui \
    || sed -i 's/^set httpd port 2812 and/set httpd port 2812 and\n    use address 127.0.0.1/' /etc/monit/conf-available/webui
  monit -t && systemctl restart monit
fi

# Dovecot 2.4 so le conf.d/99-ispconfig-custom-config.conf (20-managesieve.conf e ignorado). A chave e 'listen'.
if command -v doveconf >/dev/null; then
  f=/etc/dovecot/conf.d/99-ispconfig-custom-config.conf
  if ! grep -q 'ispconfig-stack: Sieve' "$f" 2>/dev/null; then
    cp -a "$f" "$f.bak" 2>/dev/null || true
    cat >> "$f" <<'CONF'

# ispconfig-stack: Sieve so em localhost (o webmail usa 127.0.0.1)
service managesieve-login {
  inet_listener sieve {
    listen = 127.0.0.1, ::1
    port = 4190
  }
}
CONF
    if doveconf -n >/dev/null 2>&1; then systemctl restart dovecot
    else warn "dovecot: config invalida, revertendo"; mv -f "$f.bak" "$f" 2>/dev/null || rm -f "$f"; fi
  fi
fi

# bind9: so localhost (este servidor nao serve DNS; INSTALL_DNS=n)
if [[ "${INSTALL_DNS:-n}" != "y" && -f /etc/bind/named.conf.options ]]; then
  cat > /etc/bind/named.conf.options <<'CONF'
options {
	directory "/var/cache/bind";
	listen-on { 127.0.0.1; };
	listen-on-v6 { ::1; };
	allow-query { localhost; };
	allow-recursion { localhost; };
	allow-transfer { none; };
};
CONF
  named-checkconf && systemctl restart named
fi
info "Monit/Sieve/DNS restritos a localhost"
