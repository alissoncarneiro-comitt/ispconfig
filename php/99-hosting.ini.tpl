; Gerado por ispconfig-stack para PHP @VERSION@
expose_php = Off
date.timezone = @TIMEZONE@
memory_limit = 256M          ; por site: ajuste no painel (PHP settings) se precisar
max_input_vars = 5000        ; WooCommerce/menus do WordPress estouram o padrao de 1000
max_execution_time = 300     ; servidor antigo: 300 a 6000. Por site: ajuste no painel
upload_max_filesize = 100M
post_max_size = 100M
display_errors = Off
log_errors = On
zend.assertions = -1

; Cache de resolucao de paths (menos stat() em disco)
realpath_cache_size = 4096K
realpath_cache_ttl = 600

; OPcache compartilhado entre todos os sites da versao
opcache.enable = 1
opcache.enable_cli = 0
; OPcache e UM por versao do PHP, dividido entre TODOS os sites dessa versao
opcache.memory_consumption = 512
opcache.interned_strings_buffer = 64
opcache.max_accelerated_files = 100000
opcache.validate_timestamps = 1
opcache.revalidate_freq = 10
opcache.save_comments = 1
opcache.jit = tracing
opcache.jit_buffer_size = 64M

; Sessoes
session.use_strict_mode = 1
session.cookie_httponly = 1
session.cookie_samesite = Lax
