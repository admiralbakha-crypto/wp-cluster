# Отказоустойчивый веб-проект на WordPress

Nginx-балансировщик, MySQL master-slave, бэкапы, Prometheus + Grafana
и восстановление «с нуля» одной командой.

## Схема

    браузер ──► web 192.168.56.11
                 Nginx :80 ──► Apache :8081 ┐
                           └─► Apache :8082 ┴─► WordPress
                                                   │
                 db-master .12  ◄──────────────────┘
                      │ GTID-репликация (SSL)
                 db-slave .13   ── потабличный бэкап по cron
                 monitoring .14 ── Prometheus :9090, Grafana :3000

## Состав репозитория

| Путь | Что это |
|---|---|
| `config.env` | IP-адреса и настройки |
| `deploy.sh` | установка и восстановление (запуск с хоста) |
| `backup-pull.sh` | свежий бэкап и копирование на хост |
| `check.sh` | проверка балансировки, репликации, мониторинга |
| `scripts/` | установка ролей, firewall, скрипты бэкапа |
| `configs/` | MySQL, Apache, Nginx, Prometheus, Grafana |
| `cron/` | расписание бэкапов |
| `docs/DR-plan.md` | план аварийного восстановления |

`secrets.env`, `backups/` и `cache/` в git не попадают.

## 1. Подготовка ВМ (один раз)

4 чистые ВМ Ubuntu Server (24.04 или 22.04): `p-web`, `p-db-master`,
`p-db-slave`, `p-monitoring`. Каждой 2 ГБ RAM и 20 ГБ диска.
Адаптер 1: NAT, адаптер 2: виртуальный адаптер хоста (vboxnet0).
При установке включить OpenSSH server, пользователь с sudo.
Старые ВМ с адресами .11–.14 выключить.

На хосте при выключенной ВМ, для каждой из четырёх (иначе могут «уехать» часы):

    VBoxManage modifyvm p-web --rtc-use-utc on

На каждой ВМ задать статический IP (11, 12, 13 или 14 в конце).
Имя интерфейса проверить командой `ip -br a`:

    sudo tee /etc/netplan/60-hostonly.yaml >/dev/null <<NET
    network:
      version: 2
      ethernets:
        enp0s8:
          addresses: [192.168.56.11/24]
    NET
    sudo chmod 600 /etc/netplan/60-hostonly.yaml && sudo netplan apply

## 2. Установка (на хосте)

    nano config.env                 # пользователь SSH и IP
    ./gen-secrets.sh                # пароли
    [ -f ~/.ssh/id_ed25519 ] || ssh-keygen -t ed25519
    source config.env
    for ip in $WEB_IP $DB_MASTER_IP $DB_SLAVE_IP $MON_IP; do ssh-copy-id $SSH_USER@$ip; done

Выключить ВМ и сделать снимки «чистый сервер»:

    for vm in p-web p-db-master p-db-slave p-monitoring; do VBoxManage snapshot $vm take clean; done

Запустить ВМ и развернуть всё:

    ./deploy.sh all
    ./check.sh
    ./fetch-cache.sh

Сайт: http://192.168.56.11 (админка `/wp-admin`, пользователь `admin`).
Grafana: http://192.168.56.14:3000, пользователь `admin`.
Пароли: `WP_ADMIN_PASS` и `GRAFANA_PASS` в `secrets.env`.

## 3. Бэкапы

- БД: cron на db-slave каждые 6 часов, `/var/backups/wp/db/<дата>/`,
  по файлу на таблицу, позиция бинлога в `position.txt` и в начале каждого файла.
- Файлы: cron на web раз в сутки, `/var/backups/wp/files/`.
- Копия вне серверов: `./backup-pull.sh` (на хост, в `./backups`).

## 4. Демонстрация и скриншоты для проверяющего

1. `./deploy.sh all`, строка «ГОТОВО за …».
2. Сайт в браузере и админка WordPress; добавить запись с заметным названием.
3. `./check.sh`: backend чередуются, **весь** вывод `SHOW REPLICA STATUS`
   (`Replica_IO_Running: Yes`, `Replica_SQL_Running: Yes`), цели Prometheus.
4. Отказ одного backend. На web:
   `sudo iptables -I INPUT -p tcp --dport 8081 -j REJECT`, затем на хосте `./check.sh`
   (отвечает только 8082). Вернуть:
   `sudo iptables -D INPUT -p tcp --dport 8081 -j REJECT`
5. Prometheus → Status → Targets, страница Alerts; дашборд Grafana
   `Project / WordPress cluster`.
6. `./backup-pull.sh`; на db-slave `ls /var/backups/wp/db/*/` и `position.txt`;
   `cat /etc/cron.d/db-backup`.
7. Авария: откат всех ВМ на снимки `clean` (см. docs/DR-plan.md), сайт не открывается.
8. `./deploy.sh all --restore`, строка «ГОТОВО за …».
9. Сайт с той же записью и `./check.sh`.
