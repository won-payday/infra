#!/usr/bin/env bash
set +x
set -euo pipefail

# Accept only a standard Slack incoming webhook and keep it out of argv and logs.
webhook=${WLP_SLACK_WEBHOOK:-}
[[ $webhook =~ ^https://hooks\.slack\.com/services/[A-Za-z0-9_-]+/[A-Za-z0-9_-]+/[A-Za-z0-9_-]+$ ]] || exit 2
status=${1:-UNKNOWN}
phase=${WLP_NOTIFY_PHASE:-checkout}
job=${JOB_NAME:-jenkins}
number=${BUILD_NUMBER:-0}
sha=${WLP_RELEASE_SHA:-${GIT_SHA:-unknown}}

clean() { printf '%s' "${1//[^A-Za-z0-9_.\/-]/_}"; }
printf -v payload '{"text":"%s #%s | %s | %s | %s"}' \
    "$(clean "$job")" "$(clean "$number")" "$(clean "$status")" "$(clean "$phase")" "$(clean "${sha:0:12}")"
printf 'url = "%s"\n' "$webhook" |
    curl --silent --fail --connect-timeout 5 --max-time 10 --config - \
        --header 'Content-Type: application/json' --data-binary "$payload" --output /dev/null
