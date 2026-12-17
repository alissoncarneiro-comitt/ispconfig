#!/usr/bin/env bash
# Procura sinais de malware/backdoor em sites PHP/WordPress. SOMENTE LEITURA: nao executa nem apaga nada.
# Uso: tools/scan-sites.sh /caminho/para/var/www [dias_recentes=30]
# Rode no BACKUP extraido (nunca restaure sites sem passar por aqui).
set -uo pipefail
ROOT="${1:?uso: $0 /caminho/var/www [dias]}"; DAYS="${2:-30}"
[[ -d "$ROOT" ]] || { echo "Diretorio inexistente: $ROOT" >&2; exit 1; }
sec() { printf '\n==== %s ====\n' "$*"; }

sec "1. PHP dentro de uploads (nao deveria existir)"
find "$ROOT" -type f -iname '*.php*' -path '*/wp-content/uploads/*' 2>/dev/null | head -100

sec "2. Nomes aleatorios (6-10 chars, misto/maiusculas) em wp-includes, wp-admin e wp-content"
find "$ROOT" -type f -regextype posix-extended -regex '.*/(wp-includes|wp-admin|wp-content)/.*/[A-Za-z0-9]{6,10}\.php' 2>/dev/null \
  | grep -E '/[A-Za-z0-9]*([A-Z][a-z0-9]*[A-Z]|[0-9][A-Za-z]*[A-Z]|[a-z][A-Z])[A-Za-z0-9]*\.php$' | head -100

sec "3. Padroes tipicos de webshell / ofuscacao"
grep -rIlE --include='*.php' --include='*.phtml' --include='*.php5' \
  -e 'eval\s*\(\s*(base64_decode|gzinflate|gzuncompress|str_rot13)' \
  -e 'assert\s*\(\s*\$_(POST|GET|REQUEST)' \
  -e '\$_(POST|GET|REQUEST|COOKIE)\s*\[[^]]+\]\s*\(\s*\$_(POST|GET|REQUEST)' \
  -e 'preg_replace\s*\(\s*[\"'\'']/.*/e' \
  -e 'FilesMan|c99shell|r57shell|WSO [0-9]|b374k|Mini Shell' \
  -e 'shell_exec\s*\(\s*\$_(POST|GET|REQUEST)' \
  -e 'move_uploaded_file\s*\(.*\$_FILES.*\.php' \
  "$ROOT" 2>/dev/null | head -100

sec "4. PHP modificado nos ultimos ${DAYS} dias em wp-includes/wp-admin (nucleo nao muda sozinho)"
find "$ROOT" -type f -name '*.php' -mtime -"$DAYS" \( -path '*/wp-includes/*' -o -path '*/wp-admin/*' \) 2>/dev/null | head -100

sec "5. Crontabs e arquivos de persistencia soltos"
find "$ROOT" -maxdepth 4 -type f \( -name '.htaccess' -o -name '.user.ini' -o -name 'php.ini' \) -newer "$ROOT" 2>/dev/null | head -20
if command -v wp >/dev/null; then
  sec "6. Integridade do nucleo (wp core verify-checksums)"
  for d in $(find "$ROOT" -maxdepth 5 -name wp-config.php -printf '%h\n' 2>/dev/null); do
    echo "--- $d"; wp --allow-root --path="$d" core verify-checksums 2>&1 | tail -5
  done
else
  echo; echo "Dica: instale o wp-cli e rode 'wp core verify-checksums' em cada site (compara o nucleo com o oficial)."
fi
echo; echo "Fim. Itens acima sao INDICIOS: confira cada um antes de decidir. Nada foi alterado."
