#!/usr/bin/env bash
# Redis das aplicacoes: 2 instancias locais NOVAS, ambas com senha. A instancia padrao (127.0.0.1:6379,
# criada pelo ISPConfig para o Rspamd) NAO e tocada: mexer nela (senha/eviction/persistencia) quebraria o filtro de spam.
#   cache : 127.0.0.1:6381  allkeys-lru, SEM persistencia  (object cache, sessoes, rate limit)   redis-server@cache
#   queue : 127.0.0.1:6380  noeviction + AOF               (Laravel queues/Horizon)               redis-server@queue
# Senhas geradas e guardadas em /root/.ispconfig-credentials.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
apt_install redis-server openssl

getpw() { # reaproveita senha existente (idempotente)
  local conf=$1 pw=""
  [[ -f $conf ]] && pw=$(awk '/^requirepass /{print $2}' "$conf" | head -1)
  echo "${pw:-$(openssl rand -hex 24)}"
}
CACHE_PW=$(getpw /etc/redis/redis-cache.conf)
QUEUE_PW=$(getpw /etc/redis/redis-queue.conf)

install -d -o redis -g redis -m 750 /var/lib/redis/cache /var/lib/redis/queue

cat > /etc/redis/redis-cache.conf <<CONF
# ispconfig-stack: cache (volatil)
bind 127.0.0.1 -::1
protected-mode yes
port 6381
requirepass ${CACHE_PW}
dir /var/lib/redis/cache
maxmemory ${REDIS_MAXMEMORY}
maxmemory-policy allkeys-lru
save ""
appendonly no
CONF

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
chown redis:redis /etc/redis/redis-cache.conf /etc/redis/redis-queue.conf; chmod 640 /etc/redis/redis-cache.conf /etc/redis/redis-queue.conf

# Instancia padrao (Rspamd) fica como esta; so garante que continua ativa
systemctl enable --now redis-server >/dev/null 2>&1 || true
for i in cache queue; do   # protecao OOM tambem nas instancias novas (o passo 12 ja rodou antes delas existirem)
  install -d "/etc/systemd/system/redis-server@${i}.service.d"
  printf '[Service]\nOOMScoreAdjust=-400\n' > "/etc/systemd/system/redis-server@${i}.service.d/oom.conf"
done
systemctl daemon-reload
systemctl enable "redis-server@cache" "redis-server@queue"
systemctl restart "redis-server@cache" "redis-server@queue"
sleep 2
REDISCLI_AUTH="$CACHE_PW" redis-cli -p 6381 ping | grep -q PONG || err "Redis cache nao respondeu"
REDISCLI_AUTH="$QUEUE_PW" redis-cli -p 6380 ping | grep -q PONG || err "Redis queue nao respondeu"

# Credenciais (substitui bloco anterior, mantem o resto do arquivo)
touch "$CRED_FILE"; chmod 600 "$CRED_FILE"
sed -i -E '/^Redis (cache|queue)/d' "$CRED_FILE"
{ echo "Redis cache  127.0.0.1:6381 password: ${CACHE_PW}"
  echo "Redis queue  127.0.0.1:6380 password: ${QUEUE_PW}"; } >> "$CRED_FILE"

# Extensao PHP + igbinary (serializador menor/mais rapido p/ cache)
for v in $(php_versions_list); do
  for e in redis igbinary msgpack; do pkg_available "php${v}-${e}" && apt_install "php${v}-${e}" || true; done
done
info "Redis OK. Laravel .env:  CACHE_STORE=redis SESSION_DRIVER=redis QUEUE_CONNECTION=redis  REDIS_HOST=127.0.0.1  REDIS_PASSWORD=<cache>  REDIS_PORT=6381"
info "Filas: instancia propria na porta 6380 (senha da fila). A porta 6379 e do Rspamd: nao use nas apps. Prefixo por site: REDIS_PREFIX=<dominio>_"
