# ISPConfig 3.3.3 em Debian 13

Instalação automatizada, otimizada e com cache de um servidor de hospedagem (WordPress, Laravel e outras
aplicações PHP, além de apps Node.js) **sobre o ISPConfig oficial**.

O autoinstaller do ISPConfig instala e gerencia nginx, PHP-FPM, MariaDB, FTP, e-mail e DNS. Este repositório
**prepara a base do sistema** e aplica o **tuning em arquivos drop-in**. Nada é compilado e nenhum arquivo do
ISPConfig é sobrescrito, então o painel continua atualizável.

## Requisitos

| Item | Requisito |
|---|---|
| Sistema | Debian 13 (ou 12) em servidor físico ou VM com systemd. **Não funciona em WSL nem em container** (o preflight recusa). |
| Acesso | root (ou `sudo`) |
| Rede | IP público fixo e **FQDN com registro A apontando para o IP principal** |
| Recursos | Mínimo de **2 GB de RAM** e **20 GB de disco livre** (o preflight recusa abaixo disso); dimensione acima disso para os sites e backups |
| Primeira execução | Prefira uma VM descartável com snapshot. Só depois instale no servidor definitivo. |

## Instalação

```bash
git clone <url-do-repositorio> ispconfig && cd ispconfig
cp config/env.example config/env
nano config/env                      # FQDN, ADMIN_IPS, versões do PHP, backup...
tmux new -s install                  # a instalação leva vários minutos
sudo ./install.sh                    # executa todos os passos
```

Para executar só alguns passos (por exemplo, reaplicar o tuning e verificar):

```bash
sudo ./install.sh 30 50 99
```

Os passos são idempotentes. Se o `full-upgrade` instalar um kernel novo, o instalador pausa (código 75):
reinicie o servidor e rode `sudo ./install.sh` de novo.

Os logs ficam em `/var/log/ispconfig-stack/` (permissão 600, porque contêm as senhas impressas pelo
autoinstaller).

### Depois da instalação

- **Painel:** `https://<FQDN>:8080`, usuário `admin`.
- **Credenciais geradas** (ISPConfig, MariaDB, Redis): `/root/.ispconfig-credentials` (permissão 600).
  Nenhuma senha é gravada no repositório.
- **Acesso restrito:** SSH, painel (8080) e 8081 só respondem para os IPs de `ADMIN_IPS`.
- **Verificação:** `sudo ./install.sh 99` confere serviços, `nginx -t`, `php-fpm -t`, portas públicas, BBR e gzip.

## Configuração (`config/env`)

O arquivo `config/env` não é versionado. O modelo é `config/env.example`.

| Variável | Descrição |
|---|---|
| `SERVER_FQDN` | Nome do servidor. Precisa ter registro A para o IP principal. |
| `TIMEZONE` | Fuso horário (ex.: `America/Sao_Paulo`). |
| `PHP_VERSIONS` | Versões do PHP gerenciadas pelo ISPConfig (ex.: `8.4,8.5`, via repositório Sury). |
| `PHP_EXTENSIONS` / `PHP_EXTRA_EXTENSIONS` | Extensões instaladas por versão via apt. As indisponíveis são avisadas e ignoradas. |
| `INSTALL_MAIL`, `WEBMAIL` | Postfix, Dovecot e Rspamd pelo ISPConfig; Roundcube com `WEBMAIL=y`. |
| `INSTALL_DNS` | `n` deixa o bind só como resolvedor local (DNS na Cloudflare ou no registrador). |
| `INSTALL_MONIT`, `MONIT_ALERT_EMAIL` | Monit para monitorar nginx, MariaDB, PHP-FPM, SSH, FTP. |
| `CLOUDFLARE`, `CLOUDFLARE_ONLY` | IP real do visitante via `CF-Connecting-IP`; `y` limita a porta 443 aos IPs da Cloudflare. |
| `INSTALL_DOCKER`, `INSTALL_PM2` | Docker e Node.js com PM2 (opcionais). |
| `INSTALL_MONITORING`, `GRAFANA_FQDN` | Prometheus, exporters e Grafana. Com `GRAFANA_FQDN`, o Grafana fica em HTTPS só para `ADMIN_IPS`. |
| `SSH_PORT`, `ADMIN_IPS`, `FTP_PASV_RANGE` | Rede e acesso. `ADMIN_IPS` vazio deixa SSH e painel abertos (não recomendado). |
| `DB_RAM_PERCENT`, `DB_MAX_CONNECTIONS`, `DB_SQL_MODE` | Tuning do MariaDB (padrão: 40% da RAM). |
| `REDIS_MAXMEMORY`, `REDIS_QUEUE_MAXMEMORY` | Memória das instâncias Redis de cache e de filas. |
| `FASTCGI_CACHE_SIZE` | Tamanho da zona de cache FastCGI do nginx. |
| `NGINX_EXTRA_MODULES` | Módulos extras (pacotes Debian `libnginx-mod-http-*`). |
| `CPU_GOVERNOR` | Governador de CPU em servidor físico. Vazio = não alterar. |
| `BACKUP_REMOTE`, `BACKUP_RETENTION_DAYS` | Destino rclone (tipo crypt) e retenção do backup noturno. |

## Passos

| Passo | O que faz |
|---|---|
| 00 preflight | Debian 13, systemd, não-WSL, FQDN com registro A = IP local, RAM/disco, portas |
| 10 base | Upgrade, chrony, timezone, hostname/hosts, sysctl (BBR, backlog, keepalive), journald limitado a 1G |
| 12 memória | **zram** (zstd) com swapfile de reserva, **THP=madvise**, dirty pages em bytes, `overcommit=1`, `swappiness=20` e proteção **OOM** (cai um worker PHP antes de MariaDB/nginx) |
| 13 os-tuning | Limites de arquivos, hardening de kernel/rede, governador de CPU, `irqbalance`, `smartmontools`, `needrestart` automático, TRIM em SSD |
| 15 firewall | ufw (único dono do firewall): 80/443/21/FTP passivo/53 abertas; SSH, 8080 e 8081 só para `ADMIN_IPS` |
| 19 reboot-gate | Pausa (código 75) se for preciso reiniciar após atualização de kernel |
| 20 ispconfig | Autoinstaller oficial com nginx, PHP e Monit; SSH hardening (se houver chave); unattended-upgrades; grava `/root/.my.cnf` |
| 25 close-services | Monit web (2812), Managesieve (4190) e bind9 (53) só em localhost |
| 30 mariadb | `99-hosting.cnf` calculado pela RAM, durabilidade total, escuta só em localhost |
| 40 php | Extensões via apt e `99-hosting.ini`: OPcache 512M (compartilhado por versão), JIT, realpath cache, upload 100M, `expose_php=Off` |
| 50 nginx | gzip e Brotli, cache de navegador por tipo, `open_file_cache`, zona FastCGI cache e snippets |
| 51 default-site | Site padrão (catch-all) em 80/443 com página 404 neutra e certificado autoassinado: domínios sem site cadastrado nunca caem no site de outro |
| 52 cloudflare | IP real via `CF-Connecting-IP` (faixas oficiais, só para conexões da Cloudflare) e atualização semanal; `CLOUDFLARE_ONLY=y` restringe a 443 |
| 55 redis | 2 instâncias **com senha**, só em localhost: **cache** `:6381` (allkeys-lru, sem persistência) e **filas** `:6380` (noeviction + AOF). A `:6379` é do Rspamd e não é alterada |
| 60 fail2ban | Jails do sshd e recidive, backend systemd |
| 65 cron | `cron` garantido, `sysstat` ligado, alerta diário de disco a partir de 85% |
| 70 backup | rclone **crypt**, dump dos bancos, retenção configurável, execução às 03:00 |
| 80 docker | `docker.io` e compose (opcional) |
| 85 pm2 | Node.js e PM2 com usuário próprio `pm2app` (opcional) |
| 86 devtools | WP-CLI (release oficial com checksum conferido) e Composer |
| 90 monitoring | Prometheus, exporters (node, mysql, nginx, redis) e Grafana, tudo em `127.0.0.1` |
| 91 grafana-proxy | Grafana em `https://GRAFANA_FQDN` (vhost próprio, Let's Encrypt, só para `ADMIN_IPS`) |
| 99 verify | Verificações finais (serviços, `nginx -t`, `php-fpm -t`, portas públicas, BBR, gzip) |

## Cadastrando sites

Os sites são criados normalmente no painel do ISPConfig. O repositório fornece **snippets de diretivas nginx**
prontos, para escolher no campo "Diretivas nginx" do site:

| Snippet | Uso |
|---|---|
| WordPress (com cache) | `try_files`, bloqueios e **microcache FastCGI** (ignora login, carrinho e POST) |
| WordPress (sem cache) | Mesmo conjunto, sem cache |
| Laravel | `public/`, bloqueio de arquivos sensíveis |
| `nginx/snippets/sites/*` | Exemplos por site (WordPress, app PHP, site estático e app Node/PM2) |

O painel bloqueia `include` no campo de diretivas, então os snippets precisam ser gravados por inteiro.
O `tools/sync-directive-snippets.py` faz isso: lê os arquivos, resolve os `include`, valida contra a blacklist
do ISPConfig e grava na tabela `directive_snippets` (rode no servidor, como root).

```bash
sudo python3 -I tools/sync-directive-snippets.py --dry-run    # só mostra
sudo python3 -I tools/sync-directive-snippets.py              # grava
```

Depois de gravar, o cliente precisa ter "Limit of Directive Snippets" habilitado para ver a lista no site.
Escreva `location` aninhado com o pai em várias linhas e o filho em uma linha: o ISPConfig quebra o vhost com
`location a { location b { ... } }` em uma linha só.

## Cache e economia de banda

- **Brotli + gzip** com lista explícita de tipos (não comprime imagens nem arquivos compactados).
- **Cache de navegador** por Content-Type: CSS/JS 1 dia, imagens 30 dias, fontes 365 dias.
- **Microcache FastCGI** opt-in por site (snippet WordPress), com bypass de login, carrinho e POST.
- **OPcache, realpath cache e Redis** (cache e filas) reduzem CPU e disco do PHP.
- **HTTP/2 e HTTP/3:** o nginx do Debian tem `http_v3`; habilite o HTTP/2 por site no painel.
- Maior ganho adicional: **CDN na frente** (Cloudflare etc.) para arquivos estáticos.

## E-mail, Cloudflare, Docker e PM2

- **E-mail** (`INSTALL_MAIL=y`): Postfix, Dovecot e Rspamd pelo ISPConfig; portas 25/110/143/465/587/993/995
  abertas. Para entregar bem, configure **PTR (rDNS), SPF, DKIM e DMARC** e confirme com o provedor que a
  porta 25 está liberada.
- **Cloudflare:** os registros `A`/`AAAA` dos sites podem ficar **laranja** (proxy). **Painel, `mail.`, `imap`,
  `smtp`, FTP e o hostname do servidor ficam em nuvem cinza (DNS only)**, pois a Cloudflare não faz proxy de
  e-mail nem de FTP. Em modo de criptografia *Full (strict)*, mantenha SSL válido na origem (Let's Encrypt
  pelo painel). *Always HTTPS* na Cloudflare pode atrapalhar a emissão do certificado (validação HTTP-01) quando
  a origem ainda não tem 443 válido.
- **Docker:** publique portas com `-p 127.0.0.1:PORTA:PORTA` e exponha pelo nginx (proxy). Portas publicadas
  sem isso **ignoram o ufw**; o `99-verify` avisa se houver container exposto.
- **PM2** gerencia apps Node.js (reinício em falha, subida no boot, logs). Se ligado (`INSTALL_PM2=y`), roda
  como `pm2app` (não root) e a app é exposta pelo nginx com `snippets/node-proxy.conf`.

## Memória e paginação (passo 12)

Em servidores com bastante RAM e vários serviços (MariaDB, PHP-FPM, Redis, cache de disco):

- **zram** (¼ da RAM, máximo 8G, zstd): páginas frias são comprimidas em RAM, não vão para o disco.
- **THP=madvise:** `always` causa picos de latência no MariaDB e no Redis.
- **Dirty pages em bytes** (256M/1G): evita gravações de vários GB de uma vez.
- **`overcommit_memory=1`:** exigência do Redis para `fork()` no snapshot/AOF.
- **OOM:** `OOMScoreAdjust` negativo em MariaDB, nginx, Redis e ssh, e positivo no PHP-FPM.
- O MariaDB usa `DB_RAM_PERCENT`% da RAM (padrão 40%); o restante fica para PHP e cache de disco.

## Extensões PHP

Instaladas por versão via apt (Sury) conforme `PHP_EXTENSIONS`.
`swoole`, `rdkafka`, `grpc` e `memcached` existem para 8.4 e 8.5: ative em `PHP_EXTRA_EXTENSIONS="swoole rdkafka grpc"`.
`xdebug` é instalado **desativado** (ative só em desenvolvimento). O **ionCube** não tem pacote e exige
instalação manual.

## nginx: por que não compilar

Os módulos usados existem como **pacote Debian** (`libnginx-mod-http-*`): Brotli, headers-more, WebDAV
(`dav-ext`), NJS (`js`) e GeoIP2 (esse precisa da base MaxMind, por conta do usuário). HTTP/2 e HTTP/3 já vêm no
nginx 1.26 do Debian. Não há pacote do ngx_pagespeed (descontinuado); use uma CDN para otimizar imagens, JS e CSS.

O ISPConfig espera o nginx do Debian (caminhos e serviço). Um nginx compilado à mão não recebe correção de
segurança pelo apt e atrapalha o `ispconfig_update`.

## Decisões de arquitetura

- **nginx e PHP vêm de pacotes** (Debian e Sury): recebem correções de segurança via apt e o ISPConfig continua
  atualizável.
- **Os pools PHP-FPM são do ISPConfig** (um por site, com usuário próprio). Não existe pool global em `www-data`.
- **Nenhuma senha no git.** `config/env` é ignorado; as senhas são geradas na instalação.
- **Todo tuning é validado** (`nginx -t`, `php-fpm -t`, MariaDB subindo) e **revertido automaticamente** se falhar.
- **ufw é o único dono do firewall:** o autoinstaller roda com `--no-firewall`.

## Ferramentas (`tools/`)

| Ferramenta | Uso |
|---|---|
| `sync-directive-snippets.py` | Grava os snippets nginx no painel (veja "Cadastrando sites") |
| `scan-sites.sh` | Procura sinais de malware em sites PHP/WordPress. Somente leitura. Rode em um backup extraído **antes** de restaurar sites de outro servidor. |
| `clean-backup.sh` | Gera uma cópia limpa de um backup, sem alterar o original |
| `scan-db.py` | Análise somente leitura de dumps `.sql`/`.sql.gz` |

## Estrutura do repositório

```
install.sh        executor dos passos
config/           env.example (modelo de configuração)
lib/              funções comuns dos passos
steps/            passos numerados (00 a 99)
nginx/            conf.d, snippets e páginas de erro
php/              modelo do 99-hosting.ini
tools/            utilitários (scan, snippets, backup)
```
