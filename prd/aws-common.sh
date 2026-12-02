#!/usr/bin/env bash
export AWS_PAGER= AWS_CLI_AUTO_PROMPT=off
export MSYS2_ARG_CONV_EXCL='*'
export PYTHONUTF8=1
stack=${WLP_STACK_NAME:-wlp-prd-ha}
[[ $stack =~ ^wlp-prd-ha(-[a-z0-9-]+)?$ ]] || { echo 'PRD stack 이름을 확인하세요.' >&2; exit 2; }
aws_wlp() { aws --region ap-northeast-2 "$@"; }
output() {
    local value
    value=$(aws_wlp cloudformation describe-stacks --stack-name "$stack" \
        --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue|[0]" --output text) || return 1
    [[ -n $value && $value != None ]] || return 1
    printf '%s\n' "$value"
}
remote() {
    local doc=$1 instance=$2 params=$3 id result status attempt
    [[ $instance =~ ^i-[a-f0-9]+$ ]] || return 1
    id=$(aws_wlp ssm send-command --document-name "$doc" --instance-ids "$instance" \
        --parameters "$params" --timeout-seconds 600 --query Command.CommandId --output text) || return 1
    printf 'SSM %s %s\n' "$instance" "$id" >&2
    for ((attempt=1; attempt<=130; attempt++)); do
        if result=$(aws_wlp ssm get-command-invocation --command-id "$id" --instance-id "$instance" --output json 2>/dev/null); then
            status=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["Status"])' <<< "$result") || return 1
            case "$status" in
                Success) python3 -c 'import json,sys; print(json.load(sys.stdin)["StandardOutputContent"],end="")' <<< "$result"; return ;;
                Failed|Cancelled|TimedOut)
                    python3 -c 'import json,sys; x=json.load(sys.stdin); print(x.get("StatusDetails",""),x.get("StandardErrorContent",""),file=sys.stderr)' <<< "$result"
                    return 1 ;;
            esac
        fi
        sleep 5
    done
    printf 'SSM 결과 미확인: %s\n' "$id" >&2
    return 1
}
shell_on() {
    local instance params
    instance=$(output "$1") || return 1
    params=$(python3 -c 'import sys,json; print(json.dumps({"commands":[sys.argv[1]]}))' "$2") || return 1
    remote AWS-RunShellScript "$instance" "$params"
}
