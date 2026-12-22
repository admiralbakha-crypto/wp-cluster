#!/usr/bin/env bash
# Запускается НА ХОСТЕ (Arch). Разворачивает роли на ВМ по SSH.
#   ./deploy.sh all                 чистая установка
#   ./deploy.sh all --restore       восстановление из ./backups
#   ./deploy.sh web [--restore]     одна роль: db-master | db-slave | web | monitoring
set -euo pipefail
umask 077
cd "$(dirname "$0")"
source config.env
[[ -f secrets.env ]] || { echo "нет secrets.env: запустите ./gen-secrets.sh"; exit 1; }

target=${1:-}; restore=${2:-}
declare -A IP=([db-master]=$DB_MASTER_IP [db-slave]=$DB_SLAVE_IP [web]=$WEB_IP [monitoring]=$MON_IP)
case $target in
  all) roles=(db-master db-slave web monitoring) ;;
  db-master|db-slave|web|monitoring) roles=("$target") ;;
  *) echo "использование: $0 all|db-master|db-slave|web|monitoring [--restore]"; exit 1 ;;
esac

if [[ $restore == --restore ]]; then
  db=$(ls -d backups/db/*/ 2>/dev/null | sort | tail -1 || true)
  files=$(ls backups/files/*.tar.gz 2>/dev/null | sort | tail -1 || true)
  [[ -n $db && -n $files ]] || { echo "в ./backups нет бэкапов (сначала ./backup-pull.sh)"; exit 1; }
  echo "восстанавливаю из: $db и $files"
elif [[ -n $restore ]]; then
  echo "неизвестный параметр $restore"; exit 1
fi

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
SSH_OPTS=(-o StrictHostKeyChecking=accept-new)
start=$SECONDS

for role in "${roles[@]}"; do
  echo -e "\n########## $role (${IP[$role]}) ##########"
  rm -rf "$work/p"; mkdir -p "$work/p"
  cp -r config.env secrets.env lib scripts configs cron "$work/p/"
  # из кэша берём только то, что нужно этой роли
  mkdir -p "$work/p/cache"
  if [[ $role == web ]]; then cp cache/wordpress.tar.gz cache/wp-cli.phar "$work/p/cache/" 2>/dev/null || true; fi
  if [[ $role == monitoring ]]; then cp cache/grafana*.deb "$work/p/cache/" 2>/dev/null || true; fi
  if [[ $restore == --restore ]]; then
    mkdir -p "$work/p/restore"
    [[ $role == db-master ]] && cp -r "$db" "$work/p/restore/db"
    [[ $role == web ]] && cp "$files" "$work/p/restore/wp-content.tar.gz"
  fi
  tar -C "$work/p" -czf "$work/p.tar.gz" .
  dest="$SSH_USER@${IP[$role]}"
  scp -q "${SSH_OPTS[@]}" "$work/p.tar.gz" "$dest:/tmp/wp-cluster.tar.gz"
  # ssh -t: чтобы sudo мог спросить пароль
  ssh -t "${SSH_OPTS[@]}" "$dest" 'set -e
    d=$(mktemp -d); tar -C "$d" -xzf /tmp/wp-cluster.tar.gz; rm /tmp/wp-cluster.tar.gz
    rc=0; sudo bash "$d/scripts/'"$role"'.sh" || rc=$?
    rm -rf "$d"; exit $rc'
done
t=$((SECONDS-start))
echo -e "\nГОТОВО за $((t/60)) мин $((t%60)) с. Сайт: http://$WEB_IP"
