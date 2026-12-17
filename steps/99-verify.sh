#!/usr/bin/env bash
# Verificacao pos-instalacao. Nao altera nada.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
fail=0
ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
bad()  { printf '  \033[31mFALHA\033[0m %s\n' "$*"; fail=1; }
chk()  { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }

info "Servicos"
for s in nginx mariadb redis-server redis-server@cache redis-server@queue fail2ban chrony ufw thp-madvise; do chk "$s ativo" systemctl is-active --quiet "$s"; done
for v in $(php_versions_list); do chk "php$v-fpm ativo" systemctl is-active --quiet "php$v-fpm"; done
[[ "$INSTALL_DNS" == "y" ]] && chk "bind9 ativo" systemctl is-active --quiet named
[[ "$INSTALL_MONIT" == "y" ]] && chk "monit ativo" systemctl is-active --quiet monit
if [[ "$INSTALL_MAIL" == "y" ]]; then for s in postfix dovecot rspamd; do chk "$s ativo" systemctl is-active --quiet "$s"; done; fi
chk "Monit(2812)/Sieve(4190) so em localhost" bash -c "! ss -ltnH | awk '{print \$4}' | grep -E '^(0\\.0\\.0\\.0|\\[::\\]|[0-9.]+):(2812|4190)$' | grep -vE '^(127\\.0\\.0\\.1|\\[::1\\]):'"
[[ "$INSTALL_DNS" != "y" ]] && chk "bind9 (53) so em localhost" bash -c "! ss -lntuH | awk '{print \$5}' | grep -E ':53$' | grep -vE '^(127\\.0\\.0\\.1|\\[::1\\]):'"
[[ "$INSTALL_DOCKER" == "y" ]] && chk "docker ativo" systemctl is-active --quiet docker
[[ "$INSTALL_PM2" == "y" ]] && chk "pm2 habilitado no boot (sobe com o 1o app salvo)" systemctl is-enabled --quiet pm2-pm2app
if [[ "$INSTALL_MONITORING" == "y" ]]; then for s in prometheus prometheus-node-exporter prometheus-mysqld-exporter prometheus-nginx-exporter prometheus-redis-exporter grafana-server; do chk "$s ativo" systemctl is-active --quiet "$s"; done
  chk "monitoring so em localhost" bash -c "! ss -ltnH | awk '{print \$4}' | grep -E '^(0\\.0\\.0\\.0|\\[::\\]|\\*):(9090|9100|9104|9113|9121|3030)\$'"; fi
[[ -n "$GRAFANA_FQDN" ]] && chk "Grafana HTTPS responde (403 de fora do ADMIN_IPS = restricao ok)" bash -c "curl -sk -m 8 -o /dev/null -w '%{http_code}' --resolve ${GRAFANA_FQDN}:443:127.0.0.1 https://${GRAFANA_FQDN}/ | grep -qE '^(302|403)'"
[[ "$CLOUDFLARE" == "y" ]] && chk "Cloudflare real-IP configurado" test -s /etc/nginx/conf.d/05-cloudflare-realip.conf

info "Configuracao"
chk "nginx -t" nginx -t
for v in $(php_versions_list); do chk "php-fpm$v -t" /usr/sbin/php-fpm$v -t; done
chk "hostname -f = ${SERVER_FQDN}" test "$(hostname -f)" = "$SERVER_FQDN"
chk "ufw ativo" bash -c "ufw status | grep -q 'Status: active'"
chk "MariaDB so em 127.0.0.1" bash -c "! ss -ltn | grep -E '(0\.0\.0\.0|\[::\]):3306'"
chk "Redis so em localhost" bash -c "! ss -ltn | grep -E '(0\.0\.0\.0|\[::\]):(6379|6380|6381)'"
chk "Redis cache exige senha" bash -c "redis-cli -p 6381 ping 2>&1 | grep -q NOAUTH"
chk "Redis queue exige senha" bash -c "redis-cli -p 6380 ping 2>&1 | grep -q NOAUTH"
chk "zram ativo" bash -c "swapon --show=NAME --noheadings | grep -q zram"
chk "THP = madvise" bash -c "grep -q '\\[madvise\\]' /sys/kernel/mm/transparent_hugepage/enabled"
chk "overcommit_memory=1" test "$(sysctl -n vm.overcommit_memory)" = "1"
chk "cron ativo" systemctl is-active --quiet cron
chk "crontab do ISPConfig (server.sh)" bash -c "crontab -l 2>/dev/null | grep -q ispconfig/server/server.sh"
chk "sysstat ativo" systemctl is-active --quiet sysstat
chk "irqbalance ativo" systemctl is-active --quiet irqbalance
chk "rp_filter=2" test "$(sysctl -n net.ipv4.conf.all.rp_filter)" = "2"
chk "nofile global 65535" bash -c "systemctl show -p DefaultLimitNOFILE | grep -q 65535"
chk "BBR ativo" bash -c "sysctl -n net.ipv4.tcp_congestion_control | grep -q bbr"
chk "gzip ativo no nginx -T" bash -c "nginx -T 2>/dev/null | grep -q 'gzip_types'"
if ls /etc/nginx/conf.d/20-brotli.conf >/dev/null 2>&1; then ok "brotli ativo"; else warn "brotli nao instalado (so gzip)"; fi

info "ISPConfig / PHP registrados no painel"
mysql_root -N -e "SELECT CONCAT('  ',name,' -> ',php_fpm_init_script) FROM dbispconfig.server_php" 2>/dev/null \
  || warn "nao consegui ler server_php (confira System > Additional PHP Versions no painel)"

info "Memoria"; free -h | sed 's/^/  /'; swapon --show | sed 's/^/  /'
if [[ "$INSTALL_DOCKER" == "y" ]] && command -v docker >/dev/null; then
  pub=$(docker ps --format '{{.Names}} {{.Ports}}' | grep -E '(0\.0\.0\.0|\[::\]):[0-9]+->' || true)
  if [[ -n "$pub" ]]; then warn "Containers com porta aberta ao mundo (ufw NAO protege): $pub"; fi
fi
info "Portas publicas (esperado: 22/80/443/21/53/8080/8081 + mail 25/110/143/465/587/993/995)"
ss -ltnH | awk '$4 !~ /^(127\.|\[::1\])/ {print "  " $4}' | sort -u

info "Cache de browser (cabecalho esperado: Cache-Control/Expires em .css/.js/imagens)"
echo "  Teste: curl -sI -H 'Accept-Encoding: br' https://SEU-SITE/arquivo.css | grep -iE 'content-encoding|cache-control|expires'"
[[ $fail -eq 0 ]] && info "TUDO OK" || err "Existem falhas acima."
