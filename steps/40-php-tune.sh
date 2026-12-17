#!/usr/bin/env bash
# Tuning PHP por versao em conf.d (nao edita php.ini). Pools por site continuam do ISPConfig.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

src="${ROOT_DIR}/php/99-hosting.ini.tpl"
for v in $(php_versions_list); do
  [[ -d /etc/php/$v ]] || { warn "PHP $v nao instalado (autoinstaller --use-php); pulando."; continue; }
  info "PHP $v"
  # extensoes via apt (Sury): so instala o que existir para esta versao
  exts=(); missing=()
  for e in $PHP_EXTENSIONS $PHP_EXTRA_EXTENSIONS; do
    if pkg_available "php${v}-${e}"; then exts+=("php${v}-${e}"); else missing+=("$e"); fi
  done
  [[ ${#exts[@]} -gt 0 ]] && apt_install "${exts[@]}"
  # xdebug (se pedido) fica DESATIVADO: ative so em dev com  phpenmod -v $v xdebug
  if dpkg -s "php${v}-xdebug" >/dev/null 2>&1; then phpdismod -v "$v" xdebug 2>/dev/null || true; fi
  [[ ${#missing[@]} -gt 0 ]] && warn "PHP $v sem pacote para: ${missing[*]} (ignorado)"
  tmp=$(mktemp); sed "s|@TIMEZONE@|${TIMEZONE}|g;s|@VERSION@|${v}|g" "$src" > "$tmp"
  for sapi in fpm cli; do
    [[ -d /etc/php/$v/$sapi/conf.d ]] || continue
    install_dropin "$tmp" "/etc/php/$v/$sapi/conf.d/99-hosting.ini" \
      "/usr/sbin/php-fpm$v -t" || true
  done
  rm -f "$tmp"
  if [[ -x /usr/sbin/php-fpm$v ]]; then
    /usr/sbin/php-fpm$v -t && systemctl reload "php$v-fpm" || warn "php$v-fpm: teste/reload falhou"
  fi
  # limites de arquivos para os workers
  install -d "/etc/systemd/system/php$v-fpm.service.d"
  printf '[Service]\nLimitNOFILE=65535\n' > "/etc/systemd/system/php$v-fpm.service.d/limits.conf"
done
systemctl daemon-reload
info "PHP OK. No painel: ajuste 'PHP-FPM Process Manager' por site (ondemand p/ sites de baixo trafego)."
