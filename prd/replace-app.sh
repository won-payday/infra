#!/usr/bin/env bash
set -euo pipefail
umask 077
cfg=/var/lib/wlp
read -r role < "$cfg/role"
[[ $role == web || $role == was ]]
name="wlp-$role"
previous="$name-previous"
pending="$cfg/app.pending"
exec 9>"$cfg/app.lock"
flock -x 9

die() { printf '%s\n' "$*" >&2; exit 1; }
exists() { docker container inspect "$1" >/dev/null 2>&1; }
ref() { docker container inspect --format '{{.Config.Image}}' "$1"; }
digest() { [[ $1 =~ ^quipu1/won-payday@sha256:[a-f0-9]{64}$ ]]; }

probe() {
    local image body
    image=$(ref "$name") || return 1
    if [[ $role == web ]]; then
        curl -fsS --max-time 5 http://127.0.0.1/healthz >/dev/null
    elif digest "$image"; then
        body=$(curl -fsS --max-time 5 http://127.0.0.1:8080/actuator/health) || return 1
        grep -Eq '"db"[[:space:]]*:[[:space:]]*\{[[:space:]]*"status"[[:space:]]*:[[:space:]]*"UP"' <<< "$body"
    else
        curl -fsS --max-time 5 http://127.0.0.1:8080/api/health |
            grep -q 'wlp-was-placeholder'
    fi
}

wait_ready() {
    local attempt
    for ((attempt=1; attempt<=30; attempt++)); do
        probe && return 0
        sleep 3
    done
    return 1
}

pull() (
    set +x
    local region prefix username config value
    mapfile -t node < "$cfg/node"
    region=${node[1]} prefix=${node[2]}
    config=$(mktemp -d)
    trap 'rm -rf -- "$config"' EXIT
    export DOCKER_CONFIG="$config"
    username=$(aws ssm get-parameter --region "$region" --with-decryption --name "$prefix/registry-user" --query Parameter.Value --output text) || return 1
    [[ $username =~ ^[a-zA-Z0-9_-]+$ ]] || return 1
    value=$(aws ssm get-parameter --region "$region" --with-decryption --name "$prefix/registry-token" --query Parameter.Value --output text) || return 1
    [[ -n $value ]] || return 1
    printf '%s' "$value" | docker login docker.io --username "$username" --password-stdin >/dev/null || return 1
    docker pull --platform linux/amd64 "$1"
)

db_url() {
    local first=$1 prefix other
    [[ $first =~ ^(10\.[0-9]{1,3})\.(31|32)\.10$ ]] || return 1
    prefix=${BASH_REMATCH[1]}
    if [[ ${BASH_REMATCH[2]} == 31 ]]; then other=32; else other=31; fi
    printf 'jdbc:postgresql://%s:5432,%s.%s.10:5432/wlp?sslmode=require&targetServerType=primary&hostRecheckSeconds=2&connectTimeout=5&tcpKeepAlive=true\n' "$first" "$prefix" "$other"
}

record_primary() {
    local tmp
    tmp=$(mktemp "$cfg/.primary.XXXXXX") || return 1
    if ! printf '%s\n' "$1" > "$tmp" || ! mv -fT -- "$tmp" "$cfg/primary"; then
        rm -f -- "$tmp"
        return 1
    fi
}

read_ai_settings() {
    ai_provider=none ai_model=gpt-5-mini
    if [[ -e $cfg/ai-runtime ]]; then
        local -a settings
        mapfile -t settings < "$cfg/ai-runtime" || return 1
        [[ ${#settings[@]} == 2 ]] || return 1
        ai_provider=${settings[0]} ai_model=${settings[1]}
    fi
    [[ $ai_provider == none || $ai_provider == openai ]] &&
        [[ $ai_model =~ ^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}$ ]]
}

fetch_openai_key() (
    set +x
    local region prefix result kind key
    local -a node
    mapfile -t node < "$cfg/node" || return 1
    region=${node[1]} prefix=${node[2]}
    result=$(aws ssm get-parameter --region "$region" --with-decryption \
        --name "$prefix/openai-api-key" --query 'Parameter.[Type,Value]' --output text 2>/dev/null) || return 1
    [[ $result != *$'\n'* ]] || return 1
    IFS=$'\t' read -r kind key <<< "$result"
    [[ $kind == SecureString && $key =~ ^[^[:space:]]+$ ]] || return 1
    printf '%s' "$key" > "$1" && chmod 0444 "$1"
)

was_args() {
    local primary jdbc_url key_file mount
    read -r primary < "$cfg/primary" || return 1
    jdbc_url=$(db_url "$primary") || return 1
    test -s "$cfg/app" && test -s "$cfg/jwt-secret" || return 1
    args=(-p 8080:8080 --memory 1250m
        -e SPRING_PROFILES_ACTIVE=prod
        -e "DB_URL=$jdbc_url"
        -e DB_USERNAME=wlp_app -e SPRING_CONFIG_IMPORT=configtree:/run/secrets/
        -e "AI_CHAT_PROVIDER=$ai_provider" -e "OPENAI_MODEL=$ai_model"
        -e SPRING_JPA_HIBERNATE_DDL_AUTO=validate
        -e MANAGEMENT_ENDPOINT_HEALTH_SHOW_COMPONENTS=always
        -e 'JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=65'
        --mount "type=bind,src=$cfg/app,dst=/run/secrets/DB_PASSWORD,readonly"
        --mount "type=bind,src=$cfg/jwt-secret,dst=/run/secrets/JWT_SECRET,readonly")
    if [[ $ai_provider == openai ]]; then
        # 컨테이너별 파일을 사용해 이전 컨테이너가 원래 설정과 키로 재시작할 수 있게 합니다.
        install -d -m 0700 "$cfg/openai-keys" || return 1
        key_file=$(mktemp "$cfg/openai-keys/key.XXXXXXXX") || return 1
        mount="type=bind,src=$key_file,dst=/run/secrets/OPENAI_API_KEY,readonly"
        if ! fetch_openai_key "$key_file" ||
           ! docker run --rm --pull=never --network none --entrypoint /bin/sh --mount "$mount" "$1" \
               -ec 'test "$(id -u)" -ne 0 && test -r /run/secrets/OPENAI_API_KEY && test -s /run/secrets/OPENAI_API_KEY' >/dev/null; then
            rm -f -- "$key_file"
            return 1
        fi
        candidate_key=$key_file
        args+=(--mount "$mount")
    fi
}

start_candidate() {
    docker run -d --restart unless-stopped --log-driver local --log-opt max-size=10m --log-opt max-file=3 \
        --name "$name" "${args[@]}" "$1" >/dev/null
}

remove_app() {
    local container=$1 key=
    shift
    if [[ $role == was ]]; then
        key=$(docker container inspect --format \
            '{{range .Mounts}}{{if eq .Destination "/run/secrets/OPENAI_API_KEY"}}{{.Source}}{{end}}{{end}}' "$container") || return 1
    fi
    docker rm "$@" "$container" >/dev/null || return 1
    if [[ $key == "$cfg"/openai-keys/key.???????? ]]; then
        rm -f -- "$key" || printf '사용이 끝난 OpenAI 비밀 파일을 정리하지 못했습니다.\n' >&2
    fi
}

prepare_candidate() {
    if [[ $role == web ]]; then
        args=(-p 127.0.0.1:18082:80 --memory 256m)
    else
        read_ai_settings && was_args "$1"
    fi
}

recover() {
    [[ -f $pending ]] || return 0
    local old state
    read -r old < "$pending" || return 1
    if exists "$previous"; then
        [[ $(ref "$previous") == "$old" ]] || return 1
        if exists "$name"; then remove_app "$name" -f || return 1; fi
        docker rename "$previous" "$name" || return 1
    fi
    [[ $(ref "$name") == "$old" ]] || return 1
    state=$(docker container inspect --format '{{.State.Running}}' "$name") || return 1
    if [[ $state != true ]]; then docker start "$name" >/dev/null || return 1; fi
    wait_ready && rm -f -- "$pending"
}

record_pending() {
    local tmp
    tmp=$(mktemp "$cfg/.pending.XXXXXX") || return 1
    if ! printf '%s\n' "$1" > "$tmp" || ! mv -fT -- "$tmp" "$pending"; then
        rm -f -- "$tmp"
        return 1
    fi
}

replace() {
    local image=$1 old ai_provider ai_model candidate_key=
    local -a args
    [[ ! -e $pending ]] || die 'pending 상태를 recover로 확인하세요.'
    old=$(ref "$name")
    # 시크릿 조회와 실제 이미지 사용자의 읽기 검증을 기존 컨테이너 중지 전에 완료합니다.
    prepare_candidate "$image" || die '컨테이너 설정 또는 런타임 시크릿 준비 실패'
    if ! { ! exists "$previous" || remove_app "$previous"; } || ! record_pending "$old"; then
        if [[ -n $candidate_key ]]; then rm -f -- "$candidate_key"; fi
        die '배포 상태 기록 또는 이전 컨테이너 정리 실패'
    fi
    if docker stop -t 25 "$name" >/dev/null &&
       docker rename "$name" "$previous" &&
       start_candidate "$image" && wait_ready && rm -f -- "$pending"; then
        return 0
    fi
    if recover; then
        if [[ -n $candidate_key ]]; then rm -f -- "$candidate_key"; fi
    else
        printf '롤백 미완료: pending 확인 필요\n' >&2
    fi
    return 1
}

case "${1:-}" in
    status)
        printf '%s current=%s previous=%s pending=%s\n' "$role" "$(ref "$name" || true)" \
            "$(ref "$previous" 2>/dev/null || true)" "$(cat "$pending" 2>/dev/null || true)" ;;
    probe) probe ;;
    recover) recover ;;
    deploy)
        image=${2:-}
        digest "$image" || die '전체 registry digest가 필요합니다.'
        [[ ! -e $pending ]] || die 'pending 상태를 먼저 복구하세요.'
        if [[ $(ref "$name") == "$image" ]]; then probe; exit; fi
        pull "$image"
        replace "$image" ;;
    rollback)
        image=${2:-}
        digest "$image" || die '되돌릴 현재 digest가 필요합니다.'
        [[ ! -e $pending && $(ref "$name") == "$image" ]] || die '현재 이미지 또는 pending을 확인하세요.'
        old=$(ref "$previous")
        record_pending "$old" && recover ;;
    db-endpoint)
        [[ $role == was && ${2:-} =~ ^10\.[0-9]{1,3}\.(31|32)\.10$ ]] || exit 2
        if ! exists "$name" && [[ -f $pending ]] && exists "$previous"; then
            read -r old < "$pending"
            digest "$old" && [[ $(ref "$previous") == "$old" ]] || die '이전 WAS 이미지를 확인하세요.'
            docker rename "$previous" "$name"
        fi
        image=$(ref "$name")
        digest "$image" || die '실제 WAS 이미지가 필요합니다.'
        desired_url=$(db_url "$2")
        peer_address=${desired_url#*,}
        peer_address=${peer_address%%:*}
        reverse_url=$(db_url "$peer_address")
        if [[ ! -e $pending ]] &&
            docker container inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$name" |
                grep -Fx -e "DB_URL=$desired_url" -e "DB_URL=$reverse_url" >/dev/null &&
            probe; then
            record_primary "$2"
            exit
        fi
        # 장애 전환 후 기존 DB 주소로 돌아가지 않습니다.
        if [[ -e $pending ]]; then
            read -r old < "$pending"
            [[ $old == "$image" ]] || die '다른 이미지 배포를 먼저 복구하세요.'
            if exists "$previous"; then
                [[ $(ref "$previous") == "$image" ]] || die '이전 이미지가 다릅니다.'
                remove_app "$previous"
            fi
            rm -f -- "$pending"
        fi
        record_primary "$2"
        # 같은 digest를 새 DB 주소로 재생성합니다. 실패 시 상태를 남겨 운영자가 재시도합니다.
        replace "$image" ;;
    *) exit 2 ;;
esac
