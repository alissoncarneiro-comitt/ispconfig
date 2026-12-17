#!/usr/bin/env bash
# Base do sistema: pacotes, hora, hostname, sysctl, journald.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env; ensure_dirs

info "Atualizando sistema e instalando utilitarios base"
apt-get update -qq
apt-get -y -o Dpkg::Options::=--force-confold full-upgrade
apt_install ca-certificates curl wget gnupg bind9-dnsutils jq rsync unzip tmux \
  htop iotop ncdu sysstat logrotate chrony ufw lsb-release

info "Timezone ${TIMEZONE} + chrony"
timedatectl set-timezone "$TIMEZONE"
systemctl enable --now chrony

info "Hostname ${SERVER_FQDN}"
short="${SERVER_FQDN%%.*}"
pub_ip=$(ip -4 route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1)
hostnamectl set-hostname "$SERVER_FQDN"
sed -i '/# ispconfig-stack/d' /etc/hosts
echo "${pub_ip} ${SERVER_FQDN} ${short} # ispconfig-stack" >> /etc/hosts
[[ "$(hostname -f)" == "$SERVER_FQDN" ]] || err "hostname -f nao retorna ${SERVER_FQDN}"

info "sysctl (rede/arquivos)"
cat > /etc/sysctl.d/99-hosting.conf <<'SYS'
# Gerado por ispconfig-stack
fs.file-max = 2097152
fs.inotify.max_user_watches = 524288
net.core.somaxconn = 4096
net.core.netdev_max_backlog = 16384
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_keepalive_intvl = 30
net.ipv4.tcp_keepalive_probes = 5
SYS
if modprobe tcp_bbr 2>/dev/null; then
  echo tcp_bbr > /etc/modules-load.d/bbr.conf
  printf 'net.core.default_qdisc = fq\nnet.ipv4.tcp_congestion_control = bbr\n' >> /etc/sysctl.d/99-hosting.conf
fi
sysctl --system >/dev/null

info "journald limitado a 1GB"
install -d /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=1G\nMaxRetentionSec=1month\n' > /etc/systemd/journald.conf.d/99-limits.conf
systemctl restart systemd-journald
info "Base OK"
