#!/usr/bin/env bash
# RODE NO SERVIDOR ANTIGO (Debian 10 + ISPConfig). Somente leitura nos dados; gera /root/migration-<data>/.
# Uso: sudo bash backup-old-server.sh [DESTINO]    (precisa de espaco livre ~ tamanho de /var/www + bancos)
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo "root"; exit 1; }
OUT="${1:-/root/migration-$(date +%F)}"; mkdir -p "$OUT"/{db,files,config,inventory}; chmod 700 "$OUT"
MY=(mysql --defaults-file=/etc/mysql/debian.cnf)
DUMP=(mysqldump --defaults-file=/etc/mysql/debian.cnf --single-transaction --quick --routines --triggers --events)
say() { echo -e "\n== $* =="; }
command -v zstd >/dev/null || { echo "Instale zstd (apt install zstd)"; exit 1; }
# tar: codigo 1 = "arquivo mudou durante a leitura" (aceitavel); >1 = falha real
safe_tar() { local out=$1; shift; local rc=0; tar --warning=no-file-changed -I 'zstd -T4' -cf "$out" "$@" || rc=$?
  [[ $rc -le 1 ]] || { echo "ERRO tar ($rc): $out" >&2; exit 1; }; [[ -s $out ]] || { echo "ERRO: vazio: $out" >&2; exit 1; }; }

say "Inventario"
{ cat /etc/os-release; uname -r; free -h; df -hT /; ip -br a; } > "$OUT/inventory/system.txt"
grep -E "ISPC_APP_VERSION" /usr/local/ispconfig/interface/lib/config.inc.php > "$OUT/inventory/ispconfig-version.txt" || true
"${MY[@]}" -e "SELECT domain,type,php,system_user,ip_address,ssl,server_id,active FROM dbispconfig.web_domain ORDER BY domain" > "$OUT/inventory/sites-php.tsv" || true
"${MY[@]}" -e "SELECT php,COUNT(*) sites FROM dbispconfig.web_domain WHERE type='vhost' GROUP BY php" > "$OUT/inventory/php-usage.tsv" || true
"${MY[@]}" -e "SELECT origin,active FROM dbispconfig.dns_soa" > "$OUT/inventory/dns-zones.tsv" || true
"${MY[@]}" -e "SELECT table_schema db, ROUND(SUM(data_length+index_length)/1048576) mb FROM information_schema.tables GROUP BY 1 ORDER BY 2 DESC" > "$OUT/inventory/db-sizes.tsv" || true
"${MY[@]}" -e "SELECT username,dir FROM dbispconfig.ftp_user" > "$OUT/inventory/ftp-users.tsv" || true
(crontab -l; ls -la /etc/cron.d) > "$OUT/inventory/cron.txt" 2>&1 || true
(docker ps -a --format '{{.Names}}\t{{.Image}}\t{{.Ports}}'; pm2 list) > "$OUT/inventory/docker-pm2.txt" 2>&1 || true
dpkg -l | awk '/^ii/{print $2,$3}' > "$OUT/inventory/packages.txt"

say "Bancos (um dump por banco, zstd)"
for db in $("${MY[@]}" -Nse 'SHOW DATABASES' | grep -Ev '^(information_schema|performance_schema|sys)$'); do
  echo "  $db"; "${DUMP[@]}" "$db" | zstd -q -T4 > "$OUT/db/$db.sql.zst"
  [[ -s "$OUT/db/$db.sql.zst" ]] || { echo "ERRO: dump vazio: $db" >&2; exit 1; }
done
"${MY[@]}" -Nse "SELECT CONCAT('SHOW GRANTS FOR ''',user,'''@''',host,''';') FROM mysql.user WHERE user NOT IN ('root','mariadb.sys','mysql','')" \
  | "${MY[@]}" -N | sed 's/$/;/' > "$OUT/db/grants.sql" || true

say "Arquivos dos sites"
safe_tar "$OUT/files/var-www.tar.zst" -C / var/www
[[ -d /var/backup ]] && safe_tar "$OUT/files/var-backup.tar.zst" -C / var/backup
# fora do /var/www: homes, /opt, /root, apps PM2/Node, volumes Docker
for d in home opt root var/lib/docker/volumes; do
  [[ -d /$d ]] && safe_tar "$OUT/files/$(echo "$d" | tr / _).tar.zst" -C / --exclude='root/migration-*' --exclude='opt/containerd' "$d" || true
done

say "Configuracao (DNS, certificados, ISPConfig, nginx, php)"
for d in etc/nginx etc/php etc/bind var/lib/bind etc/letsencrypt root/.acme.sh usr/local/ispconfig/server/conf-custom etc/pure-ftpd etc/fail2ban etc/mysql var/spool/cron; do
  [[ -e /$d ]] && safe_tar "$OUT/config/$(echo "$d" | tr / _).tar.zst" -C / "$d" || true
done
cp -a /usr/local/ispconfig/interface/lib/config.inc.php "$OUT/config/ispconfig-interface-config.inc.php" 2>/dev/null || true

say "Checksums"
(cd "$OUT" && find . -type f ! -name SHA256SUMS -print0 | xargs -0 sha256sum > SHA256SUMS)
du -sh "$OUT"; echo "Pronto: $OUT. COPIE PARA FORA DESTE SERVIDOR (disco unico, sem RAID) e valide: sha256sum -c SHA256SUMS"
