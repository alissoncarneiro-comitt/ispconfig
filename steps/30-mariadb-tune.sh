#!/usr/bin/env bash
# Tuning MariaDB calculado pela RAM, em drop-in proprio (nao toca no 50-server.cnf).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

DEST=/etc/mysql/mariadb.conf.d/99-hosting.cnf
ram=$(ram_mb)
bp=$(( ram * DB_RAM_PERCENT / 100 )); [[ $bp -lt 256 ]] && bp=256
# regra pratica: log de redo ~ 1/12 do buffer pool, entre 256M e 2G
log=$(( bp / 12 )); [[ $log -lt 256 ]] && log=256; [[ $log -gt 2048 ]] && log=2048
info "RAM ${ram}MB -> buffer_pool ${bp}M, redo log ${log}M, max_connections ${DB_MAX_CONNECTIONS}"

[[ -f $DEST ]] && cp -a "$DEST" "${DEST}.bak"
cat > "$DEST" <<CNF
# Gerado por ispconfig-stack (steps/30-mariadb-tune.sh) - nao edite; mude config/env e rode de novo.
[mysqld]
bind-address                   = 127.0.0.1
character-set-server           = utf8mb4

# InnoDB (durabilidade total: flush_log_at_trx_commit=1)
innodb_buffer_pool_size        = ${bp}M
innodb_log_file_size           = ${log}M
innodb_log_buffer_size         = 64M
innodb_flush_log_at_trx_commit = 1

# Conexoes / memoria por sessao (valores por-conexao ficam baixos de proposito)
max_connections                = ${DB_MAX_CONNECTIONS}
thread_cache_size              = 64
max_allowed_packet             = 64M
tmp_table_size                 = 64M
max_heap_table_size            = 64M
join_buffer_size               = 1M
sort_buffer_size               = 2M
read_rnd_buffer_size           = 1M
table_open_cache               = 4000
table_definition_cache         = 2000
open_files_limit               = 65535
key_buffer_size                = 32M

performance_schema             = ON
slow_query_log                 = ON
slow_query_log_file            = /var/log/mysql/slow.log
long_query_time                = 2
CNF
install -d -o mysql -g adm -m 0750 /var/log/mysql
systemctl restart mariadb || true
sleep 3
if ! systemctl is-active --quiet mariadb; then
  warn "MariaDB nao subiu com o tuning; revertendo."
  journalctl -u mariadb -n 15 --no-pager >&2 || true
  if [[ -f ${DEST}.bak ]]; then mv "${DEST}.bak" "$DEST"; else rm -f "$DEST"; fi
  systemctl restart mariadb; err "Tuning MariaDB revertido."
fi
rm -f "${DEST}.bak"
mysql_root -e "SELECT @@version, @@innodb_buffer_pool_size/1048576 AS bp_mb, @@max_connections" || warn "nao consegui consultar via debian.cnf"
info "MariaDB tunado."
