#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/aws-common.sh"
role=${1:-} target=${2:-}
case "$role" in
    web) keys=(WebA WebB) ;;
    was) keys=(WasA WasB) ;;
    *) exit 2 ;;
esac
[[ $target =~ ^quipu1/won-payday@sha256:[0-9a-f]{64}$ ]] || exit 2
doc=$(output AppDeployDocument)
group=$(output WebTargetGroup)
a=$(output "${keys[0]}"); b=$(output "${keys[1]}")
[[ $a =~ ^i-[0-9a-f]+$ && $b =~ ^i-[0-9a-f]+$ && $a != "$b" ]]
lock="/$stack/app-rollout"
app() {
    local params
    params=$(python3 -c 'import json,sys;print(json.dumps(dict(Operation=[sys.argv[1]],Digest=[sys.argv[2]])))' "$2" "${3:-}") || return 1
    remote "$doc" "$1" "$params"
}
healthy_web() {
    [[ $(aws_wlp elbv2 describe-target-health --target-group-arn "$group" --targets "Id=$1" \
        --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text) == healthy ]]
}
drain() {
    [[ $role == web ]] || return 0
    healthy_web "$2" &&
        aws_wlp elbv2 deregister-targets --target-group-arn "$group" --targets "Id=$1" &&
        aws_wlp elbv2 wait target-deregistered --target-group-arn "$group" --targets "Id=$1"
}
register() {
    [[ $role == web ]] || return 0
    aws_wlp elbv2 register-targets --target-group-arn "$group" --targets "Id=$1" &&
        aws_wlp elbv2 wait target-in-service --target-group-arn "$group" --targets "Id=$1"
}
read_node() {
    local row
    row=$(app "$1" status) || return 1
    [[ $row == "$role current="*' pending=' ]] || return 1
    node_image=${row#*current=}; node_image=${node_image%% *}
    [[ -n $node_image ]]
}
undo() {
    local node=$1 peer=$2 old=$3
    app "$node" recover && read_node "$node" || return 1
    if [[ $node_image == "$target" && $node_image != "$old" ]]; then
        app "$peer" probe && drain "$node" "$peer" && app "$node" rollback "$target" &&
            read_node "$node" || return 1
    fi
    [[ $node_image == "$old" ]] && app "$node" probe && register "$node"
}

# 동일 스택의 WEB·WAS 배포를 직렬화합니다. 결과가 불명확하면 락을 남깁니다.
aws_wlp ssm put-parameter --name "$lock" --type String --value "$role $target" --no-overwrite >/dev/null
printf '획득한 배포 락: %s\n' "$lock" >&2
if ! read_node "$a"; then exit 1; fi
old_a=$node_image
if ! read_node "$b"; then exit 1; fi
old_b=$node_image
step() {
    local node=$1 peer=$2 old=$3
    if [[ $old == "$target" ]]; then app "$node" probe && register "$node"; return; fi
    app "$peer" probe && drain "$node" "$peer" &&
        app "$node" deploy "$target" && app "$node" probe && register "$node"
}
unlock() { aws_wlp ssm delete-parameter --name "$lock" >/dev/null; }
if ! step "$a" "$b" "$old_a"; then
    if undo "$a" "$b" "$old_a"; then unlock; fi
    exit 1
fi
if ! step "$b" "$a" "$old_b"; then
    if undo "$b" "$a" "$old_b" && undo "$a" "$b" "$old_a"; then unlock; fi
    exit 1
fi
unlock
printf '%s 두 노드 배포 확인: %s\n' "$role" "$target"
