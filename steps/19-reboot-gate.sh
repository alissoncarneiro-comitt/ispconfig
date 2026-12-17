#!/usr/bin/env bash
# O autoinstaller aborta (quota) se o kernel em execucao difere dos modulos instalados.
# Se o full-upgrade trouxe kernel novo, pede reboot antes do passo 20.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root
[[ -d /usr/local/ispconfig ]] && exit 0   # ja instalado: nao bloqueia re-execucoes
running=$(uname -r)
if [[ -f /var/run/reboot-required ]] || [[ ! -d /lib/modules/$running ]]; then
  warn "Reinicio necessario (kernel em execucao: ${running})."
  exit 75
fi
info "Kernel em execucao ok (${running})."
