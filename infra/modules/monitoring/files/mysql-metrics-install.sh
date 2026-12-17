#!/bin/bash
# Installs a 1-minute timer on the MySQL servers that sends to CloudWatch
# (namespace Platform/MySQL, dimension Role): Connections and, on the
# replica, ReplicaLagSeconds (999999 when replication is broken).
set -euo pipefail

cat > /usr/local/bin/mysql-metrics.sh <<'SH'
#!/bin/bash
set -euo pipefail
. /etc/default/platform
CONN=$(mysql -N -e "SHOW GLOBAL STATUS LIKE 'Threads_connected'" | awk '{print $2}')
DATA=("MetricName=Connections,Value=$CONN,Unit=Count,Dimensions=[{Name=Role,Value=$ROLE}]")
if [ "$(mysql -N -e 'SELECT @@super_read_only')" = "1" ]; then
  LAG=$(mysql -e 'SHOW REPLICA STATUS\G' | awk '/Seconds_Behind_Source:/ {print $2}')
  if [ -z "$LAG" ] || [ "$LAG" = "NULL" ]; then LAG=999999; fi
  DATA+=("MetricName=ReplicaLagSeconds,Value=$LAG,Unit=Seconds,Dimensions=[{Name=Role,Value=$ROLE}]")
fi
/snap/bin/aws --region "$REGION" cloudwatch put-metric-data --namespace Platform/MySQL --metric-data "${DATA[@]}"
SH
chmod 755 /usr/local/bin/mysql-metrics.sh

# dbbackup (auth_socket, no password) may read replication status.
# Granted on the primary only; the grant replicates to the replica.
if [ "$(mysql -N -e 'SELECT @@super_read_only')" = "0" ]; then
  mysql -e "GRANT REPLICATION CLIENT ON *.* TO 'dbbackup'@'localhost'"
fi

cat > /etc/systemd/system/mysql-metrics.service <<'UNIT'
[Unit]
Description=Send MySQL metrics to CloudWatch
After=mysql.service

[Service]
Type=oneshot
User=dbbackup
ExecStart=/usr/local/bin/mysql-metrics.sh
UNIT

cat > /etc/systemd/system/mysql-metrics.timer <<'UNIT'
[Unit]
Description=MySQL metrics every minute

[Timer]
OnBootSec=1min
OnUnitActiveSec=1min

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable --now mysql-metrics.timer
systemctl start mysql-metrics.service || true
echo "mysql-metrics installed"
