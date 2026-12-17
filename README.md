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
| 15 firewall | ufw (dono único; autoinstaller roda com `--no-firewall`): 80/443/21/FTP passivo/53; SSH, 8080, 8081 só `ADMIN_IPS` |
| 19 reboot-gate | se o `full-upgrade` trouxe kernel novo, pausa (exit 75): reinicie e rode `./install.sh` de novo |
| 20 ispconfig | `get.ispconfig.org` com `--use-nginx --use-php=8.4,8.5 --monit`, SSH hardening (se houver chave), unattended-upgrades; grava `/root/.my.cnf` |
| 30 mariadb | `99-hosting.cnf` calculado pela RAM; durabilidade total; só localhost |
| 40 php | extensões via apt (`PHP_EXTENSIONS`: bcmath gmp intl mbstring xml curl soap zip gd sqlite3 pgsql mysql apcu yaml mongodb igbinary imagick) + `99-hosting.ini`: OPcache 256M, JIT, realpath cache, `expose_php=Off`, timezone |
| 50 nginx | gzip + Brotli (pacote Debian), cache de navegador por tipo, `open_file_cache`, zona FastCGI cache, snippets |
| 55 redis | **2 instâncias com senha**, só localhost: **cache** `:6379` (allkeys-lru, sem persistência) e **filas** `:6380` (noeviction + AOF); `php-redis`, `igbinary` |
| 60 fail2ban | sshd + recidive, backend systemd |
| 70 backup | rclone **crypt** + dump de bancos + retenção, cron 03:00 |
| 99 verify | checagens (serviços, `nginx -t`, `php-fpm -t`, portas públicas, BBR, gzip) |

## Economia de banda e cache (resumo; detalhes em `docs/TUNING.md`)

- **Brotli + gzip** com lista explícita de tipos (não comprime imagens/zip).
- **Cache de navegador** automático por Content-Type (CSS/JS 1d, imagens 30d, fontes 365d) — menos requisições repetidas.
- **FastCGI microcache** opt-in por site (snippet WordPress pronto, com bypass de login/carrinho/POST).
- **OPcache + realpath cache + Redis (cache e filas)** para reduzir CPU/disco do PHP.
- **HTTP/2 / HTTP/3**: nginx 1.26 do Debian tem `http_v3`; habilite HTTP/2 por site no painel.
- Maior alavanca restante: **CDN na frente** (Cloudflare etc.) para estáticos.

## Memória e paginação (passo 12)

Num host com muita RAM e vários serviços (MariaDB, PHP-FPM, Redis, cache de disco do nginx):
- **zram** (¼ da RAM, máx 8G, zstd): páginas frias são comprimidas em RAM em vez de ir para o disco; `swappiness=20`, `page-cluster=0`.
- **THP=madvise**: `always` causa picos de latência no MariaDB/Redis.
- **dirty pages em bytes** (256M/1G): evita flushes de GBs de uma vez com `dirty_ratio` percentual em 32GB.
- **`overcommit_memory=1`**: exigência do Redis para `fork()` no snapshot/AOF.
- **OOM**: `OOMScoreAdjust` negativo em MariaDB/nginx/Redis/ssh e positivo no PHP-FPM — sob pressão cai um worker, não o banco.
- MariaDB usa `DB_RAM_PERCENT`% da RAM (padrão 40%); o resto fica para PHP e page cache.

## Extensões PHP

Instaladas por versão via apt (Sury) conforme `PHP_EXTENSIONS`; pacotes inexistentes para 8.5 são avisados e ignorados.
**Fora do padrão de propósito:** `xdebug` (lento e inseguro em produção — só em dev), `swoole/rdkafka/grpc` (compilação PECL pesada; só se uma app realmente precisar, via `pecl` num passo à parte) e `ionCube` (só para scripts legados protegidos).

## Decisões de arquitetura

- **nginx e PHP vêm de pacotes** (Debian + Sury via autoinstaller): recebem patch de segurança via apt e o ISPConfig continua atualizável. A versão antiga compilava nginx/OpenSSL à mão e substituía o `nginx_vhost.conf.master` — isso quebrava o painel.
- **Pools PHP-FPM são do ISPConfig** (um por site, usuário próprio). Não há pool global em `www-data`.
- **Nenhuma senha no git.** `config/env` é ignorado; senhas do ISPConfig/MariaDB são geradas pelo autoinstaller.
- Todo tuning é validado (`nginx -t`, `php-fpm -t`, MariaDB sobe) e **revertido automaticamente** se falhar.

## Migração do servidor antigo (Debian 10)

Veja `docs/MIGRATION.md` e `migration/backup-old-server.sh`.

## Pendente / fase 2

- `monitoring/` (Prometheus/Grafana/exporters) é do projeto anterior e **ainda não foi revisado** (versões antigas, sem checksum): não faz parte do `install.sh`.
- Validar numa VM Debian 13: registro de PHP 8.4/8.5 em *System → Additional PHP versions*, jails do fail2ban para pure-ftpd/painel.
