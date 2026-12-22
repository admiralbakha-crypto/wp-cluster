#!/usr/bin/env bash
# Запускается НА ХОСТЕ после первой установки: сохраняет крупные загрузки в ./cache,
# чтобы восстановление шло быстрее и не зависело от внешних сайтов.
set -euo pipefail
cd "$(dirname "$0")"
source config.env
mkdir -p cache
curl -fL --retry 3 -o cache/wordpress.tar.gz https://wordpress.org/latest.tar.gz
curl -fL --retry 3 -o cache/wp-cli.phar https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
ssh "$SSH_USER@$MON_IP" 'rm -rf /tmp/gf && mkdir /tmp/gf && cd /tmp/gf && apt-get download grafana'
rm -f cache/grafana*.deb
scp -q "$SSH_USER@$MON_IP:/tmp/gf/grafana*.deb" cache/
ls -lh cache
