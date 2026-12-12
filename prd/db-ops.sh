#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/aws-common.sh"
lock="/$stack/app-rollout"
message=db-ha-switchover
case "${1:-}" in
    status)
        shell_on WebB 'docker exec -u postgres wlp-db-monitor pg_autoctl show state --pgdata /state/pgdata' ;;
    switchover)
        [[ ${2:-} == CONFIRM-DB-SWITCH ]] || exit 2
        aws_wlp ssm put-parameter --name "$lock" --type String --value "$message" --no-overwrite >/dev/null
        shell_on WebB 'docker exec -u postgres wlp-db-monitor pg_autoctl perform switchover --pgdata /state/pgdata'
        bash "$(dirname -- "${BASH_SOURCE[0]}")/db-ops.sh" status
        aws_wlp ssm delete-parameter --name "$lock" >/dev/null ;;
    *) echo '사용법: db-ops.sh {status|switchover CONFIRM-DB-SWITCH}' >&2; exit 2 ;;
esac
