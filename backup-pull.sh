#!/usr/bin/env bash
# Запускается НА ХОСТЕ: делает свежий бэкап на серверах и скачивает его в ./backups
set -euo pipefail
cd "$(dirname "$0")"
source config.env
mkdir -p backups/db backups/files
chmod 700 backups
SSH_OPTS=(-o StrictHostKeyChecking=accept-new)

pull() { # ip скрипт подкаталог
  local dest="$SSH_USER@$1"
  ssh -t "${SSH_OPTS[@]}" "$dest" "sudo sh -c '/opt/wp-cluster/$2 &&
    cd /var/backups/wp/$3 && latest=\$(ls | sort | tail -1) &&
    umask 077 && rm -f /tmp/pull.tar && tar -cf /tmp/pull.tar \"\$latest\" && chown $SSH_USER /tmp/pull.tar'"
  scp -q "${SSH_OPTS[@]}" "$dest:/tmp/pull.tar" "backups/$3/.pull.tar"
  ssh "${SSH_OPTS[@]}" "$dest" 'rm -f /tmp/pull.tar'
  tar -C "backups/$3" -xf "backups/$3/.pull.tar"
  rm "backups/$3/.pull.tar"
}

pull "$DB_SLAVE_IP" db-backup.sh db
pull "$WEB_IP" files-backup.sh files
echo
cat "$(ls -d backups/db/*/ | sort | tail -1)position.txt"
ls backups/files | tail -1
