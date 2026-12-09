#!/usr/bin/env bash
# 배포와 호스트 기동이 공유하는 Compose 및 상태 파일 처리입니다.
runtime_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
export WLP_DEV_SECRETS_DIR=${WLP_DEV_SECRETS_DIR:-/srv/project/.wlp-dev-secrets}
state_dir=${WLP_DEPLOY_STATE_DIR:-/srv/project/.wlp-deploy-state}
export WLP_DEPLOY_STATE_DIR="$state_dir"

die() { printf '오류: %s\n' "$*" >&2; exit 1; }
is_digest() { [[ $1 =~ ^quipu1/won-payday@sha256:[a-f0-9]{64}$ ]]; }
is_image_id() { [[ $1 =~ ^sha256:[a-f0-9]{64}$ ]]; }
is_ref() { [[ $2 == placeholder || ( $1 == was && $2 == wlp-backend:dev-test ) ]] || is_digest "$2"; }

configure_compose() {
    compose=(docker compose -p wlp-dev --project-directory "$runtime_dir" -f "$runtime_dir/compose.yml")
    if [[ $1 == existing ]]; then
        compose+=(-f "$runtime_dir/compose.lxc.yml" -f "$runtime_dir/compose.lxc-apparmor.yml"
            -f "$runtime_dir/compose.jenkins-lts.yml" -f "$runtime_dir/compose.jenkins-docker.yml"
            -f "$runtime_dir/compose.existing.yml")
    fi
}

lock_state() {
    [[ $state_dir == /* && -d $state_dir && ! -L $state_dir ]] ||
        die "기존 배포 상태 디렉터리를 확인하세요: $state_dir"
    [[ ! -L $state_dir/deploy.lock ]] || die '배포 락이 심볼릭 링크입니다.'
    # 기존 락의 inode가 유지되어야 호스트와 Jenkins가 같은 락을 사용합니다.
    local old_umask
    old_umask=$(umask)
    umask 077
    exec 9>>"$state_dir/deploy.lock"
    flock -x 9
    umask "$old_umask"
    if (( EUID == 0 )); then
        chown 1000 -- "$state_dir/deploy.lock"
        chmod u+rw -- "$state_dir/deploy.lock"
    fi
}

# 파일의 각 줄은 current, previous, pending 순서의 이미지 참조입니다.
# digest는 불변입니다. Placeholder와 초기 수동 WAS는 예상 이미지 ID를 별도 보존합니다.
read_state() {
    local service=$1 file="$state_dir/$1.state"
    [[ -f $file && ! -L $file ]] || return 1
    mapfile -t status_fields < "$file" || return 1
    [[ ${#status_fields[@]} == 4 ]] || return 1
    current=${status_fields[0]}
    previous=${status_fields[1]}
    pending=${status_fields[2]}
    local_id=${status_fields[3]}
    is_ref "$service" "$current" &&
        { [[ $previous == - ]] || is_ref "$service" "$previous"; } &&
        { [[ $pending == - ]] || is_digest "$pending"; } &&
        { [[ $local_id == - ]] || is_image_id "$local_id"; } &&
        { [[ $current != wlp-backend:dev-test && $previous != wlp-backend:dev-test ]] || is_image_id "$local_id"; }
}

write_state() (
    local service=$1 tmp
    tmp=$(mktemp "$state_dir/.state.XXXXXX") || return 1
    trap 'rm -f -- "$tmp"' EXIT
    if (( EUID == 0 )); then chown 1000 -- "$tmp" || return 1; fi
    printf '%s\n' "$2" "$3" "$4" "$5" > "$tmp" || return 1
    mv -fT -- "$tmp" "$state_dir/$service.state"
)


compose_image() {
    local service=$1 config ref

    config=$("${compose[@]}" config "$service") || return 1

    ref=$(awk -v service="$service" '
        $0 == "  " service ":" { found=1; next }
        found && /^  [^ ]/ { exit }
        found && /^    image: / { print $2; exit }
    ' <<< "$config") || return 1

    [[ -n "$ref" && "$ref" != *[[:space:]]* ]] || return 1
    printf '%s\n' "$ref"
}


image_id() {
    docker image inspect --format '{{.Id}}' "$1"
}

resolve_image() {
    local service=$1 ref=$2 pinned_id=$3
    resolved_ref=$ref
    if [[ $ref == placeholder ]]; then
        resolved_ref=$(compose_image "$service") || return 1
    elif [[ $ref == wlp-backend:dev-test ]]; then
        resolved_id=$(image_id "$ref" 2>/dev/null) || resolved_id=
        if [[ $resolved_id != "$pinned_id" ]]; then resolved_ref=$pinned_id; fi
    fi
    resolved_id=$(image_id "$resolved_ref" 2>/dev/null) || {
        printf '로컬 이미지 확인 실패: %s. digest 이미지는 인증된 경로에서 먼저 Pull하세요.\n' "$resolved_ref" >&2
        return 1
    }
    is_image_id "$resolved_id" || return 1
    [[ $ref != wlp-backend:dev-test || $resolved_id == "$pinned_id" ]]
}

matches_container() {
    local service=$1 expected_id=$2
    [[ $(docker container inspect --format '{{.Image}}' "wlp-dev-$service-1") == "$expected_id" ]]
}

app_overrides() {
    local service=$1 ref=$2 effective_ref=$3
    if [[ $ref == placeholder ]]; then return 0; fi
    if [[ $service == web ]]; then
        export WLP_WEB_IMAGE="$effective_ref"
    else
        export WLP_WAS_IMAGE="$effective_ref"
    fi
    app_compose+=(-f "$runtime_dir/compose.$service.yml")
    # Jenkins 및 호스트에 동일한 승인 경로가 명시된 경우에만 관리자 비밀 설정을 마운트합니다.
    # Compose .env만으로는 이 분기가 활성화되지 않습니다. 파일 내용은 읽거나 출력하지 않습니다.
    if [[ $service == was && -n ${WLP_DEV_ADMIN_PROPERTIES_FILE:-} ]]; then
        [[ $WLP_DEV_ADMIN_PROPERTIES_FILE == "$WLP_DEV_SECRETS_DIR"/admin.properties ]] ||
            { printf '관리자 설정은 승인된 DEV 시크릿 경로만 사용할 수 있습니다.\n' >&2; return 1; }
        export WLP_DEV_ADMIN_PROPERTIES_FILE
        app_compose+=(-f "$runtime_dir/compose.admin.yml")
    fi
}

health_check() {
    local service=$1 ref=$2 expected_id=$3 response attempt
    for ((attempt=1; attempt<=30; attempt++)); do
        if matches_container "$service" "$expected_id"; then
            if [[ $service == web ]]; then
                docker exec wlp-dev-nginx-1 wget -T 3 -qO /dev/null http://127.0.0.1/ && return 0
            elif [[ $ref == placeholder ]]; then
                response=$(docker exec wlp-dev-nginx-1 wget -T 3 -qO- http://127.0.0.1/api/health) &&
                    [[ $response == *wlp-was-placeholder* ]] && return 0
            elif response=$(docker exec wlp-dev-nginx-1 wget -T 3 -qO- http://was:8080/actuator/health) &&
                grep -Eq '"db"[[:space:]]*:[[:space:]]*\{[[:space:]]*"status"[[:space:]]*:[[:space:]]*"UP"' <<< "$response" &&
                docker exec "wlp-dev-$service-1" sh -ec 'test -f /run/secrets/spring.datasource.password && test -r /run/secrets/spring.datasource.password && test -s /run/secrets/spring.datasource.password'; then
                return 0
            fi
        fi
        sleep 3
    done
    return 1
}

replace_app() {
    local service=$1 ref=$2 pinned_id=$3
    resolve_image "$service" "$ref" "$pinned_id" || return 1
    local expected_id=$resolved_id
    local -a app_compose=("${compose[@]}")
    app_overrides "$service" "$ref" "$resolved_ref" || return 1
    "${app_compose[@]}" up -d --no-deps --force-recreate --pull never "$service" &&
        health_check "$service" "$ref" "$expected_id"
}

recover_pending() {
    local service=$1
    [[ $pending != - ]] || return 0
    printf '미완료 배포 복구: %s -> %s\n' "$service" "$current" >&2
    replace_app "$service" "$current" "$local_id" &&
        write_state "$service" "$current" "$previous" - "$local_id"
}
