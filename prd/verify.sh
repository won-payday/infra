#!/usr/bin/env bash
set -euo pipefail

CURL_NULL=/dev/null
if command -v cygpath >/dev/null 2>&1; then
    CURL_NULL=NUL
fi
source "$(dirname -- "${BASH_SOURCE[0]}")/aws-common.sh"
failures=0
check() { if ! "$@"; then printf '검증 실패: %s\n' "$1" >&2; failures=$((failures+1)); fi; }
probe_node() {
    local code='set -eu; bash /opt/wlp/prd/replace-app.sh probe; bash /opt/wlp/prd/replace-app.sh status'
    if [[ $mode == live || $mode == ready ]]; then
        code+=' | grep -E "current=quipu1/won-payday@sha256:[a-f0-9]{64} .*pending=$"'
    fi
    shell_on "$1" "$code"
}
alb_check() {
    local group a b
    group=$(output WebTargetGroup) && a=$(output WebA) && b=$(output WebB) || return
    aws_wlp elbv2 describe-target-health --target-group-arn "$group" --targets "Id=$a" "Id=$b" --output json |
        python3 -c 'import json,sys; rows=json.load(sys.stdin)["TargetHealthDescriptions"]; sys.exit(len(rows)!=2 or any(r["TargetHealth"]["State"]!="healthy" for r in rows))'
}
public_ok() {
    local status
    status=$(curl -fsS --max-time 15 -o "$CURL_NULL" -w '%{http_code}' "$1") &&
        [[ $status == 2[0-9][0-9] ]]
}
public_check() {
    local url dns redirect
    url=$(output ServiceUrl) || return
    case "$url" in
        http://*) ;;
        https://*)
            dns=$(output LoadBalancerDns) || return
            redirect=$(curl -fsS --max-time 15 -o "$CURL_NULL" -w '%{http_code} %{redirect_url}' "http://$dns/healthz") || return
            [[ $redirect == "301 $url/healthz" || $redirect == "301 $url:443/healthz" ]] || return 1 ;;
        *) return 1 ;;
    esac
    public_ok "$url/healthz" && public_ok "$url/" || return
    if [[ $mode == bootstrap ]]; then
        curl -fsS --max-time 15 "$url/api/health" | grep -F wlp-was-placeholder >/dev/null
    elif [[ -n ${WLP_PRD_API_PROBE_PATH:-} ]]; then
        [[ $WLP_PRD_API_PROBE_PATH == /api/* ]] &&
            public_ok "$url$WLP_PRD_API_PROBE_PATH"
    elif [[ $mode == live ]]; then
        echo 'WLP_PRD_API_PROBE_PATH에 승인된 API 검증 경로를 지정하세요.' >&2
        return 1
    fi
}
active_nodes() {
    local ip primary_ip replica_ip
    ip=$(shell_on WebB "$(cat <<'REMOTE'
docker exec -i -u postgres wlp-db-monitor psql -AtX -v ON_ERROR_STOP=1 -p 5500 -d pg_auto_failover <<'SQL'
SELECT nodehost FROM pgautofailover.current_state('default',0)
WHERE health=1 AND current_group_state=assigned_group_state
  AND current_group_state IN ('single','primary','wait_primary');
SQL
REMOTE
)") || return 1
    primary_ip=$(output PrimaryPrivateIp) && replica_ip=$(output ReplicaPrivateIp) || return 1
    case "$ip" in
        "$primary_ip") primary_node=Primary; replica_node=Replica ;;
        "$replica_ip") primary_node=Replica; replica_node=Primary ;;
        *) echo 'Monitor에서 단일 Primary를 확인하지 못했습니다.' >&2; return 1 ;;
    esac
}
mode=${1:-bootstrap}
case "$mode" in
    bootstrap|check|ready|live)
        [[ $mode != check ]] || mode=bootstrap
        check alb_check
        check public_check
        for node in WebA WebB WasA WasB; do check probe_node "$node"; done
        for node in WasA WasB; do
            check shell_on "$node" 'set -eu; curl -fsS --max-time 10 https://aws.amazon.com/ >/dev/null'
        done
        active_nodes || exit 1
        check shell_on "$primary_node" 'set -eu
test "$(docker exec -u postgres wlp-postgres psql -U postgres -d wlp -AtXc "select pg_is_in_recovery()")" = f
docker exec -u postgres wlp-postgres psql -v ON_ERROR_STOP=1 -U postgres -d wlp -AtXc "select '\''[1,2,3]'\''::vector; select state,replay_lsn from pg_stat_replication;"
test "$(docker exec -u postgres wlp-postgres psql -U postgres -d wlp -AtXc "select count(*) from pg_stat_replication where state = '\''streaming'\''")" -ge 1'
        check shell_on "$replica_node" 'set -eu
test "$(docker exec -u postgres wlp-postgres psql -U postgres -AtXc "select pg_is_in_recovery()")" = t
docker exec -u postgres wlp-postgres psql -v ON_ERROR_STOP=1 -U postgres -AtXc "select status,latest_end_lsn from pg_stat_wal_receiver"
test "$(docker exec -u postgres wlp-postgres psql -U postgres -AtXc "select status from pg_stat_wal_receiver")" = streaming'
        (( failures == 0 )) ;;
    writer) active_nodes; printf '%s\n' "$primary_node" ;;
    backup) active_nodes; shell_on "$primary_node" 'bash /opt/wlp/prd/pg-backup.sh backup' ;;
    restore)
        [[ ${2:-} =~ ^postgres/wlp-[a-zA-Z0-9-]+\.dump$ && ${3:-} =~ ^wlp_restore_[a-z0-9_]{1,40}$ ]] || exit 2
        active_nodes
        shell_on "$primary_node" "bash /opt/wlp/prd/pg-backup.sh restore '$2' '$3'" ;;
    *) printf '사용법: prd/verify.sh {bootstrap|ready|live|writer|backup|restore KEY DB}\n' >&2; exit 2 ;;
esac
