#!/usr/bin/env bash
# Redis integrado: 2 instancias locais, ambas com senha.
#   cache : 127.0.0.1:6379  allkeys-lru, SEM persistencia  (object cache, sessoes, rate limit)
#   queue : 127.0.0.1:6380  noeviction + AOF               (Laravel queues/Horizon, jobs que nao podem sumir)
# Senhas geradas e guardadas em /root/.ispconfig-credentials.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
apt_install redis-server openssl

getpw() { # reaproveita senha existente (idempotente)
  local conf=$1 pw=""
  [[ -f $conf ]] && pw=$(awk '/^requirepass /{print $2}' "$conf" | head -1)
  echo "${pw:-$(openssl rand -hex 24)}"
}
CACHE_PW=$(getpw /etc/redis/local.conf)
QUEUE_PW=$(getpw /etc/redis/redis-queue.conf)

# ---- instancia CACHE (servico redis-server padrao) ----
cat > /etc/redis/local.conf <<CONF
# ispconfig-stack: cache
bind 127.0.0.1 -::1
protected-mode yes
port 6379
requirepass ${CACHE_PW}
maxmemory ${REDIS_MAXMEMORY}
maxmemory-policy allkeys-lru
save ""
appendonly no
CONF
chown redis:redis /etc/redis/local.conf; chmod 640 /etc/redis/local.conf
grep -qF 'include /etc/redis/local.conf' /etc/redis/redis.conf || echo 'include /etc/redis/local.conf' >> /etc/redis/redis.conf

# ---- instancia QUEUE (redis-server@queue) ----
install -d -o redis -g redis -m 750 /var/lib/redis/queue
cat > /etc/redis/redis-queue.conf <<CONF
# ispconfig-stack: filas (persistente)
bind 127.0.0.1 -::1
protected-mode yes
port 6380
requirepass ${QUEUE_PW}
dir /var/lib/redis/queue
maxmemory ${REDIS_QUEUE_MAXMEMORY}
maxmemory-policy noeviction
appendonly yes
appendfsync everysec
save 900 1
CONF
chown redis:redis /etc/redis/redis-queue.conf; chmod 640 /etc/redis/redis-queue.conf

systemctl enable redis-server "redis-server@queue"
systemctl restart redis-server "redis-server@queue"
sleep 2
REDISCLI_AUTH="$CACHE_PW" redis-cli -p 6379 ping | grep -q PONG || err "Redis cache nao respondeu"
REDISCLI_AUTH="$QUEUE_PW" redis-cli -p 6380 ping | grep -q PONG || err "Redis queue nao respondeu"

# Credenciais (substitui bloco anterior, mantem o resto do arquivo)
touch "$CRED_FILE"; chmod 600 "$CRED_FILE"
sed -i -E '/^Redis (cache|queue)/d' "$CRED_FILE"
{ echo "Redis cache  127.0.0.1:6379 password: ${CACHE_PW}"
  echo "Redis queue  127.0.0.1:6380 password: ${QUEUE_PW}"; } >> "$CRED_FILE"

# Extensao PHP + igbinary (serializador menor/mais rapido p/ cache)
for v in $(php_versions_list); do
  for e in redis igbinary msgpack; do pkg_available "php${v}-${e}" && apt_install "php${v}-${e}" || true; done
done
info "Redis OK. Laravel .env:  CACHE_STORE=redis SESSION_DRIVER=redis QUEUE_CONNECTION=redis  REDIS_HOST=127.0.0.1  REDIS_PASSWORD=<cache>  REDIS_PORT=6379"
info "Filas em instancia propria: defina uma conexao 'queue' em config/database.php com porta 6380 e a senha da fila. Prefixo por site: REDIS_PREFIX=<dominio>_"
