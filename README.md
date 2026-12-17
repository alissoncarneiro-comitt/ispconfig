# ISPConfig 3.3.3 em Debian 13 — instalação limpa, otimizada, com cache

Provisiona um servidor de hospedagem (Laravel, WordPress, apps PHP) **sobre o ISPConfig oficial**:
o autoinstaller instala e gerencia nginx/PHP/MariaDB/FTP/DNS; este repo só **prepara a base** e
aplica **tuning em drop-ins** (nada é compilado nem sobrescreve arquivos do ISPConfig).

> **Só roda em Debian 13 (ou 12) real, com systemd.** Não funciona em WSL/container (o preflight recusa).
> Primeira execução: numa VM descartável, com snapshot. Só depois no servidor definitivo.

## Uso

```bash
git clone <repo> && cd ispconfig
cp config/env.example config/env && nano config/env     # FQDN, ADMIN_IPS, PHP, backup...
tmux new -s install
sudo ./install.sh                  # todos os passos
sudo ./install.sh 30 50 99         # só alguns (ex.: re-aplicar tuning e verificar)
```

Credenciais geradas (ISPConfig, MariaDB, Redis): `/root/.ispconfig-credentials` (600). Painel: `https://<FQDN>:8080` (usuário `admin`).

## Passos

| Passo | O que faz |
|---|---|
| 00 preflight | Debian 13, systemd, não-WSL, FQDN com registro A = IP local, RAM/disco, portas |
| 10 base | upgrade, chrony, timezone, hostname/hosts, sysctl (BBR, backlog, keepalive), journald 1G |
| 12 memória | **zram** (zstd) + swapfile de fallback, **THP=madvise**, dirty pages em bytes, `overcommit=1`, `swappiness=20`, proteção **OOM** (mata PHP antes de MariaDB/nginx) |
| 13 os-tuning | limites de arquivos (systemd/PAM), hardening de kernel/rede (rp_filter, redirects, kptr, ptrace), governador de CPU `performance`, `irqbalance`, `smartmontools` (disco único, sem RAID), `needrestart` automático, TRIM em SSD |
| 15 firewall | ufw (dono único; autoinstaller roda com `--no-firewall`): 80/443/21/FTP passivo/53; SSH, 8080, 8081 só `ADMIN_IPS` |
| 19 reboot-gate | se o `full-upgrade` trouxe kernel novo, pausa (exit 75): reinicie e rode `./install.sh` de novo |
| 20 ispconfig | `get.ispconfig.org` com `--use-nginx --use-php=8.4,8.5 --monit`, SSH hardening (se houver chave), unattended-upgrades; grava `/root/.my.cnf` |
| 25 close-services | Monit web (2812), Managesieve (4190) e bind9 (53) só em localhost (2ª camada além do ufw). Dovecot 2.4 só lê `99-ispconfig-custom-config.conf` e a chave é `listen` |
| 30 mariadb | `99-hosting.cnf` calculado pela RAM; durabilidade total; só localhost |
| 40 php | extensões via apt (`PHP_EXTENSIONS`: bcmath gmp intl mbstring xml curl soap zip gd sqlite3 pgsql mysql apcu yaml mongodb igbinary imagick) + `99-hosting.ini`: `max_execution_time` 300s, upload 100M, OPcache 512M (compartilhado entre os sites da versão), JIT, realpath cache, `expose_php=Off`, timezone |
| 50 nginx | gzip + Brotli (pacote Debian), cache de navegador por tipo, `open_file_cache`, zona FastCGI cache, snippets |
| 52 cloudflare | `CF-Connecting-IP` como IP real (ranges oficiais, só para conexões da CF); `CLOUDFLARE_ONLY=y` limita a 443 à CF (a 80 fica aberta p/ Let's Encrypt); atualização semanal |
| 55 redis | **2 instâncias com senha**, só localhost: **cache** `:6381` (allkeys-lru, sem persistência) e **filas** `:6380` (noeviction + AOF); a `:6379` é do Rspamd e não é alterada; `php-redis`, `igbinary` |
| 60 fail2ban | sshd + recidive, backend systemd |
| 65 cron | `cron` garantido, **`sysstat` ligado** (vem desligado no Debian), alerta diário de disco ≥85%, confere os crons do ISPConfig; guia em `docs/CRON.md` |
| 70 backup | rclone **crypt** + dump de bancos + retenção, cron 03:00 |
| 80 docker | `docker.io` + compose (opcional). **Portas publicadas ignoram o ufw** → `-p 127.0.0.1:PORTA:PORTA` |
| 85 pm2 | Node + PM2 com usuário próprio (opcional, `INSTALL_PM2=y`) |
| 86 devtools | WP-CLI (release oficial com `.sha512` conferido) e Composer. O APS do ISPConfig não é usado (catálogo vazio, versões antigas) |
| 90 monitoring | Prometheus + exporters (node, mysql, nginx, redis) do Debian + Grafana (repo oficial), **tudo em 127.0.0.1** |
| 91 grafana-proxy | Grafana em `https://GRAFANA_FQDN` (vhost próprio, Let's Encrypt via acme.sh do ISPConfig, **só para `ADMIN_IPS`**, sem porta nova). DNS em nuvem cinza |
| 99 verify | checagens (serviços, `nginx -t`, `php-fpm -t`, portas públicas, BBR, gzip) |

## Economia de banda e cache (resumo; detalhes em `docs/TUNING.md`)

- **Brotli + gzip** com lista explícita de tipos (não comprime imagens/zip).
- **Cache de navegador** automático por Content-Type (CSS/JS 1d, imagens 30d, fontes 365d) — menos requisições repetidas.
- **FastCGI microcache** opt-in por site (snippet WordPress pronto, com bypass de login/carrinho/POST).
- **OPcache + realpath cache + Redis (cache e filas)** para reduzir CPU/disco do PHP.
- **HTTP/2 / HTTP/3**: nginx 1.26 do Debian tem `http_v3`; habilite HTTP/2 por site no painel.
- Maior alavanca restante: **CDN na frente** (Cloudflare etc.) para estáticos.

## Mail, Cloudflare, Docker, PM2

- **Mail** (`INSTALL_MAIL=y`): Postfix + Dovecot + Rspamd (+ Roundcube com `WEBMAIL=y`) pelo ISPConfig; portas 25/110/143/465/587/993/995 abertas. Requisitos de entregabilidade (rDNS/PTR, SPF/DKIM/DMARC, porta 25 liberada pelo provedor) em `docs/MAIL.md`.
- **Cloudflare**: `A`/`AAAA` dos sites podem ficar **laranja** (proxy). **Painel, `mail.`, `imap`, `smtp`, FTP e o hostname do servidor = nuvem cinza (DNS only)** — a CF não faz proxy de mail/FTP. O passo 52 repassa o IP real do visitante para logs e Fail2Ban. Com a CF comprimindo/cacheando, o Brotli/gzip na origem ainda vale para o tráfego CF↔origem.
- **Docker**: use `-p 127.0.0.1:PORTA:PORTA` e publique pelo nginx do ISPConfig (proxy). O verify avisa se houver container exposto.
- **PM2** é um gerenciador de processos para apps **Node.js** (reinicia em falha, sobe no boot, logs). O servidor antigo tinha uma app Node na porta 3000 sob PM2. Se você não sabe se precisa, deixe `INSTALL_PM2=n`; pergunte à equipe da app. Se ligar, ela roda como `pm2app` (não root) e é exposta pelo nginx com `snippets/node-proxy.conf`.

## nginx: por que não compilar

Cada módulo que você pedia existe como **pacote Debian** (`libnginx-mod-http-*`), então nada é compilado:
Brotli ✔, headers-more ✔, WebDAV (`dav-ext`) ✔, NJS (`js`) ✔, GeoIP2 ✔ (precisa da base MaxMind, por sua conta), HTTP/2 e HTTP/3 ✔ (o nginx 1.26 do Debian tem `http_v3`).
Não há pacote para **ngx_pagespeed** (descontinuado pelo Google) — use CDN/Cloudflare para otimizar imagens/JS/CSS.
Motivo de abandonar o build: o ISPConfig espera o nginx do Debian (paths/serviço), compilado à mão não recebe patch de CVE nem permite `ispconfig_update`, e o OpenSSL fixado ficava desatualizado.

## Segurança da restauração
O servidor antigo mostra indício de malware (cron executando um PHP de nome aleatório em `wp-includes` do `web21`). **Escaneie o backup antes de restaurar**: `tools/scan-sites.sh` e `docs/SECURITY-RESTORE.md`.

## Memória e paginação (passo 12)

Num host com muita RAM e vários serviços (MariaDB, PHP-FPM, Redis, cache de disco do nginx):
- **zram** (¼ da RAM, máx 8G, zstd): páginas frias são comprimidas em RAM em vez de ir para o disco; `swappiness=20`, `page-cluster=0`.
- **THP=madvise**: `always` causa picos de latência no MariaDB/Redis.
- **dirty pages em bytes** (256M/1G): evita flushes de GBs de uma vez com `dirty_ratio` percentual em 32GB.
- **`overcommit_memory=1`**: exigência do Redis para `fork()` no snapshot/AOF.
- **OOM**: `OOMScoreAdjust` negativo em MariaDB/nginx/Redis/ssh e positivo no PHP-FPM — sob pressão cai um worker, não o banco.
- MariaDB usa `DB_RAM_PERCENT`% da RAM (padrão 40%); o resto fica para PHP e page cache.

## Extensões PHP

Instaladas por versão via apt (Sury) conforme `PHP_EXTENSIONS`; pacote inexistente é avisado e ignorado.
`swoole`, `rdkafka`, `grpc`, `memcached` e `xdebug` **existem como pacote Sury para 8.4 e 8.5** (verificado): ligue em `PHP_EXTRA_EXTENSIONS="swoole rdkafka grpc"`.
`xdebug` é instalado **desativado** (`phpenmod -v 8.4 xdebug` só em dev). **ionCube** não tem pacote: só para scripts legados, instalação manual.

## Decisões de arquitetura

- **nginx e PHP vêm de pacotes** (Debian + Sury via autoinstaller): recebem patch de segurança via apt e o ISPConfig continua atualizável. A versão antiga compilava nginx/OpenSSL à mão e substituía o `nginx_vhost.conf.master` — isso quebrava o painel.
- **Pools PHP-FPM são do ISPConfig** (um por site, usuário próprio). Não há pool global em `www-data`.
- **Nenhuma senha no git.** `config/env` é ignorado; senhas do ISPConfig/MariaDB são geradas pelo autoinstaller.
- Todo tuning é validado (`nginx -t`, `php-fpm -t`, MariaDB sobe) e **revertido automaticamente** se falhar.

## Migração do servidor antigo (Debian 10)

Veja `docs/MIGRATION.md` (guia de restauração; o backup do servidor antigo é feito por fora).

## Pendente

- Validar numa VM Debian 13: registro de PHP 8.4/8.5 em *System → Additional PHP versions*, jails do fail2ban para pure-ftpd/painel.
