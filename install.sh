#!/usr/bin/env bash
# Runner: ./install.sh            -> todos os passos
#         ./install.sh 30 50      -> so os passos cujo nome comeca com 30 e 50
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
[[ $EUID -eq 0 ]] || { echo "Rode como root (sudo ./install.sh)"; exit 1; }
install -d -m 700 /var/log/ispconfig-stack
LOG=/var/log/ispconfig-stack/install-$(date +%F-%H%M).log
touch "$LOG"; chmod 600 "$LOG"   # o log contem senhas impressas pelo autoinstaller

steps=()
if [[ $# -gt 0 ]]; then for p in "$@"; do for f in steps/${p}-*.sh; do steps+=("$f"); done; done
else for f in steps/*.sh; do steps+=("$f"); done; fi

if [[ -z "${TMUX:-}${STY:-}" ]]; then echo "AVISO: rode dentro de tmux/screen (a instalacao leva varios minutos)."; sleep 3; fi
for s in "${steps[@]}"; do
  echo -e "\n=== $(basename "$s") ==="
  bash "$s" 2>&1 | tee -a "$LOG"
  rc=${PIPESTATUS[0]}
  if [[ $rc -eq 75 ]]; then echo -e "\nPAUSA: reinicie o servidor (reboot) e rode  sudo ./install.sh  de novo (os passos sao idempotentes)."; exit 0; fi
  [[ $rc -eq 0 ]] || { echo "Falhou em $s (log: $LOG)"; exit 1; }
done
echo -e "\nConcluido. Log: $LOG"
[[ -f /root/.ispconfig-credentials ]] && echo "Credenciais: /root/.ispconfig-credentials"
