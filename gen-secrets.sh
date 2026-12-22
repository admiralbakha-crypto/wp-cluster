#!/usr/bin/env bash
# Создаёт secrets.env со случайными паролями. В git не попадает.
set -euo pipefail
cd "$(dirname "$0")"
[[ -f secrets.env ]] && { echo "secrets.env уже есть, не трогаю"; exit 0; }
umask 077
for v in DB_PASS REPL_PASS EXPORTER_PASS WP_ADMIN_PASS GRAFANA_PASS; do
  echo "$v=$(openssl rand -hex 12)"
done > secrets.env
echo "Готово: secrets.env (сохраните копию вне серверов)"
