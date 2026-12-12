#!/usr/bin/env bash
set -euo pipefail
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
region=ap-northeast-2
stack=${WLP_STACK_NAME:-wlp-prd-ha}
prefix=${WLP_SECRET_PREFIX:-/wlp/prd-ha}
export AWS_PAGER= AWS_CLI_AUTO_PROMPT=off
export AWS_CLI_FILE_ENCODING=UTF-8 PYTHONUTF8=1
export MSYS2_ARG_CONV_EXCL="*"
[[ $stack =~ ^wlp-prd-ha(-[a-z0-9-]+)?$ ]] || { printf 'PRD stack 이름을 확인하세요.\n' >&2; exit 2; }
cli_path() { if command -v cygpath >/dev/null 2>&1; then cygpath -am "$1"; else printf '%s\n' "$1"; fi; }
aws_wlp() { aws --region "$region" "$@"; }
die() { printf '오류: %s\n' "$*" >&2; exit 1; }

prepare() (
    local account bucket name error
    : "${WLP_ARTIFACT_BUCKET:?Set WLP_ARTIFACT_BUCKET}"
    bucket=$WLP_ARTIFACT_BUCKET
    account=$(aws_wlp sts get-caller-identity --query Account --output text)
    # 기존 개인 버킷은 그대로 사용합니다. 다른 계정이나 접근 거부는 실패 처리합니다.
    if ! error=$(aws_wlp s3api head-bucket --bucket "$bucket" --expected-bucket-owner "$account" 2>&1); then
        [[ $error == *'(404)'* || $error == *'Not Found'* ]] || die '아티팩트 버킷 접근 실패'
        aws_wlp s3api create-bucket --bucket "$bucket" \
            --create-bucket-configuration "LocationConstraint=$region" >/dev/null
        aws_wlp s3api put-public-access-block --bucket "$bucket" --expected-bucket-owner "$account" \
            --public-access-block-configuration \
            'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true'
    fi
    [[ $(aws_wlp s3api get-bucket-location --bucket "$bucket" \
        --expected-bucket-owner "$account" --query LocationConstraint --output text) == "$region" ]] ||
        die '아티팩트 버킷은 ap-northeast-2에 있어야 합니다.'
    [[ $(aws_wlp s3api get-public-access-block --bucket "$bucket" --expected-bucket-owner "$account" \
        --query 'PublicAccessBlockConfiguration.[BlockPublicAcls,IgnorePublicAcls,BlockPublicPolicy,RestrictPublicBuckets]' \
        --output text) == $'True\tTrue\tTrue\tTrue' ]] || die '아티팩트 버킷의 공개 차단 설정을 확인하세요.'
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    for name in app replication jwt ha-monitor; do
        if error=$(aws_wlp ssm get-parameter --name "$prefix/$name" --query Parameter.Type --output text 2>&1); then
            [[ $error == SecureString ]] || die "SSM 파라미터가 SecureString이 아닙니다: $prefix/$name"
            continue
        fi
        [[ $error == *ParameterNotFound* ]] || die "SSM 파라미터 조회 실패: $prefix/$name"
        # 평문 비밀번호를 명령행 인자, 화면, Git에 기록하지 않습니다.
        python3 - "$prefix/$name" > "$work/parameter.json" <<'PY'
import json, secrets, sys
json.dump({"Name": sys.argv[1], "Type": "SecureString", "Value": secrets.token_hex(32)}, sys.stdout)
PY
        aws_wlp ssm put-parameter --cli-input-json "file://$(cli_path "$work/parameter.json")" >/dev/null
        rm -f -- "$work/parameter.json"
    done
)

registry() (
    set +x
    local username=${1:-} token work kind value existing
    [[ $username =~ ^[A-Za-z0-9_-]+$ ]] || die 'Docker Hub 사용자명을 확인하세요.'
    read -rs -p 'Docker Hub 읽기 전용 토큰: ' token
    printf '\n' >&2
    [[ -n $token ]] || die '빈 토큰입니다.'
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    for kind in user token; do
        if existing=$(aws_wlp ssm get-parameter --name "$prefix/registry-$kind" --query Parameter.Type --output text 2>&1); then
            [[ $existing == SecureString ]] || die "파라미터 형식을 확인하세요: registry-$kind"
            continue
        fi
        [[ $existing == *ParameterNotFound* ]] || die "파라미터를 조회할 수 없습니다: registry-$kind"
        if [[ $kind == user ]]; then value=$username; else value=$token; fi
        printf '%s' "$value" | python3 -c 'import json,sys; print(json.dumps(dict(Name=sys.argv[1],Type="SecureString",Value=sys.stdin.read())))'             "$prefix/registry-$kind" > "$work/parameter.json"
        aws_wlp ssm put-parameter --cli-input-json "file://$(cli_path "$work/parameter.json")" >/dev/null
    done
)

validate_endpoint() {
    local domain=$1 arn=$2 zone=$3 certificate
    [[ -z $domain || $domain =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]+[a-zA-Z0-9]$ ]] ||
        die 'WLP_DOMAIN에 스킴·포트 없는 도메인 이름을 지정하세요.'
    [[ -n $domain || ( -z $arn && -z $zone ) ]] ||
        die '인증서나 Hosted Zone을 지정할 때는 WLP_DOMAIN이 필요합니다.'
    if [[ -n $arn ]]; then
        [[ $arn =~ ^arn:[^:]+:acm:ap-northeast-2:[0-9]{12}:certificate/[A-Za-z0-9-]+$ ]] ||
            die '서울 리전 ACM 인증서 ARN이 필요합니다.'
        certificate=$(aws_wlp acm describe-certificate --certificate-arn "$arn" \
            --query 'Certificate.{Status:Status,Names:SubjectAlternativeNames}' --output json)
        if ! python3 -c '
import json, sys
cert = json.load(sys.stdin)
domain = sys.argv[1].lower().rstrip(".")
names = {name.lower() for name in cert.get("Names") or []}
wildcard = "*." + domain.split(".", 1)[1] if "." in domain else ""
sys.exit(not (cert["Status"] == "ISSUED" and (domain in names or wildcard in names)))
' "$domain" <<< "$certificate"; then
            die '서울 리전에 발급됐고 도메인과 일치하는 ACM 인증서가 필요합니다.'
        fi
    fi
    if [[ -n $zone ]]; then
        [[ $(aws_wlp route53 get-hosted-zone --id "$zone" \
            --query HostedZone.Config.PrivateZone --output text) == False ]] ||
            die '공개 도메인에는 공개 Hosted Zone을 지정하세요.'
    fi
}

deploy() (
    local hash key current current_status current_hash deployed_ai deployed_model
    local ai_provider=${AI_CHAT_PROVIDER:-none} ai_model=${OPENAI_MODEL:-gpt-5-mini}
    [[ $ai_provider == none || $ai_provider == openai ]] || die 'AI_CHAT_PROVIDER는 none 또는 openai여야 합니다.'
    [[ $ai_model =~ ^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}$ ]] || die 'OPENAI_MODEL 형식을 확인하세요.'
    : "${WLP_ARTIFACT_BUCKET:?Set WLP_ARTIFACT_BUCKET}"
    [[ -z ${WLP_PRIMARY_SNAPSHOT_ID:-} && -z ${WLP_REPLICA_SNAPSHOT_ID:-} ]] || die 'HA 신규 배포에는 기존 DB 볼륨 스냅샷을 붙이지 않습니다.'
    validate_endpoint "${WLP_DOMAIN:-}" "${WLP_CERTIFICATE_ARN:-}" "${WLP_HOSTED_ZONE_ID:-}"
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    install -d "$work/stage/prd/ha"
    cp "$root"/prd/{node.sh,pg-backup.sh,replace-app.sh,stub-web.conf,stub-was.conf} "$work/stage/prd/"
    cp "$root"/prd/ha/{Dockerfile,keeper.sh} "$work/stage/prd/ha/"
    bash "$root/prd/ha/packages.sh" "$work/stage/prd/ha/packages"
    tar -C "$work/stage" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - prd | gzip -n > "$work/bundle.tgz"
    hash=$(sha256sum "$work/bundle.tgz" | cut -d' ' -f1)
    key="wlp-prd/$hash.tgz"
    if current=$(aws_wlp cloudformation describe-stacks --stack-name "$stack" \
        --query "Stacks[0].[StackStatus,(Parameters[?ParameterKey=='ArtifactSha256'].ParameterValue|[0]),(Parameters[?ParameterKey=='AiChatProvider'].ParameterValue|[0]),(Parameters[?ParameterKey=='OpenAiModel'].ParameterValue|[0])]" \
        --output text 2>&1); then
        IFS=$'\t' read -r current_status current_hash deployed_ai deployed_model <<< "$current"
        [[ $current_status == REVIEW_IN_PROGRESS || $current_hash == "$hash" ]] ||
            die '기존 스택의 User Data 변경은 노드별 적용 및 재검증이 필요합니다.'
        [[ $current_status == REVIEW_IN_PROGRESS || ( $deployed_ai == "$ai_provider" && $deployed_model == "$ai_model" ) ]] ||
            die '기존 WAS의 AI 설정 변경은 실행 가이드의 노드별 적용 절차를 사용하세요.'
    else
        [[ $current == *'does not exist'* ]] || die 'CloudFormation 스택 조회 실패'
    fi
    local artifact_path
    artifact_path=$(cli_path "$work/bundle.tgz") || die 'S3 업로드용 로컬 경로 변환 실패'
    aws_wlp s3 cp "$artifact_path" "s3://$WLP_ARTIFACT_BUCKET/$key" --only-show-errors
    args=()
    [[ ${1:-} != plan ]] || args+=(--no-execute-changeset)
    aws_wlp cloudformation deploy --template-file "$(cli_path "$root/prd/stack.yml")" --stack-name "$stack" \
        --capabilities CAPABILITY_IAM --no-fail-on-empty-changeset "${args[@]}" \
        --parameter-overrides "ArtifactBucket=$WLP_ARTIFACT_BUCKET" "ArtifactKey=$key" "ArtifactSha256=$hash" \
        "CertificateArn=${WLP_CERTIFICATE_ARN:-}" "DomainName=${WLP_DOMAIN:-}" "HostedZoneId=${WLP_HOSTED_ZONE_ID:-}" \
        "SecretPrefix=$prefix" "VpcPrefix=${WLP_VPC_PREFIX:-10.43}" \
        "AiChatProvider=$ai_provider" "OpenAiModel=$ai_model" \
        "PrimarySnapshotId=${WLP_PRIMARY_SNAPSHOT_ID:-}" "ReplicaSnapshotId=${WLP_REPLICA_SNAPSHOT_ID:-}" \
        "DbVolumeGiB=${WLP_DB_VOLUME_GIB:-20}" "AlarmTopicArn=${WLP_ALARM_TOPIC_ARN:-}"
)

https_plan() {
    local url parameters change
    local domain=${WLP_DOMAIN:?Set WLP_DOMAIN} arn=${WLP_CERTIFICATE_ARN:?Set WLP_CERTIFICATE_ARN}
    local zone=${WLP_HOSTED_ZONE_ID:-}
    validate_endpoint "$domain" "$arn" "$zone"
    url=$(aws_wlp cloudformation describe-stacks --stack-name "$stack" \
        --query "Stacks[0].Outputs[?OutputKey=='ServiceUrl'].OutputValue|[0]" --output text)
    [[ $url == http://* ]] || die '이 번들로 구축한 HTTP 스택이 필요합니다.'
    parameters=$(aws_wlp cloudformation describe-stacks --stack-name "$stack" \
        --query 'Stacks[0].Parameters[].ParameterKey' --output json |
        python3 -c '
import json, sys
updates = dict(zip(("DomainName", "CertificateArn", "HostedZoneId"), sys.argv[1:]))
keys = json.load(sys.stdin)
if not updates.keys() <= set(keys):
    sys.exit("Stack does not have the expected endpoint parameters")
print(json.dumps([dict(ParameterKey=k, ParameterValue=updates[k]) if k in updates
                  else dict(ParameterKey=k, UsePreviousValue=True) for k in keys]))
' "$domain" "$arn" "$zone")
    # 런타임 아티팩트와 템플릿을 재업로드하지 않고 동일 스택의 기존 설정을 사용합니다.
    change=$(aws_wlp cloudformation create-change-set --stack-name "$stack" \
        --change-set-name "enable-https-$(date -u +%Y%m%d%H%M%S)-$RANDOM" --change-set-type UPDATE \
        --use-previous-template --capabilities CAPABILITY_IAM --parameters "$parameters" \
        --query Id --output text)
    printf 'HTTPS Change Set: %s\n' "$change" >&2
    aws_wlp cloudformation wait change-set-create-complete --change-set-name "$change"
    printf '%s\n' "$change"
}

https_apply() {
    local change=${1:-} reviewed
    [[ $change =~ ^arn:[^:]+:cloudformation:ap-northeast-2:[0-9]{12}:changeSet/enable-https-[0-9]{14}-[0-9]+/[a-zA-Z0-9-]+$ ]] ||
        die 'https-plan에서 반환한 Change Set ARN을 지정하세요.'
    reviewed=$(aws_wlp cloudformation describe-change-set --change-set-name "$change" --output json)
    python3 -c '
import json, sys
plan = json.load(sys.stdin)
stack, change = sys.argv[1:]
if (plan.get("StackName"), plan.get("ChangeSetId"), plan.get("Status"), plan.get("ExecutionStatus")) != (stack, change, "CREATE_COMPLETE", "AVAILABLE") or plan.get("NextToken"):
    sys.exit("Change Set identity or status check failed")
allowed = {"Http": "Modify", "Https": "Add", "AlbHttps": "Add", "Dns": "Add"}
required = {"Http", "Https", "AlbHttps"}
seen = set()
for item in plan.get("Changes", []):
    resource = item.get("ResourceChange", {})
    logical_id, action = resource.get("LogicalResourceId"), resource.get("Action")
    replacement = resource.get("Replacement")
    if (item.get("Type") != "Resource" or logical_id not in allowed or action != allowed[logical_id]
            or logical_id in seen or replacement not in (None, "False")
            or (action == "Modify" and replacement != "False")):
        sys.exit(f"Unexpected change: {logical_id} {action} {replacement}; stack update blocked")
    seen.add(logical_id)
if not required <= seen:
    sys.exit("HTTPS listener / ingress / HTTP redirect changes are incomplete")
' "$stack" "$change" <<< "$reviewed" || return 1
    aws_wlp cloudformation execute-change-set --change-set-name "$change"
    aws_wlp cloudformation wait stack-update-complete --stack-name "$stack"
}

case "${1:-}" in
    prepare) prepare ;;
    registry) registry "${2:-}" ;;
    plan|deploy) deploy "$1" ;;
    https-plan) https_plan ;;
    https-apply) https_apply "${2:-}" ;;
    status)
        aws_wlp cloudformation describe-stacks --stack-name "$stack" \
            --query 'Stacks[0].{Status:StackStatus,Outputs:Outputs}' --output table ;;
    delete)
        [[ ${2:-} == "$stack" ]] || die "삭제 대상 스택 이름을 명시하세요: $stack"
        aws_wlp cloudformation delete-stack --stack-name "$stack"
        aws_wlp cloudformation wait stack-delete-complete --stack-name "$stack"
        ;;
    *) die '사용법: prd/deploy.sh {prepare|registry USER|plan|deploy|https-plan|https-apply ARN|status|delete <스택명>}' ;;
esac
