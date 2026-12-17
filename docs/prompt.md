# Brief do projeto (estado atual)

Hospedagem profissional em **Debian 13** para Laravel, WordPress e SaaS, gerenciada pelo **ISPConfig 3.3.3** (autoinstaller oficial), com tuning por drop-ins.

- **Web**: nginx do Debian (módulos por pacote: Brotli, headers-more, dav-ext, NJS, GeoIP2; HTTP/2/3), Cloudflare na frente (IP real via `CF-Connecting-IP`).
- **PHP-FPM 8.4 e 8.5** (Sury) com pool **por site** do ISPConfig; OPcache/JIT; extensões: bcmath gmp intl mbstring xml curl soap zip gd sqlite3 pgsql mysql apcu yaml mongodb igbinary imagick (+ swoole/rdkafka/grpc opcionais; xdebug só em dev).
- **MariaDB** tunado pela RAM; **Redis** em duas instâncias com senha (cache :6381, filas :6380; a :6379 é do Rspamd).
- **Mail**: Postfix, Dovecot, Rspamd, Roundcube. **FTP**: pure-ftpd. **DNS**: bind9 (opcional).
- **Segurança**: ufw (dono único), SSH por chave, Fail2Ban, unattended-upgrades, Monit, OOM-protect.
- **Memória/paginação**: zram, THP=madvise, dirty bytes, overcommit=1.
- **Opcionais**: Docker, Node+PM2.
- **Observabilidade**: Prometheus + exporters (node, mysql, nginx, redis) + Grafana, só em localhost.
- **Backup**: rclone crypt (Drive) + dumps de banco, retenção.

Objetivo: instalação idempotente, validada e reversível, de alta performance e baixo consumo de banda. Veja `README.md`.
