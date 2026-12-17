#!/usr/bin/env bash
# Node.js + PM2 (opcional). PM2 = gerenciador de processos Node: mantem a app viva, reinicia em falha,
# sobe no boot (systemd) e faz logs/cluster. Roda com usuario proprio, nunca como root.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
[[ "$INSTALL_PM2" == "y" ]] || { info "INSTALL_PM2=n; pulando."; exit 0; }
apt_install nodejs npm
id pm2app >/dev/null 2>&1 || useradd --system --create-home --home-dir /home/pm2app --shell /bin/bash pm2app
npm install -g pm2@6
(cd /home/pm2app && sudo -u pm2app -H env PATH="$PATH" pm2 --version >/dev/null)
(cd /home/pm2app && env PATH="$PATH" pm2 startup systemd -u pm2app --hp /home/pm2app >/dev/null)
systemctl enable pm2-pm2app >/dev/null 2>&1 || true
install -d -o pm2app -g pm2app -m 750 /home/pm2app/logs
cat > /etc/logrotate.d/pm2app <<'LR'
/home/pm2app/logs/*.log {
    weekly
    rotate 8
    compress
    missingok
    notifempty
    copytruncate
}
LR
info "PM2 OK. Apps em /home/pm2app (como: sudo -u pm2app pm2 start app.js --name meuapp; pm2 save). Escute em 127.0.0.1 e use nginx/snippets/node-proxy.conf."
