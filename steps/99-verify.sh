#!/usr/bin/env bash
# Verificacao pos-instalacao. Nao altera nada.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
fail=0
ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
bad()  { printf '  \033[31mFALHA\033[0m %s\n' "$*"; fail=1; }
chk()  { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }

info "Servicos"
for s in nginx mariadb redis-server redis-server@queue fail2ban chrony ufw thp-madvise; do chk "$s ativo" systemctl is-active --quiet "$s"; done
for v in $(php_versions_list); do chk "php$v-fpm ativo" systemctl is-active --quiet "php$v-fpm"; done
[[ "$INSTALL_DNS" == "y" ]] && chk "bind9 ativo" systemctl is-active --quiet named
[[ "$INSTALL_MONIT" == "y" ]] && chk "monit ativo" systemctl is-active --quiet monit

info "Configuracao"
chk "nginx -t" nginx -t
for v in $(php_versions_list); do chk "php-fpm$v -t" /usr/sbin/php-fpm$v -t; done
chk "hostname -f = ${SERVER_FQDN}" test "$(hostname -f)" = "$SERVER_FQDN"
chk "ufw ativo" bash -c "ufw status | grep -q 'Status: active'"
chk "MariaDB so em 127.0.0.1" bash -c "! ss -ltn | grep -E '(0\.0\.0\.0|\[::\]):3306'"
chk "Redis so em localhost" bash -c "! ss -ltn | grep -E '(0\.0\.0\.0|\[::\]):6379'"
chk "Redis cache exige senha" bash -c "redis-cli -p 6379 ping 2>&1 | grep -q NOAUTH"
chk "Redis queue exige senha" bash -c "redis-cli -p 6380 ping 2>&1 | grep -q NOAUTH"
chk "zram ativo" bash -c "swapon --show=NAME --noheadings | grep -q zram"
chk "THP = madvise" bash -c "grep -q '\\[madvise\\]' /sys/kernel/mm/transparent_hugepage/enabled"
chk "overcommit_memory=1" test "$(sysctl -n vm.overcommit_memory)" = "1"
chk "BBR ativo" bash -c "sysctl -n net.ipv4.tcp_congestion_control | grep -q bbr"
chk "gzip ativo no nginx -T" bash -c "nginx -T 2>/dev/null | grep -q 'gzip_types'"
if ls /etc/nginx/conf.d/20-brotli.conf >/dev/null 2>&1; then ok "brotli ativo"; else warn "brotli nao instalado (so gzip)"; fi

info "ISPConfig / PHP registrados no painel"
mysql_root -N -e "SELECT CONCAT('  ',name,' -> ',php_fpm_init_script) FROM dbispconfig.server_php" 2>/dev/null \
  || warn "nao consegui ler server_php (confira System > Additional PHP Versions no painel)"

info "Memoria"; free -h | sed 's/^/  /'; swapon --show | sed 's/^/  /'
info "Portas publicas (esperado: 22/80/443/21/53/8080/8081)"
ss -ltnH | awk '$4 !~ /^(127\.|\[::1\])/ {print "  " $4}' | sort -u

info "Cache de browser (cabecalho esperado: Cache-Control/Expires em .css/.js/imagens)"
echo "  Teste: curl -sI -H 'Accept-Encoding: br' https://SEU-SITE/arquivo.css | grep -iE 'content-encoding|cache-control|expires'"
[[ $fail -eq 0 ]] && info "TUDO OK" || err "Existem falhas acima."
