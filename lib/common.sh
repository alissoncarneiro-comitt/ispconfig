#!/usr/bin/env bash
# Funcoes comuns. Uso: source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT_DIR
export DEBIAN_FRONTEND=noninteractive
export CRED_FILE="/root/.ispconfig-credentials"
STATE_DIR="/var/lib/ispconfig-stack"
LOG_DIR="/var/log/ispconfig-stack"

info() { printf '\033[1;34m[INFO]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*" >&2; }
err()  { printf '\033[1;31m[ERRO]\033[0m %s\n' "$*" >&2; exit 1; }
trap 'printf "\033[1;31m[ERRO]\033[0m falhou em %s:%s\n" "${BASH_SOURCE[1]:-?}" "${BASH_LINENO[0]:-?}" >&2' ERR

require_root() { [[ $EUID -eq 0 ]] || err "Rode como root."; }

load_env() {
  local f="${ROOT_DIR}/config/env"
  [[ -f "$f" ]] || err "Falta ${f}. Copie config/env.example para config/env e ajuste."
  # shellcheck disable=SC1090
  source "$f"
  : "${SERVER_FQDN:?}" "${TIMEZONE:=America/Sao_Paulo}" "${PHP_VERSIONS:=8.4,8.5}"
  : "${INSTALL_MAIL:=y}" "${INSTALL_DNS:=n}" "${INSTALL_MONIT:=y}" "${SSH_PORT:=22}"
  : "${ADMIN_IPS:=}" "${FTP_PASV_RANGE:=40110-40210}" "${DB_RAM_PERCENT:=40}"
  : "${DB_MAX_CONNECTIONS:=300}" "${REDIS_MAXMEMORY:=1gb}" "${FASTCGI_CACHE_SIZE:=2g}"
  : "${PHP_EXTENSIONS:=bcmath gmp intl mbstring xml curl soap zip gd sqlite3 pgsql mysql apcu yaml mongodb igbinary imagick}"
  : "${CPU_GOVERNOR=performance}" "${WEBMAIL:=y}" "${CLOUDFLARE:=y}" "${CLOUDFLARE_ONLY:=n}" "${INSTALL_DOCKER:=y}" "${INSTALL_PM2:=n}"
  : "${INSTALL_MONITORING:=y}" "${GRAFANA_FQDN:=}" "${PHP_EXTRA_EXTENSIONS:=}" "${NGINX_EXTRA_MODULES:=headers-more-filter dav-ext js geoip2}"
  : "${REDIS_QUEUE_MAXMEMORY:=512mb}" "${BACKUP_REMOTE:=}" "${BACKUP_RETENTION_DAYS:=14}" "${MONIT_ALERT_EMAIL:=}"
}

validate_fqdn() {
  [[ $1 =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$ ]] \
    || err "FQDN invalido: '$1' (ex.: srv1.example.com.br)"
}

ram_mb() { awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo; }

apt_install() { apt-get install -y --no-install-recommends "$@"; }

pkg_available() { apt-cache show "$1" >/dev/null 2>&1; }

# php_versions_list -> uma versao por linha
php_versions_list() { tr ',' '\n' <<<"$PHP_VERSIONS" | sed '/^$/d'; }

ensure_dirs() { mkdir -p "$STATE_DIR" "$LOG_DIR"; chmod 700 "$STATE_DIR"; }

# install_dropin SRC DEST VALIDATE_CMD [RELOAD_CMD]
# Copia SRC para DEST, valida; se a validacao falhar restaura o estado anterior.
install_dropin() {
  local src=$1 dest=$2 validate=$3 reload=${4:-} bak=""
  if [[ -f "$dest" ]]; then bak="$(mktemp)"; cp -a "$dest" "$bak"; fi
  install -D -m 0644 "$src" "$dest"
  if ! bash -c "$validate" >/dev/null 2>&1; then
    warn "Validacao falhou para ${dest}; revertendo."
    if [[ -n "$bak" ]]; then cp -a "$bak" "$dest"; else rm -f "$dest"; fi
    bash -c "$validate" 2>&1 | tail -5 >&2 || true
    return 1
  fi
  [[ -n "$bak" ]] && rm -f "$bak"
  [[ -n "$reload" ]] && bash -c "$reload"
  return 0
}

# MariaDB como root. No trixie o root usa unix_socket (debian.cnf e obsoleto e sem senha);
# o passo 20 tambem grava /root/.my.cnf (600) com a senha gerada pelo autoinstaller.
mysql_root() { mysql "$@"; }

step_done()  { [[ -f "${STATE_DIR}/$1.done" ]]; }
mark_done()  { ensure_dirs; date -Is > "${STATE_DIR}/$1.done"; }
