#!/usr/bin/env bash
# Gera copia LIMPA do backup (nunca altera o original). Nada do backup e executado.
# Uso: tools/clean-backup.sh /origem/backup /destino/backup-limpo
# Por site: pega o tar.gz mais recente, extrai em pasta isolada, remove webshells/loaders confirmados e reempacota.
set -uo pipefail
SRC="${1:?uso: $0 ORIGEM DESTINO}"; DST="${2:?uso: $0 ORIGEM DESTINO}"
[[ -d "$SRC" ]] || { echo "origem inexistente" >&2; exit 1; }
[[ "$(realpath "$SRC")" != "$(realpath -m "$DST")" ]] || { echo "destino = origem" >&2; exit 1; }
mkdir -p "$DST/.work" "$DST/relatorios"; REL="$DST/relatorios/removidos.txt"; : > "$REL"
for dir in "$SRC"/*/; do
  site=$(basename "$dir")
  a=$(ls -1t "$dir"*.tar.gz 2>/dev/null | head -1)
  sql=$(ls -1t "$dir"*.sql.gz 2>/dev/null | head -1)
  mkdir -p "$DST/$site"
  [[ -n "$sql" ]] && cp -n "$sql" "$DST/$site/"
  [[ -n "$a" ]] || { echo "== $site: sem tar.gz" | tee -a "$REL"; continue; }
  w="$DST/.work/$site"; rm -rf "$w"; mkdir -p "$w"
  echo "== $site <- $(basename "$a")" | tee -a "$REL"
  if ! tar -xzf "$a" -C "$w" --no-same-owner --no-same-permissions 2>>"$DST/relatorios/erros.txt"; then
    echo "   AVISO: extracao com erros (ver erros.txt)" | tee -a "$REL"; fi
  find "$w" -type f \( \
      -name wp-helper.php -o -name autoload_real_default.php -o -name ini_autoload_real_default.php -o -name 9pySeP.php \
      -o -path '*/uploads/js_composer/dropdown.php' -o -path '*/uploads/thim-import-demo/input.php' \
      -o -name xleet-shell.php -o -name class-wordpress-cloud.php -o -name class-wp-matchesmapregex-meta.php \
      -o -name IDNAEncoder-stream.php -o -path '*/uploads/2018/randvalinterface_helper.php' \) \
    -print -delete | sed "s#^$w/#   removido: #" | tee -a "$REL"
  tar -czf "$DST/$site/$(basename "$a" .tar.gz)-LIMPO.tar.gz" -C "$w" . && echo "   gerado: $site/$(basename "$a" .tar.gz)-LIMPO.tar.gz" | tee -a "$REL"
  rm -rf "$w"
done
rmdir "$DST/.work" 2>/dev/null; echo "FIM" | tee -a "$REL"
