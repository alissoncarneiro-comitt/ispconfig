#!/usr/bin/env bash
# Cron e rotinas de manutencao. Os crons do ISPConfig (server.sh, cron.sh, logs diarios) sao instalados
# pelo proprio ISPConfig no crontab do root: aqui so garantimos o daemon e acrescentamos o que faltava.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

apt_install cron sysstat
systemctl enable --now cron

# sysstat vem DESLIGADO no Debian (ENABLED="false"): sem isso nao ha historico de CPU/IO/memoria (sar)
sed -i 's/^ENABLED=.*/ENABLED="true"/' /etc/default/sysstat
systemctl enable --now sysstat sysstat-collect.timer sysstat-summary.timer sysstat-rotate.timer 2>/dev/null || warn "sysstat: confira 'systemctl status sysstat'"

# Alerta de disco (diario): log no syslog e e-mail para root se houver MTA. Limite 85%.
cat > /etc/cron.daily/ispconfig-stack-diskcheck <<'SH'
#!/usr/bin/env bash
LIMIT=85
for m in / /var/www /var/backup; do
  mountpoint -q "$m" || [[ "$m" == "/" ]] || continue
  use=$(df --output=pcent "$m" 2>/dev/null | tail -1 | tr -dc '0-9')
  [[ -n "$use" && "$use" -ge "$LIMIT" ]] || continue
  msg="DISCO: $m em ${use}% (limite ${LIMIT}%) em $(hostname -f)"
  logger -p user.warning -t ispconfig-stack "$msg"
  command -v mail >/dev/null && echo "$msg" | mail -s "[ALERTA] $msg" root
done
exit 0
SH
chmod 755 /etc/cron.daily/ispconfig-stack-diskcheck

# Os crons do ISPConfig existem?
if [[ -d /usr/local/ispconfig ]]; then
  if crontab -l 2>/dev/null | grep -q "ispconfig/server/server.sh"; then info "Crons do ISPConfig presentes no crontab do root."
  else warn "crontab do root sem server.sh do ISPConfig: o painel nao aplicara mudancas. Reexecute o passo 20 / ispconfig_update.sh."; fi
fi
info "Cron OK. Cron jobs por site (Laravel schedule, workers): cadastre em Sites > Cron Jobs no painel"
