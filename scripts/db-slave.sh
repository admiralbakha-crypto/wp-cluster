#!/usr/bin/env bash
# MySQL slave: копия базы с master + GTID-репликация + cron бэкапа
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
source "$ROOT/scripts/mysql-exporter.sh"
require_vm

replica_ok() {
  local s; s=$(mysql -e 'SHOW REPLICA STATUS\G')
  grep -q 'Replica_IO_Running: Yes' <<<"$s" && grep -q 'Replica_SQL_Running: Yes' <<<"$s"
}

log "MySQL slave"
apt_install mysql-server cron
install -m 644 "$ROOT/configs/mysql/slave.cnf" /etc/mysql/mysql.conf.d/zz-replication.cnf
enable_restart mysql

install -d /opt/wp-cluster
install -m 700 "$ROOT/scripts/db-backup.sh" /opt/wp-cluster/
echo "DB_NAME=$DB_NAME" > /opt/wp-cluster/backup.env

if replica_ok; then
  log "репликация уже работает, данные не трогаю"
else
  # сначала убеждаемся, что master доступен, и только потом что-то удаляем
  MYSQL_PWD="$REPL_PASS" mysql -h "$DB_MASTER_IP" -u repl -e "USE \`$DB_NAME\`" \
    || die "master $DB_MASTER_IP недоступен, данные slave не изменены"
  if [[ -n $(sql "SHOW DATABASES LIKE '$DB_NAME'") ]]; then
    log "на slave уже есть база, сохраняю страховочный бэкап"
    /opt/wp-cluster/db-backup.sh
  fi

  log "копирую базу с master и включаю репликацию"
  sql "STOP REPLICA; RESET REPLICA ALL;
       SET GLOBAL super_read_only=OFF; SET GLOBAL read_only=OFF;
       DROP DATABASE IF EXISTS \`$DB_NAME\`; RESET MASTER;"
  MYSQL_PWD="$REPL_PASS" mysqldump -h "$DB_MASTER_IP" -u repl --single-transaction \
    --set-gtid-purged=ON --no-tablespaces --databases "$DB_NAME" | mysql
  sql "CHANGE REPLICATION SOURCE TO SOURCE_HOST='$DB_MASTER_IP', SOURCE_USER='repl',
         SOURCE_PASSWORD='$REPL_PASS', SOURCE_AUTO_POSITION=1, SOURCE_SSL=1;
       START REPLICA;"
fi

# пользователи нужны локально (на случай переключения slave -> master)
sql "SET GLOBAL super_read_only=OFF;
     SET sql_log_bin=0;
     CREATE USER IF NOT EXISTS '$DB_USER'@'$WEB_IP' IDENTIFIED BY '$DB_PASS';
     GRANT ALL ON \`$DB_NAME\`.* TO '$DB_USER'@'$WEB_IP';"
setup_mysql_exporter
sql "SET GLOBAL super_read_only=ON;"

install -m 644 "$ROOT/cron/db-backup" /etc/cron.d/db-backup
enable_restart cron
bash "$ROOT/scripts/firewall.sh" db-slave

for _ in {1..30}; do replica_ok && break; sleep 2; done
mysql -e 'SHOW REPLICA STATUS\G'
replica_ok || die "репликация не запустилась, смотрите Last_IO_Error / Last_SQL_Error выше"
log "slave готов"
