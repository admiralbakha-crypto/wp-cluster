#!/usr/bin/env bash
# Бэкап файлов WordPress (темы, плагины, загрузки). Запускается на web от root.
set -euo pipefail
BASE=/var/backups/wp/files
umask 077
mkdir -p "$BASE"
out="$BASE/wp-content-$(date +%F_%H-%M-%S).tar.gz"
tar -C /var/www/wordpress -czf "$out.tmp" wp-content
mv "$out.tmp" "$out"
find "$BASE" -name '*.tar.gz' -mtime +7 -delete
echo "OK: $out"
