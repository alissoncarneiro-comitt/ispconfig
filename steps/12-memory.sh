#!/usr/bin/env bash
# Memoria e paginacao: zram, THP, dirty pages, overcommit (Redis), protecao OOM dos servicos criticos.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
ram=$(ram_mb)

info "zram swap (comprime paginas frias em RAM; evita swap em disco)"
apt_install systemd-zram-generator
zsize=$(( ram / 4 )); [[ $zsize -gt 8192 ]] && zsize=8192; [[ $zsize -lt 512 ]] && zsize=512
cat > /etc/systemd/zram-generator.conf <<CONF
[zram0]
zram-size = ${zsize}
compression-algorithm = zstd
swap-priority = 100
CONF
systemctl daemon-reload
systemctl start systemd-zram-setup@zram0.service 2>/dev/null || warn "zram sobe no proximo boot"

# Sem nenhum swap em disco? cria swapfile de seguranca (prioridade baixa, so p/ estouro)
if [[ -z "$(swapon --show=NAME --noheadings | grep -v zram || true)" ]]; then
  sw=$(( ram / 8 )); [[ $sw -gt 4096 ]] && sw=4096; [[ $sw -lt 1024 ]] && sw=1024
  if [[ ! -f /swapfile ]]; then
    info "Criando /swapfile de ${sw}MB (fallback de baixa prioridade)"
    fallocate -l "${sw}M" /swapfile; chmod 600 /swapfile; mkswap /swapfile >/dev/null
    grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw,pri=-2 0 0' >> /etc/fstab
  fi
  swapon -a || true
fi

info "Transparent Huge Pages = madvise (MariaDB/Redis sofrem com 'always')"
cat > /etc/systemd/system/thp-madvise.service <<'UNIT'
[Unit]
Description=THP madvise (ispconfig-stack)
After=sysinit.target local-fs.target
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'echo madvise > /sys/kernel/mm/transparent_hugepage/enabled; echo madvise > /sys/kernel/mm/transparent_hugepage/defrag'
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload; systemctl enable --now thp-madvise.service

info "sysctl de memoria"
cat > /etc/sysctl.d/99-memory.conf <<'SYS'
# Gerado por ispconfig-stack (steps/12-memory.sh)
# Com zram o swap e barato, mas queremos RAM para page cache/InnoDB: swappiness moderado.
vm.swappiness = 20
vm.page-cluster = 0
vm.vfs_cache_pressure = 50
# Limita "dirty pages" em bytes (percentual em 32GB de RAM = GBs de flush de uma vez)
vm.dirty_background_bytes = 268435456
vm.dirty_bytes = 1073741824
vm.dirty_expire_centisecs = 1500
# Redis: evita falha de fork() no BGSAVE/AOF rewrite
vm.overcommit_memory = 1
vm.max_map_count = 262144
SYS
sysctl --system >/dev/null

info "Protecao OOM: OOM killer mata PHP/workers antes de banco/web"
for u in mariadb:-800 nginx:-500 redis-server:-400 redis-server@cache:-400 redis-server@queue:-400 ssh:-900; do
  svc=${u%%:*}; score=${u##*:}
  install -d "/etc/systemd/system/${svc}.service.d"
  printf '[Service]\nOOMScoreAdjust=%s\n' "$score" > "/etc/systemd/system/${svc}.service.d/oom.conf"
done
for v in $(php_versions_list); do
  install -d "/etc/systemd/system/php${v}-fpm.service.d"
  printf '[Service]\nOOMScoreAdjust=200\n' > "/etc/systemd/system/php${v}-fpm.service.d/oom.conf"
done
systemctl daemon-reload
swapon --show; free -h | head -2
info "Memoria OK (RAM ${ram}MB, zram ${zsize}MB)"
