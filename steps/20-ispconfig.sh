#!/usr/bin/env bash
# Instala o ISPConfig 3.3.x com o AUTOINSTALLER OFICIAL (get.ispconfig.org).
# Ele escolhe nginx/PHP/MariaDB/FTP/ufw e gera o proprio autoinstall.ini;
# nos so passamos flags (todas validadas contra ispconfig-ai.tar.gz --help).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env; ensure_dirs

if [[ -d /usr/local/ispconfig && "${FORCE_ISPCONFIG:-0}" != "1" ]]; then
  info "ISPConfig ja instalado; pulando (FORCE_ISPCONFIG=1 para forcar)."; exit 0
fi

AI="${LOG_DIR}/get-ispconfig.sh"
LOG="${LOG_DIR}/ispconfig-install.log"
curl -fsSL --max-time 60 https://get.ispconfig.org -o "$AI"
[[ -s "$AI" ]] || err "Falha ao baixar get.ispconfig.org"
info "get.ispconfig.org sha256: $(sha256sum "$AI" | cut -d' ' -f1)"

args=(--use-nginx "--use-php=${PHP_VERSIONS}" --lang=en --channel=stable
      "--use-ftp-ports=${FTP_PASV_RANGE}" --no-ntp --no-firewall --unattended-upgrades=autoclean
      --i-know-what-i-am-doing)
if [[ "$INSTALL_MAIL" == "y" ]]; then [[ "$WEBMAIL" == "y" ]] || args+=(--no-roundcube); else args+=(--no-mail --no-roundcube); fi
[[ "$INSTALL_DNS"  == "y" ]] || args+=(--no-dns)
if [[ "$INSTALL_MONIT" == "y" ]]; then
  args+=(--monit); [[ -n "$MONIT_ALERT_EMAIL" ]] && args+=("--monit-alert-email=${MONIT_ALERT_EMAIL}")
fi
[[ "$SSH_PORT" != "22" ]] && args+=("--ssh-port=${SSH_PORT}")
if [[ -s /root/.ssh/authorized_keys ]]; then
  args+=(--ssh-harden --ssh-permit-root=without-password --ssh-password-authentication=no)
else
  warn "SSH hardening pulado (sem chave em /root/.ssh/authorized_keys)."
fi

info "Executando autoinstaller: ${args[*]}"
info "Log: ${LOG} (rode dentro de tmux/screen; leva varios minutos)"
install -d -m 700 "$LOG_DIR"; touch "$LOG"; chmod 600 "$LOG"
bash "$AI" "${args[@]}" 2>&1 | tee -a "$LOG"
[[ ${PIPESTATUS[0]} -eq 0 ]] || err "Autoinstaller falhou. Veja ${LOG}"

# Guarda as credenciais impressas ao final (arquivo 600)
{
  echo "# ISPConfig - gerado em $(date -Is)"
  echo "# Painel: https://${SERVER_FQDN}:8080  (usuario: admin)"
  grep -E "Your (ISPConfig admin|MySQL root) password is" "$LOG" | sed 's/\x1b\[[0-9;]*m//g'
} > "$CRED_FILE"
chmod 600 "$CRED_FILE"
# /root/.my.cnf para mysql/mysqldump/backup como root (senha gerada pelo autoinstaller)
mypw=$(grep -E "MySQL root password" "$CRED_FILE" | sed -E 's/.*password is:[[:space:]]*//' | tr -d '[:space:]' | head -1)
if [[ -n "$mypw" ]]; then
  printf '[client]\nuser=root\npassword=%s\n' "$mypw" > /root/.my.cnf; chmod 600 /root/.my.cnf
  mysql -e 'SELECT 1' >/dev/null 2>&1 || warn "mysql como root falhou; confira /root/.my.cnf"
else
  warn "Nao achei a senha do MariaDB no log; o root continua via unix_socket."
fi
info "Credenciais salvas em ${CRED_FILE} (troque a senha do admin no primeiro login)."
mark_done 20-ispconfig
