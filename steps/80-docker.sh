#!/usr/bin/env bash
# Docker (pacotes Debian). ATENCAO: portas publicadas pelo Docker passam por cima do ufw.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
[[ "$INSTALL_DOCKER" == "y" ]] || { info "INSTALL_DOCKER=n; pulando."; exit 0; }
apt_install docker.io docker-cli docker-compose
install -d /etc/docker
cat > /etc/docker/daemon.json <<'JSON'
{
  "log-driver": "local",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true
}
JSON
systemctl enable docker; systemctl restart docker
info "Docker OK. REGRA DE OURO: publique portas assim  -p 127.0.0.1:8080:80  e exponha pelo nginx do ISPConfig (proxy). '-p 8080:80' fica aberto para o mundo, ufw nao protege."
