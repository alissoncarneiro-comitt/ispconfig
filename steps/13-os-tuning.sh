#!/usr/bin/env bash
# Tuning/hardening do Debian (servidor dedicado): limites, kernel, CPU, IRQ, SMART, needrestart.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
require_root; load_env

info "Limites de arquivos (systemd e sessoes PAM)"
install -d /etc/systemd/system.conf.d
printf '[Manager]\nDefaultLimitNOFILE=65535\n' > /etc/systemd/system.conf.d/99-limits.conf
cat > /etc/security/limits.d/99-hosting.conf <<'LIM'
*    soft nofile 65535
*    hard nofile 65535
root soft nofile 65535
root hard nofile 65535
*    hard core   0
LIM

info "Hardening de kernel/rede (prefixo '-' ignora chaves ausentes)"
cat > /etc/sysctl.d/99-hardening.conf <<'SYS'
# Gerado por ispconfig-stack (steps/13-os-tuning.sh)
net.ipv4.tcp_syncookies = 1
# rp_filter em modo "loose" (2): seguro com varios IPs e nao quebra roteamento assimetrico
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1
fs.suid_dumpable = 0
fs.protected_fifos = 2
fs.protected_regular = 2
-kernel.kptr_restrict = 2
-kernel.dmesg_restrict = 1
-kernel.yama.ptrace_scope = 1
-kernel.unprivileged_bpf_disabled = 1
-net.core.bpf_jit_harden = 2
SYS
sysctl --system >/dev/null

info "Pacotes: irqbalance (distribui interrupcoes entre os cores), smartmontools (disco unico, sem RAID), needrestart"
apt_install irqbalance smartmontools needrestart
systemctl enable --now irqbalance smartmontools 2>/dev/null || systemctl enable --now smartd 2>/dev/null || true
# needrestart: reinicia servicos sozinho apos atualizar bibliotecas (sem perguntar)
install -d /etc/needrestart/conf.d
printf "\$nrconf{restart} = 'a';\n" > /etc/needrestart/conf.d/99-auto.conf

# Governador de CPU (bare metal): 'performance' reduz latencia; ignorado se nao houver cpufreq
if [[ -n "${CPU_GOVERNOR:-performance}" && -d /sys/devices/system/cpu/cpu0/cpufreq ]]; then
  gov="${CPU_GOVERNOR:-performance}"
  echo "w /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor - - - - ${gov}" > /etc/tmpfiles.d/cpu-governor.conf
  systemd-tmpfiles --create /etc/tmpfiles.d/cpu-governor.conf || warn "nao consegui aplicar governador agora (aplica no boot)"
  info "CPU governor: $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null)"
else
  info "cpufreq indisponivel (VM ou governador gerenciado pelo hardware); pulando governador"
fi

# TRIM semanal para SSD/NVMe
src=$(findmnt -no SOURCE / || true); disk=$(lsblk -no pkname "$src" 2>/dev/null | head -1 || true)
if [[ "$(cat "/sys/block/${disk}/queue/rotational" 2>/dev/null || echo 1)" == "0" ]]; then systemctl enable --now fstrim.timer; fi

smartctl -H "/dev/${disk:-sda}" 2>/dev/null | grep -i "overall-health" || warn "SMART: confira o disco com  smartctl -a /dev/${disk:-sda}"
info "OS tuning OK"
