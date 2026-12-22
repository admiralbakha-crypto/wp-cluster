#!/usr/bin/env bash
# iptables по ролям: firewall.sh web|db-master|db-slave|monitoring
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
require_vm
role=${1:?роль}

apt_install iptables iptables-persistent

allow() { # порт [источник]
  iptables -A INPUT -p tcp --dport "$1" ${2:+-s "$2"} -j ACCEPT
}

iptables -P INPUT ACCEPT
iptables -F INPUT
iptables -A INPUT -i lo -j ACCEPT
iptables -A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT -p icmp -j ACCEPT
allow 22
allow 9100 "$MON_IP"
case $role in
  web)        allow 80; allow 9113 "$MON_IP"
              # HTTPS нет: отказываем сразу, чтобы браузер без ожидания перешёл на http
              iptables -A INPUT -p tcp --dport 443 -j REJECT --reject-with tcp-reset ;;
  db-master)  allow 3306 "$WEB_IP"; allow 3306 "$DB_SLAVE_IP"; allow 9104 "$MON_IP" ;;
  db-slave)   allow 3306 "$WEB_IP"; allow 9104 "$MON_IP" ;;  # 3306 нужен, если slave станет master
  monitoring) allow 3000; allow 9090 ;;
  *) die "неизвестная роль $role" ;;
esac
iptables -P INPUT DROP
netfilter-persistent save >/dev/null
