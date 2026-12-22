# подключается через source из db-master.sh / db-slave.sh
setup_mysql_exporter() {
  apt_install prometheus-node-exporter prometheus-mysqld-exporter
  sql "SET sql_log_bin=0;
       CREATE USER IF NOT EXISTS 'exporter'@'localhost' IDENTIFIED BY '$EXPORTER_PASS';
       ALTER USER 'exporter'@'localhost' IDENTIFIED BY '$EXPORTER_PASS';
       GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'localhost';"
  # вариант с my.cnf работает и на Ubuntu 22.04, и на 24.04
  cat > /etc/mysql/exporter.cnf <<CNF
[client]
user=exporter
password=$EXPORTER_PASS
socket=/var/run/mysqld/mysqld.sock
CNF
  chown root:prometheus /etc/mysql/exporter.cnf
  chmod 640 /etc/mysql/exporter.cnf
  echo 'ARGS="--config.my-cnf=/etc/mysql/exporter.cnf"' > /etc/default/prometheus-mysqld-exporter
  enable_restart prometheus-node-exporter prometheus-mysqld-exporter
}
