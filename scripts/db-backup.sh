#!/usr/bin/env bash
# Потабличный бэкап БД со slave с позицией бинлога. Запускается на slave от root.
set -euo pipefail
source "$(dirname "$0")/backup.env"     # DB_NAME
BASE=/var/backups/wp/db
STAMP=$(date +%F_%H-%M-%S)
TMP="$BASE/.tmp-$STAMP"
umask 077
exec 9>/run/db-backup.lock
flock -n 9 || { echo "бэкап уже идёт"; exit 1; }
mkdir -p "$TMP"

cleanup() {
  mysql -e 'START REPLICA SQL_THREAD' 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

# останавливаем применение изменений: все таблицы соответствуют одной позиции
mysql -e 'STOP REPLICA SQL_THREAD'
status=$(mysql -e 'SHOW REPLICA STATUS\G')
field() { awk -F': ' -v k="$1" '$1 ~ "^ *"k"$" {print $2; exit}' <<<"$status"; }
file=$(field Relay_Source_Log_File)
pos=$(field Exec_Source_Log_Pos)
own=$(mysql -N -B -e 'SHOW MASTER STATUS' | awk '{print $1" "$2}')

{
  echo "date:            $(date -Is)"
  echo "master_log_file: ${file:-unknown}"
  echo "master_log_pos:  ${pos:-unknown}"
  echo "slave_log:       $own"
  echo "gtid_executed:   $(mysql -N -B -e 'SELECT REPLACE(@@global.gtid_executed, CHAR(10), "")')"
} > "$TMP/position.txt"

tables=$(mysql -N -B -e "SHOW FULL TABLES FROM \`$DB_NAME\` WHERE Table_type='BASE TABLE'" | cut -f1)
for t in $tables; do
  {
    echo "-- binlog master: file=$file position=$pos"
    mysqldump --single-transaction --set-gtid-purged=OFF --no-tablespaces --triggers "$DB_NAME" "$t"
  } | gzip > "$TMP/$t.sql.gz"
done

[[ -n $tables ]] || { echo "в базе $DB_NAME нет таблиц, бэкап не сохраняю"; exit 1; }
mv "$TMP" "$BASE/$STAMP"
find "$BASE" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} +
echo "OK: $BASE/$STAMP ($(wc -w <<<"$tables") таблиц, $file:$pos)"
