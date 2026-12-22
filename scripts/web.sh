#!/usr/bin/env bash
# web: Nginx (балансировщик) -> 2 backend Apache -> WordPress
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
require_vm
WP=/var/www/wordpress
WPCLI=/usr/local/bin/wp

log "Apache: два backend на 8081 и 8082"
apt_install apache2 libapache2-mod-php php-cli php-mysql php-curl php-gd php-mbstring php-xml php-zip curl cron
install -m 644 "$ROOT/configs/apache/ports.conf" /etc/apache2/ports.conf
install -m 644 "$ROOT/configs/apache/wp-backends.conf" /etc/apache2/sites-available/wp-backends.conf
a2dissite -q 000-default >/dev/null || true
a2ensite -q wp-backends >/dev/null
a2enmod -q headers rewrite >/dev/null
enable_restart apache2

log "Nginx: балансировка"
apt_install nginx prometheus-node-exporter prometheus-nginx-exporter
install -m 644 "$ROOT/configs/nginx/lb.conf" /etc/nginx/sites-available/lb.conf
ln -sfn /etc/nginx/sites-available/lb.conf /etc/nginx/sites-enabled/lb.conf
rm -f /etc/nginx/sites-enabled/default
nginx -t -q
enable_restart nginx
echo 'ARGS="--nginx.scrape-uri=http://127.0.0.1:8088/stub_status"' > /etc/default/prometheus-nginx-exporter
enable_restart prometheus-node-exporter prometheus-nginx-exporter

log "WordPress"
if [[ ! -f $WP/wp-load.php ]]; then
  src="$ROOT/cache/wordpress.tar.gz"
  [[ -f $src ]] || { src=/tmp/wordpress.tar.gz; curl -fsSL --retry 3 -o "$src" https://wordpress.org/latest.tar.gz; }
  tar -xzf "$src" -C /var/www
fi
if [[ ! -x $WPCLI ]]; then
  if [[ -f $ROOT/cache/wp-cli.phar ]]; then install -m 755 "$ROOT/cache/wp-cli.phar" $WPCLI
  else
    curl -fsSL --retry 3 -o $WPCLI https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
    chmod 755 $WPCLI
  fi
fi

salt() { openssl rand -hex 32; }
cat > $WP/wp-config.php <<PHP
<?php
define('DB_NAME', '$DB_NAME');
define('DB_USER', '$DB_USER');
define('DB_PASSWORD', '$DB_PASS');
define('DB_HOST', '$DB_MASTER_IP');
define('DB_CHARSET', 'utf8mb4');
define('DB_COLLATE', '');
define('WP_HOME', 'http://$WEB_IP');
define('WP_SITEURL', 'http://$WEB_IP');
define('AUTH_KEY', '$(salt)');
define('SECURE_AUTH_KEY', '$(salt)');
define('LOGGED_IN_KEY', '$(salt)');
define('NONCE_KEY', '$(salt)');
define('AUTH_SALT', '$(salt)');
define('SECURE_AUTH_SALT', '$(salt)');
define('LOGGED_IN_SALT', '$(salt)');
define('NONCE_SALT', '$(salt)');
\$table_prefix = 'wp_';
if (!defined('ABSPATH')) define('ABSPATH', __DIR__ . '/');
require_once ABSPATH . 'wp-settings.php';
PHP

if [[ -f $ROOT/restore/wp-content.tar.gz ]]; then
  log "Восстановление wp-content из бэкапа"
  tar -xzf "$ROOT/restore/wp-content.tar.gz" -C $WP
fi
chown -R www-data:www-data $WP
chmod 640 $WP/wp-config.php

wpc() { sudo -u www-data $WPCLI --path=$WP "$@"; }
if ! wpc core is-installed 2>/dev/null; then
  wpc core install --url="http://$WEB_IP" --title="$WP_TITLE" --admin_user="$WP_ADMIN" \
    --admin_password="$WP_ADMIN_PASS" --admin_email="$WP_ADMIN_EMAIL" --skip-email
  wpc post create --post_title="Проверка восстановления" \
    --post_content="Эта запись должна пережить аварию." --post_status=publish
fi

install -d /opt/wp-cluster
install -m 700 "$ROOT/scripts/files-backup.sh" /opt/wp-cluster/
install -m 644 "$ROOT/cron/files-backup" /etc/cron.d/files-backup
enable_restart cron
bash "$ROOT/scripts/firewall.sh" web

# Host обязателен: иначе WordPress ответит 301 на адрес из WP_HOME
code=$(curl -s -m 30 -o /dev/null -w '%{http_code}' -H "Host: $WEB_IP" "http://127.0.0.1/")
[[ $code == 200 ]] || die "сайт отвечает $code"
log "web готов: http://$WEB_IP"
