#!/usr/bin/env bash
set -euo pipefail
umask 077
export PGDATA=/state/pgdata XDG_CONFIG_HOME=/state/keeper-config XDG_DATA_HOME=/state/keeper-data
export PGPASSFILE=/state/ha.pgpass PGCONNECT_TIMEOUT=5
port=5500
mode=${1:?monitor, db-a, db-b or backup-writer}
monitor_ip=${WLP_HA_MONITOR:?}
db_a=${WLP_HA_DB_A:?}
db_b=${WLP_HA_DB_B:?}
monitor_uri="postgresql://autoctl_node@$monitor_ip:$port/pg_auto_failover?sslmode=require"
for addr in "$monitor_ip" "$db_a" "$db_b"; do [[ $addr =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; done
[[ $monitor_ip != "$db_a" && $monitor_ip != "$db_b" && $db_a != "$db_b" ]]

if [[ $mode == backup-writer ]]; then
    writer=$(psql "$monitor_uri" -AtX -v ON_ERROR_STOP=1 -c "
      SELECT nodehost FROM pgautofailover.current_state('default',0)
      WHERE health=1 AND current_group_state=assigned_group_state
        AND current_group_state IN ('primary','single','wait_primary')") || exit 2
    [[ -s /state/node-address && $writer == "$(< /state/node-address)" ]] || exit 3
    exit 0
fi

case "$mode" in monitor) self=$monitor_ip ;; db-a) self=$db_a ;; db-b) self=$db_b ;; *) exit 2 ;; esac
if (( EUID == 0 )); then
    install -d -o postgres -g postgres -m 0700 /state
    exec gosu postgres "$0" "$@"
fi

read_secret() {
    local value
    value=$(<"/run/wlp-ha/$1")
    [[ $value =~ ^[a-f0-9]{64}$ ]] || return 1
    printf '%s' "$value"
}
local_psql() { psql -X -v ON_ERROR_STOP=1 -h /var/run/postgresql -p "$1" "${@:2}"; }
wait_for() {
    local t
    for ((t=0;t<90;t++)); do
        "$@" && return 0
        sleep 3
    done
    return 1
}

if [[ -f /state/ready ]]; then
    [[ $(< /state/node-address) == "$self" ]] || exit 2
    exec pg_autoctl run --pgdata "$PGDATA"
fi
# 기존 수동 DB 데이터와 불완전하게 생성된 클러스터를 자동 편입하지 않습니다.
[[ ! -e $PGDATA/PG_VERSION ]] || { echo 'Uninitialized keeper with existing database; operator recovery required.' >&2; exit 1; }
printf '%s\n' "$self" > /state/node-address

if [[ $mode == monitor ]]; then
    WLP_MONITOR_PASSWORD=$(read_secret ha-monitor)
    export WLP_MONITOR_PASSWORD
    pg_autoctl create monitor --pgdata "$PGDATA" --hostname "$self" --pgport "$port" \
        --skip-pg-hba --ssl-self-signed --ssl-mode require
    if ! pg_ctl -D "$PGDATA" status >/dev/null; then pg_ctl -D "$PGDATA" -w start; fi
    local_psql "$port" -d pg_auto_failover <<'SQL'
\getenv password WLP_MONITOR_PASSWORD
ALTER ROLE autoctl_node PASSWORD :'password';
SQL
    unset WLP_MONITOR_PASSWORD
    for address in "$db_a" "$db_b"; do
        printf 'hostssl pg_auto_failover autoctl_node %s/32 scram-sha-256\n' "$address" >> "$PGDATA/pg_hba.conf"
    done
    pg_ctl -D "$PGDATA" reload
else
    monitor_password=$(read_secret ha-monitor)
    replication_password=$(read_secret replication)
    {
        printf '%s:%s:pg_auto_failover:autoctl_node:%s\n' "$monitor_ip" "$port" "$monitor_password"
        for address in "$db_a" "$db_b"; do
            printf '%s:5432:*:pgautofailover_replicator:%s\n' "$address" "$replication_password"
        done
    } > "$PGPASSFILE"
    chmod 0600 "$PGPASSFILE"
    wait_for psql "$monitor_uri" -AtXqc 'select 1' >/dev/null
    if [[ $mode == db-b ]]; then
        primary_registered() {
            local state
            state=$(psql "$monitor_uri" -AtXqc "
              SELECT current_group_state FROM pgautofailover.current_state('default',0)
              WHERE nodename='db-a' AND health=1 AND current_group_state='single'") || return 1
            [[ $state == single ]]
        }
        wait_for primary_registered
    fi
    pg_autoctl create postgres --pgdata "$PGDATA" --hostname "$self" --name "$mode" \
        --listen '*' --pgport 5432 --monitor "$monitor_uri" --auth scram-sha-256 \
        --ssl-self-signed --ssl-mode require
    if ! pg_ctl -D "$PGDATA" status >/dev/null; then pg_ctl -D "$PGDATA" -w start; fi
    if [[ $mode == db-a ]]; then
        WLP_APP_PASSWORD=$(read_secret app)
        export WLP_REPLICATION_PASSWORD="$replication_password" WLP_APP_PASSWORD
        local_psql 5432 -d postgres <<'SQL'
\getenv rep WLP_REPLICATION_PASSWORD
\getenv app WLP_APP_PASSWORD
ALTER ROLE pgautofailover_replicator PASSWORD :'rep';
CREATE ROLE wlp_app LOGIN PASSWORD :'app';
CREATE DATABASE wlp;
\connect wlp
CREATE EXTENSION vector;
GRANT CONNECT ON DATABASE wlp TO wlp_app;
GRANT USAGE, CREATE ON SCHEMA public TO wlp_app;
SQL
        unset WLP_REPLICATION_PASSWORD WLP_APP_PASSWORD
    fi
    # Fresh bootstrap only, alongside upstream-managed monitor/replication rules.
    for address in ${WLP_HA_APP_IPS:?}; do
        [[ $address =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
        printf 'hostssl wlp wlp_app %s/32 scram-sha-256\n' "$address" >> "$PGDATA/pg_hba.conf"
    done
    pg_ctl -D "$PGDATA" reload
fi
touch /state/ready
exec pg_autoctl run --pgdata "$PGDATA"
