#!/usr/bin/env bash
# MySQL master: база, пользователи, восстановление из бэкапа (если есть restore/db)
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
source "$ROOT/scripts/mysql-exporter.sh"
require_vm

log "MySQL master"
apt_install mysql-server
install -m 644 "$ROOT/configs/mysql/master.cnf" /etc/mysql/mysql.conf.d/zz-replication.cnf
enable_restart mysql

sql "CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4;
     CREATE USER IF NOT EXISTS '$DB_USER'@'$WEB_IP' IDENTIFIED BY '$DB_PASS';
     ALTER USER '$DB_USER'@'$WEB_IP' IDENTIFIED BY '$DB_PASS';
     GRANT ALL ON \`$DB_NAME\`.* TO '$DB_USER'@'$WEB_IP';
     CREATE USER IF NOT EXISTS 'repl'@'$DB_SLAVE_IP' IDENTIFIED BY '$REPL_PASS';
     ALTER USER 'repl'@'$DB_SLAVE_IP' IDENTIFIED BY '$REPL_PASS';
     GRANT REPLICATION SLAVE, REPLICATION CLIENT, SELECT, RELOAD, PROCESS, SHOW VIEW, TRIGGER
       ON *.* TO 'repl'@'$DB_SLAVE_IP';"

if [[ -d "$ROOT/restore/db" ]]; then
  log "Восстановление базы из бэкапа"
  for f in "$ROOT"/restore/db/*.sql.gz; do
    echo "  $(basename "$f" .sql.gz)"
    { echo "SET FOREIGN_KEY_CHECKS=0;"; zcat "$f"; } | mysql "$DB_NAME"
  done
fi

setup_mysql_exporter
bash "$ROOT/scripts/firewall.sh" db-master
log "master готов"
sql "SHOW MASTER STATUS"
