#!/usr/bin/env bash
# Fail2Ban: sshd + recidive. Backend systemd (Debian 13 nao tem /var/log/auth.log por padrao).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env
apt_install fail2ban python3-systemd

ignore="127.0.0.1/8 ::1 ${ADMIN_IPS}"
cat > /etc/fail2ban/jail.d/hosting.local <<CONF
[DEFAULT]
backend  = systemd
bantime  = 1h
findtime = 10m
maxretry = 5
ignoreip = ${ignore}
bantime.increment = true

[sshd]
enabled = true
port    = ${SSH_PORT}

[pure-ftpd]
enabled  = true
port     = ftp,ftp-data,ftps
journalmatch = _SYSTEMD_UNIT=pure-ftpd-mysql.service
maxretry = 5

[recidive]
enabled  = true
backend  = auto
logpath  = /var/log/fail2ban.log
bantime  = 1w
findtime = 1d
maxretry = 3
CONF
systemctl enable --now fail2ban
systemctl restart fail2ban; sleep 2
fail2ban-client status | sed 's/^/  /'
info "Fail2Ban OK. Jails extras do ISPConfig (pure-ftpd, painel) dependem de logs: confira com fail2ban-client status."
