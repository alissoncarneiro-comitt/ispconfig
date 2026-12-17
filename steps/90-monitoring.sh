#!/usr/bin/env bash
# Prometheus + exporters (pacotes Debian) + Grafana (repo oficial). TUDO em 127.0.0.1.
# Acesso ao Grafana: tunel SSH  ssh -L 3030:127.0.0.1:3030 usuario@servidor  -> http://localhost:3030
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
[[ "$INSTALL_MONITORING" == "y" ]] || { info "INSTALL_MONITORING=n; pulando."; exit 0; }

apt_install prometheus prometheus-node-exporter prometheus-mysqld-exporter prometheus-nginx-exporter prometheus-redis-exporter

# --- usuario do mysqld_exporter (idempotente: senha regravada a cada execucao) ---
EXPPW=$(openssl rand -hex 16)
mysql_root -e "CREATE USER IF NOT EXISTS 'exporter'@'localhost' IDENTIFIED BY '${EXPPW}' WITH MAX_USER_CONNECTIONS 3;
  ALTER USER 'exporter'@'localhost' IDENTIFIED BY '${EXPPW}' WITH MAX_USER_CONNECTIONS 3;
  GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'localhost'; FLUSH PRIVILEGES;"
printf '[client]\nuser=exporter\npassword=%s\nhost=127.0.0.1\n' "$EXPPW" > /etc/prometheus/mysqld-exporter.cnf
chown root:prometheus /etc/prometheus/mysqld-exporter.cnf; chmod 640 /etc/prometheus/mysqld-exporter.cnf

# --- senha do Redis cache para o redis exporter ---
RPW=$(awk '/^requirepass /{print $2}' /etc/redis/redis-cache.conf 2>/dev/null | head -1 || true)
install -d /etc/systemd/system/prometheus-redis-exporter.service.d
printf 'REDIS_PASSWORD=%s\n' "${RPW}" > /etc/prometheus/redis-exporter.env
chown root:prometheus /etc/prometheus/redis-exporter.env; chmod 640 /etc/prometheus/redis-exporter.env
printf '[Service]\nEnvironmentFile=/etc/prometheus/redis-exporter.env\n' > /etc/systemd/system/prometheus-redis-exporter.service.d/env.conf

# --- tudo em localhost ---
echo 'ARGS="--web.listen-address=127.0.0.1:9090 --storage.tsdb.retention.time=30d"' > /etc/default/prometheus
echo 'ARGS="--web.listen-address=127.0.0.1:9100"' > /etc/default/prometheus-node-exporter
echo 'ARGS="--config.my-cnf=/etc/prometheus/mysqld-exporter.cnf --web.listen-address=127.0.0.1:9104"' > /etc/default/prometheus-mysqld-exporter
echo 'ARGS="--nginx.scrape-uri=http://127.0.0.1:8088/nginx_status --web.listen-address=127.0.0.1:9113"' > /etc/default/prometheus-nginx-exporter
echo 'ARGS="--redis.addr=redis://127.0.0.1:6381 --web.listen-address=127.0.0.1:9121"' > /etc/default/prometheus-redis-exporter

[[ -f /etc/prometheus/prometheus.yml.orig ]] || cp -a /etc/prometheus/prometheus.yml /etc/prometheus/prometheus.yml.orig
cat > /etc/prometheus/prometheus.yml <<'YML'
global:
  scrape_interval: 30s
  evaluation_interval: 30s
scrape_configs:
  - job_name: prometheus
    static_configs: [{ targets: ['127.0.0.1:9090'] }]
  - job_name: node
    static_configs: [{ targets: ['127.0.0.1:9100'] }]
  - job_name: mysql
    static_configs: [{ targets: ['127.0.0.1:9104'] }]
  - job_name: nginx
    static_configs: [{ targets: ['127.0.0.1:9113'] }]
  - job_name: redis
    static_configs: [{ targets: ['127.0.0.1:9121'] }]
YML

# --- Grafana (repo oficial, chave em keyring) ---
install -d -m 755 /etc/apt/keyrings
curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor --yes -o /etc/apt/keyrings/grafana.gpg
echo 'deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main' > /etc/apt/sources.list.d/grafana.list
apt-get update -qq; apt_install grafana
# /etc/default/grafana-server do pacote define DATA_DIR/LOG_DIR etc.: nao sobrescrever (restaura se ja foi estragado)
if ! grep -q '^GRAFANA_USER' /etc/default/grafana-server 2>/dev/null; then
  gtmp=$(mktemp -d); ( cd "$gtmp" && apt-get download grafana >/dev/null 2>&1 \
    && dpkg-deb --fsys-tarfile grafana_*.deb | tar -xO ./etc/default/grafana-server > /etc/default/grafana-server ) || warn "nao restaurou /etc/default/grafana-server"
  rm -rf "$gtmp"
fi
install -d /etc/systemd/system/grafana-server.service.d
printf '[Service]\nEnvironment=GF_SERVER_HTTP_ADDR=127.0.0.1\nEnvironment=GF_SERVER_HTTP_PORT=3030\n' > /etc/systemd/system/grafana-server.service.d/local.conf
install -d /etc/grafana/provisioning/datasources
cat > /etc/grafana/provisioning/datasources/prometheus.yaml <<'YML'
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    url: http://127.0.0.1:9090
    isDefault: true
YML

systemctl daemon-reload
systemctl enable --now prometheus prometheus-node-exporter prometheus-mysqld-exporter prometheus-nginx-exporter prometheus-redis-exporter grafana-server
systemctl restart prometheus prometheus-node-exporter prometheus-mysqld-exporter prometheus-nginx-exporter prometheus-redis-exporter grafana-server
info "Monitoring OK (localhost). Grafana: tunel SSH p/ 3030 (admin/admin -> troque). Dashboards sugeridos (Import por ID): 1860 node, 14057 mysql, 12708 nginx, 763 redis."
