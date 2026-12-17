#!/usr/bin/env bash
# Tuning nginx do Debian (gerenciado pelo ISPConfig) via conf.d + snippets. Nada e compilado.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
command -v nginx >/dev/null || err "nginx ausente (passo 20 rodou?)."

NG=/etc/nginx/nginx.conf
BK="${NG}.pre-stack"
[[ -f $BK ]] || cp -a "$NG" "$BK"

# Brotli e headers-more via pacotes Debian, se existirem
have_brotli=0
if pkg_available libnginx-mod-http-brotli-filter && pkg_available libnginx-mod-http-brotli-static; then
  apt_install libnginx-mod-http-brotli-filter libnginx-mod-http-brotli-static && have_brotli=1
else
  warn "Pacotes brotli indisponiveis neste Debian; usando so gzip."
fi

# Modulos extras: pacotes Debian (carregados via modules-enabled). geoip2 so carrega modulo; a base MaxMind e por sua conta.
for m in $NGINX_EXTRA_MODULES; do
  if pkg_available "libnginx-mod-http-${m}"; then apt_install "libnginx-mod-http-${m}" || warn "falhou: ${m}"
  else warn "modulo nginx '${m}' indisponivel neste Debian"; fi
done

# Comenta no nginx.conf as diretivas que 10-hosting.conf passa a controlar
for d in gzip ssl_protocols ssl_prefer_server_ciphers server_tokens; do
  sed -i -E "s/^([[:space:]]*)(${d}[[:space:]]+[^#]*;)/\1# stack: \2/" "$NG"
done
grep -qE 'include\s+/etc/nginx/conf\.d/\*\.conf' "$NG" || err "nginx.conf nao inclui conf.d/*.conf; ajuste manualmente."

install -d /var/cache/nginx/fastcgi /var/cache/nginx/wordpress -o www-data -g www-data
install -d /etc/nginx/snippets/ispconfig-stack
install -d /etc/nginx/snippets/ispconfig-stack/sites
install -m 0644 "${ROOT_DIR}"/nginx/snippets/*.conf /etc/nginx/snippets/ispconfig-stack/
install -m 0644 "${ROOT_DIR}"/nginx/snippets/sites/*.conf /etc/nginx/snippets/ispconfig-stack/sites/

rollback() { warn "nginx -t falhou; revertendo."; nginx -t 2>&1 | tail -5 >&2 || true
  cp -a "$BK" "$NG"; rm -f /etc/nginx/conf.d/{10-hosting,20-brotli,30-fastcgi-cache,40-status}.conf; nginx -t && systemctl reload nginx; err "tuning nginx revertido"; }

install -m 0644 "${ROOT_DIR}/nginx/conf.d/10-hosting.conf" /etc/nginx/conf.d/10-hosting.conf
install -m 0644 "${ROOT_DIR}/nginx/conf.d/40-status.conf" /etc/nginx/conf.d/40-status.conf
sed "s/@FASTCGI_CACHE_SIZE@/${FASTCGI_CACHE_SIZE}/" "${ROOT_DIR}/nginx/conf.d/30-fastcgi-cache.conf" > /etc/nginx/conf.d/30-fastcgi-cache.conf
if [[ $have_brotli -eq 1 ]]; then install -m 0644 "${ROOT_DIR}/nginx/conf.d/20-brotli.conf" /etc/nginx/conf.d/20-brotli.conf
else rm -f /etc/nginx/conf.d/20-brotli.conf; fi

nginx -t || rollback
# limites de arquivos e workers
install -d /etc/systemd/system/nginx.service.d
printf '[Service]\nLimitNOFILE=65535\n' > /etc/systemd/system/nginx.service.d/limits.conf
sed -i -E 's/^([[:space:]]*)worker_connections[[:space:]]+[0-9]+;/\1worker_connections 16384;/' "$NG"
grep -q worker_rlimit_nofile "$NG" || sed -i '1i worker_rlimit_nofile 65535;' "$NG"
nginx -t || rollback
systemctl daemon-reload && systemctl restart nginx
info "nginx OK (brotli=${have_brotli}). Snippets em /etc/nginx/snippets/ispconfig-stack/"
