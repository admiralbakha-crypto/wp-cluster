#!/usr/bin/env bash
# monitoring: Prometheus + Grafana (datasource и дашборд подключаются сами)
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
require_vm

log "Prometheus"
apt_install prometheus prometheus-node-exporter curl gpg
sed -e "s/__WEB_IP__/$WEB_IP/" -e "s/__DB_MASTER_IP__/$DB_MASTER_IP/" \
    -e "s/__DB_SLAVE_IP__/$DB_SLAVE_IP/" "$ROOT/configs/prometheus/prometheus.yml" \
    > /etc/prometheus/prometheus.yml
install -m 644 "$ROOT/configs/prometheus/alerts.yml" /etc/prometheus/alerts.yml
promtool check config /etc/prometheus/prometheus.yml
enable_restart prometheus prometheus-node-exporter

log "Grafana"
if ! dpkg -s grafana >/dev/null 2>&1; then
  if compgen -G "$ROOT/cache/grafana*.deb" >/dev/null; then
    apt_install "$ROOT"/cache/grafana*.deb
  else
    install -d /etc/apt/keyrings
    curl -fsSL --retry 3 https://apt.grafana.com/gpg.key -o /etc/apt/keyrings/grafana.asc
    echo "deb [signed-by=/etc/apt/keyrings/grafana.asc] https://apt.grafana.com stable main" \
      > /etc/apt/sources.list.d/grafana.list
    apt_install grafana
  fi
fi
install -d /etc/grafana/provisioning/{datasources,dashboards} /var/lib/grafana/dashboards
install -m 644 "$ROOT/configs/grafana/datasource.yml" /etc/grafana/provisioning/datasources/project.yml
install -m 644 "$ROOT/configs/grafana/dashboards.yml" /etc/grafana/provisioning/dashboards/project.yml
install -m 644 "$ROOT/configs/grafana/dashboard.json" /var/lib/grafana/dashboards/wpcluster.json
enable_restart grafana-server
for _ in {1..60}; do curl -fs http://localhost:3000/api/health >/dev/null && break; sleep 2; done
grafana_ok() { curl -fs -u "admin:$GRAFANA_PASS" http://localhost:3000/api/user >/dev/null; }
if ! grafana_ok; then
  # пути как у службы (/etc/default/grafana-server), иначе cli меняет пароль в другой базе
  grafana cli --homepath /usr/share/grafana --config /etc/grafana/grafana.ini \
    --configOverrides "cfg:default.paths.data=/var/lib/grafana cfg:default.paths.logs=/var/log/grafana" \
    admin reset-admin-password "$GRAFANA_PASS" >/dev/null || true
  chown -R grafana:grafana /var/lib/grafana /var/log/grafana
fi
grafana_ok || die "пароль admin в Grafana не установлен"

bash "$ROOT/scripts/firewall.sh" monitoring
log "готово: Prometheus http://$MON_IP:9090 , Grafana http://$MON_IP:3000"
