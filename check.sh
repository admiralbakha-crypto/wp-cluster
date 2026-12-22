#!/usr/bin/env bash
# Запускается НА ХОСТЕ: проверка всей системы (удобно для скриншотов)
cd "$(dirname "$0")" || exit 1
source config.env

h() { echo -e "\n===== $* ====="; }

h "1. Сайт и балансировка (backend должен чередоваться)"
for _ in 1 2 3 4; do
  curl -s -m 10 -o /dev/null -D - "http://$WEB_IP/" | grep -iE '^(HTTP|X-Backend)' | tr -d '\r' | paste -sd' '
done

h "2. Репликация MySQL (пароль sudo на db-slave)"
ssh -t "$SSH_USER@$DB_SLAVE_IP" "sudo mysql -e 'SHOW REPLICA STATUS\G'"

h "3. Цели Prometheus (1 = UP)"
curl -s -m 10 "http://$MON_IP:9090/api/v1/query?query=up" | python3 -c '
import json, sys
for r in json.load(sys.stdin)["data"]["result"]:
    m = r["metric"]; print("  %-11s %-6s %s" % (m.get("host", "-"), m["job"], r["value"][1]))'
