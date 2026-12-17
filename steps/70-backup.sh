#!/usr/bin/env bash
# Backup noturno via rclone para um remote CRYPT (dados de clientes nao vao em claro pro Drive).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

if [[ -z "$BACKUP_REMOTE" ]]; then warn "BACKUP_REMOTE vazio; backup remoto nao configurado (pulando)."; exit 0; fi
apt_install rclone
rclone listremotes | grep -qx "${BACKUP_REMOTE%%:*}:" \
  || err "Remote '${BACKUP_REMOTE%%:*}' nao existe. Rode 'rclone config' (tipo crypt sobre drive) e repita."

install -d -m 700 /opt/ispconfig-stack
cat > /opt/ispconfig-stack/backup.sh <<SCRIPT
#!/usr/bin/env bash
set -Eeuo pipefail
exec 9>/var/lock/ispconfig-backup.lock; flock -n 9 || { echo "backup ja em execucao"; exit 0; }
REMOTE="${BACKUP_REMOTE}"; KEEP=${BACKUP_RETENTION_DAYS}; MY=/root/.my.cnf
DAY=\$(date +%F); WORK=\$(mktemp -d /var/tmp/ispbackup.XXXXXX); trap 'rm -rf "\$WORK"' EXIT
# 1) dump de todos os bancos (inclui dbispconfig). Falha forte se nao houver nenhum.
DBS=\$(mysql --defaults-file=\$MY -Nse 'SHOW DATABASES' | grep -Ev '^(information_schema|performance_schema|sys)\$') || true
[[ -n "\$DBS" ]] || { echo "ERRO: nenhum banco listado; abortando sem apagar backups antigos" >&2; exit 1; }
n=0
for db in \$DBS; do
  mysqldump --defaults-file=\$MY --single-transaction --quick --routines --triggers --events "\$db" | zstd -q -T2 > "\$WORK/\$db.sql.zst"
  [[ -s "\$WORK/\$db.sql.zst" ]] || { echo "ERRO: dump vazio: \$db" >&2; exit 1; }
  n=\$((n+1))
done
# 2) configuracao do servidor + redis fila (AOF)
tar -C / -czf "\$WORK/etc.tgz" etc/nginx etc/php etc/mysql etc/letsencrypt etc/fail2ban etc/bind etc/redis usr/local/ispconfig/server/conf-custom 2>/dev/null || [[ \$? -eq 1 ]]
# 3) envia (so /var/backup como origem separada; o WORK fica fora dele)
rclone copy "\$WORK" "\$REMOTE/\$DAY/system" --transfers 4
[[ -d /var/backup ]] && rclone copy /var/backup "\$REMOTE/\$DAY/sites" --transfers 4 --create-empty-src-dirs
# 4) retencao: so depois de tudo ter dado certo
rclone delete "\$REMOTE" --min-age \${KEEP}d --rmdirs
echo "backup \$DAY ok (\$n bancos)"
SCRIPT
chmod 700 /opt/ispconfig-stack/backup.sh
apt_install zstd
echo "0 3 * * * root /opt/ispconfig-stack/backup.sh >> /var/log/ispconfig-stack/backup.log 2>&1" > /etc/cron.d/ispconfig-stack-backup
cat > /etc/logrotate.d/ispconfig-stack <<'LR'
/var/log/ispconfig-stack/*.log { weekly rotate 8 compress missingok notifempty }
LR
info "Backup agendado 03:00 -> ${BACKUP_REMOTE}. Teste: /opt/ispconfig-stack/backup.sh"
