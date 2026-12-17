#!/usr/bin/env bash
# WP-CLI (verify-checksums do nucleo, search-replace, gestao de users) e Composer (Laravel/PHP).
# O ISPConfig tem APS, mas o catalogo vem vazio e instala versoes velhas: nao usamos.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

apt_install composer unzip

if ! command -v wp >/dev/null; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  curl -fsSL --retry 3 -o "$tmp/release.json" https://api.github.com/repos/wp-cli/wp-cli/releases/latest || err "falha ao consultar a ultima versao do WP-CLI"
  tag=$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$tmp/release.json" | head -1)
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || err "versao do WP-CLI invalida: '$tag'"
  base="https://github.com/wp-cli/wp-cli/releases/download/${tag}/wp-cli-${tag#v}.phar"
  curl -fsSL --retry 3 -o "$tmp/wp.phar"        "$base"        || err "falha ao baixar $base"
  curl -fsSL --retry 3 -o "$tmp/wp.phar.sha512" "$base.sha512" || err "falha ao baixar o checksum"
  # o .sha512 publicado traz so o hash (as vezes seguido do nome do arquivo)
  want=$(awk '{print $1; exit}' "$tmp/wp.phar.sha512")
  have=$(sha512sum "$tmp/wp.phar" | awk '{print $1}')
  [[ -n "$want" && "$want" == "$have" ]] || err "checksum do WP-CLI NAO confere (esperado $want, obtido $have)"
  php "$tmp/wp.phar" --info >/dev/null 2>&1 || err "wp-cli.phar nao executa"
  install -m 0755 "$tmp/wp.phar" /usr/local/bin/wp
  info "WP-CLI $tag instalado (sha512 conferido)"
fi
info "WP-CLI $(wp --allow-root --version 2>/dev/null | head -1) | $(composer --version 2>/dev/null | head -1)"
info "Uso como usuario do site: sudo -u webN -- wp --path=/var/www/<dominio>/web <comando> (nunca como root)"
