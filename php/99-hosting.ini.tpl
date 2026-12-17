; Gerado por ispconfig-stack para PHP @VERSION@
expose_php = Off
date.timezone = @TIMEZONE@
memory_limit = 256M
max_execution_time = 60
upload_max_filesize = 64M
post_max_size = 64M
display_errors = Off
log_errors = On
zend.assertions = -1

; Cache de resolucao de paths (menos stat() em disco)
realpath_cache_size = 4096K
realpath_cache_ttl = 600

; OPcache compartilhado entre todos os sites da versao
opcache.enable = 1
opcache.enable_cli = 0
opcache.memory_consumption = 256
opcache.interned_strings_buffer = 32
opcache.max_accelerated_files = 50000
opcache.validate_timestamps = 1
opcache.revalidate_freq = 10
opcache.save_comments = 1
opcache.jit = tracing
opcache.jit_buffer_size = 64M

; Sessoes
session.use_strict_mode = 1
session.cookie_httponly = 1
session.cookie_samesite = Lax
