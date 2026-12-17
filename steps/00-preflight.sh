#!/usr/bin/env bash
# Valida o ambiente ANTES de mexer em qualquer coisa.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

info "Preflight"
. /etc/os-release
[[ "${ID:-}" == "debian" ]] || err "Apenas Debian (detectado: ${ID:-?})."
case "${VERSION_ID:-}" in
  13) ;;
  12) warn "Debian 12 funciona, mas o alvo do projeto e Debian 13." ;;
  *)  err "Debian ${VERSION_ID:-?} nao suportado. Use Debian 13 (ou 12)." ;;
esac
[[ "$(dpkg --print-architecture)" == "amd64" ]] || err "Arquitetura nao suportada."
[[ -d /run/systemd/system ]] || err "systemd nao esta ativo (WSL/container nao serve para instalar ISPConfig)."
[[ "$(systemd-detect-virt || true)" != "wsl" ]] || err "WSL detectado. Rode em um Debian real/VM com systemd."

validate_fqdn "$SERVER_FQDN"
[[ "$SERVER_FQDN" == *.* ]] || err "FQDN precisa ter dominio."

ram=$(ram_mb); [[ $ram -ge 2048 ]] || err "RAM insuficiente (${ram}MB; minimo 2GB)."
free_gb=$(df -BG --output=avail / | tail -1 | tr -dc '0-9'); [[ $free_gb -ge 20 ]] || err "Pouco disco livre (${free_gb}G)."

apt-get update -qq; apt_install bind9-dnsutils curl ca-certificates >/dev/null
pub_ip=$(ip -4 route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1)
dns_ip=$(dig +short A "$SERVER_FQDN" @1.1.1.1 | tail -1 || true)
if [[ "$dns_ip" != "$pub_ip" ]]; then
  msg="A de ${SERVER_FQDN} = '${dns_ip:-vazio}', IP local = '${pub_ip}'. O ISPConfig/Let's Encrypt exige que coincidam."
  [[ "${SKIP_DNS_CHECK:-0}" == "1" ]] && warn "$msg (ignorado: SKIP_DNS_CHECK=1)" || err "$msg Crie o registro A (ou SKIP_DNS_CHECK=1)."
fi

for p in 80 443 3306 8080; do
  if ss -ltn "( sport = :$p )" | grep -q LISTEN; then warn "Porta $p ja em uso - este nao parece um servidor limpo."; fi
done
[[ -d /usr/local/ispconfig ]] && warn "ISPConfig ja instalado; o passo 20 sera pulado (FORCE_ISPCONFIG=1 para forcar)."

if [[ ! -s /root/.ssh/authorized_keys ]]; then
  warn "Sem /root/.ssh/authorized_keys: o hardening de SSH (sem senha) sera PULADO para nao te trancar fora."
fi
info "Preflight OK: Debian ${VERSION_ID}, ${ram}MB RAM, IP ${pub_ip}, FQDN ${SERVER_FQDN}"
