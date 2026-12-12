#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/runtime.sh"
backup_dir=${WLP_BACKUP_DIR:-/srv/project/backups}

mode=fresh
[[ ${WLP_DEV_LXC:-0} == 0 || ${WLP_DEV_LXC:-0} == 1 ]] || die 'WLP_DEV_LXC는 0 또는 1입니다.'
container_type=$(systemd-detect-virt --container 2>/dev/null) || container_type=none
if [[ ${WLP_DEV_LXC:-0} == 1 ]]; then
    [[ $container_type == lxc || $container_type == lxc-libvirt ]] ||
        die 'WLP_DEV_LXC=1은 DEV LXC 호스트에서만 사용하세요.'
    mode=existing
elif [[ ${1:-} == up && ( $container_type == lxc || $container_type == lxc-libvirt || -d $state_dir ) ]]; then
    die '기존 DEV LXC 기동에는 WLP_DEV_LXC=1이 필요합니다.'
fi
configure_compose "$mode"

private_dir() {
    local dir=$1 mode
    [[ $dir == /* && -d $dir && ! -L $dir ]] || die "기존 전용 디렉터리를 확인하세요: $dir"
    mode=$(stat -c '%a' -- "$dir")
    (( (8#$mode & 0007) == 0 )) || die "기타 사용자 접근이 허용됩니다: $dir"
}

init_secrets() {
    local name file
    [[ $WLP_DEV_SECRETS_DIR == /* ]] || die '시크릿 경로는 절대경로여야 합니다.'
    if [[ ! -e $WLP_DEV_SECRETS_DIR && ! -L $WLP_DEV_SECRETS_DIR ]]; then
        mkdir -m 0700 -- "$WLP_DEV_SECRETS_DIR"
        # 공용 상위 경로에서 상속한 SetGID는 새 시크릿 경로에서만 해제합니다.
        chmod g-s -- "$WLP_DEV_SECRETS_DIR"
    fi
    private_dir "$WLP_DEV_SECRETS_DIR"
    [[ $(stat -c '%a' -- "$WLP_DEV_SECRETS_DIR") == 700 ]] ||
        die '시크릿 디렉터리 권한을 0700으로 설정하세요.'
    for name in db app grafana; do
        file="$WLP_DEV_SECRETS_DIR/$name"
        [[ ! -L $file ]] || die "시크릿 파일이 심볼릭 링크입니다: $name"
        if [[ ! -e $file ]]; then
            # 각 컨테이너의 비루트 계정은 자신에게 마운트된 파일만 읽습니다.
            (set -o noclobber; umask 077; openssl rand -hex 32 > "$file")
            chmod 0444 -- "$file"
        fi
        [[ -f $file && -s $file && $(stat -c '%a' -- "$file") == 444 ]] ||
            die "시크릿 파일 형식과 0444 권한을 확인하세요: $name"
    done
}

smoke() {
    local addr="http://127.0.0.1:${WLP_WEB_PORT:-8200}"
    curl -fsS --max-time 10 "$addr/healthz"
    curl -fsS --max-time 10 "$addr/" >/dev/null
    if [[ $mode == fresh && ${WLP_DEV_APP:-0} != 1 ]]; then
        curl -fsS --max-time 10 "$addr/api/health"
        printf '\n'
    fi
    "${compose[@]}" exec -T postgres psql -v ON_ERROR_STOP=1 -U postgres -d wlp \
        -c "SELECT '[1,2,3]'::vector <-> '[1,2,3]'::vector AS vector_distance;"
    curl -fsS --max-time 10 "http://127.0.0.1:${WLP_GRAFANA_PORT:-8202}/api/health"
    "${compose[@]}" exec -T prometheus wget -Y off -qO- http://127.0.0.1:9090/-/ready
    "${compose[@]}" exec -T prometheus wget -Y off -qO- http://127.0.0.1:9090/api/v1/targets |
        python3 -c 'import json,sys; sys.exit(not any(t["labels"].get("job")=="was" and t["health"]=="up" for t in json.load(sys.stdin)["data"]["activeTargets"]))'
    curl -fsS --max-time 10 "http://127.0.0.1:${WLP_JENKINS_PORT:-8201}/login" >/dev/null
}

backup() (
    local destination temporary
    private_dir "$backup_dir"
    umask 077
    temporary=$(mktemp "$backup_dir/.wlp-XXXXXX")
    trap 'rm -f -- "$temporary"' EXIT
    destination="$backup_dir/wlp-$(date -u +%Y%m%dT%H%M%SZ)-${temporary##*-}.dump"
    "${compose[@]}" exec -T postgres pg_dump -U postgres -d wlp --format=custom > "$temporary"
    "${compose[@]}" exec -T postgres pg_restore --list < "$temporary" >/dev/null
    mv -T -- "$temporary" "$destination"
    printf '%s\n' "$destination"
)

restore() {
    local dump=${1:-} database=${2:-}
    [[ -f $dump && -r $dump && $database =~ ^wlp_restore_[a-z0-9_]{1,40}$ ]] ||
        die 'restore에는 덤프 경로와 새 DB 이름 wlp_restore_<이름>이 필요합니다.'
    "${compose[@]}" exec -T postgres pg_restore --list < "$dump" >/dev/null
    # createdb가 기존 DB에 덮어쓰기하는 경로를 차단합니다.
    "${compose[@]}" exec -T postgres createdb -U postgres "$database"
    "${compose[@]}" exec -T postgres pg_restore --exit-on-error --single-transaction \
        -U postgres -d "$database" < "$dump"
}

legacy_ref() {
    if [[ $2 == nginx:* ]]; then printf 'placeholder\n'
    elif is_ref "$1" "$2"; then printf '%s\n' "$2"
    else return 1
    fi
}

init_service_state() {
    local service=$1 image detected prior=- pinned=- legacy
    if [[ -e $state_dir/$service.state || -L $state_dir/$service.state ]]; then
        read_state "$service" || die "기존 상태 파일이 잘못되었습니다: $service"
        return 0
    fi
    image=$(docker container inspect --format '{{.Config.Image}}' "wlp-dev-$service-1")
    detected=$(legacy_ref "$service" "$image") || detected=
    [[ ! -L $state_dir/$service.current && ! -L $state_dir/$service.previous ]] ||
        die "이전 상태 파일이 심볼릭 링크입니다: $service"
    if [[ -f $state_dir/$service.current ]]; then
        legacy=$(<"$state_dir/$service.current")
        detected=$(legacy_ref "$service" "$legacy") || die "이전 current 참조를 확인하세요: $service"
    fi
    if [[ -f $state_dir/$service.previous ]]; then
        legacy=$(<"$state_dir/$service.previous")
        if [[ -n $legacy && $legacy != - ]]; then
            prior=$(legacy_ref "$service" "$legacy") || die "이전 previous 참조를 확인하세요: $service"
        fi
    fi
    [[ -n $detected ]] || die "실행 중인 이미지 취득 실패: $service"
    if [[ $detected == wlp-backend:dev-test || $prior == wlp-backend:dev-test ]]; then
        pinned=$(image_id wlp-backend:dev-test) || die '초기 WAS 로컬 이미지가 필요합니다.'
    fi
    resolve_image "$service" "$detected" "$pinned" || die "현재 이미지 확인 실패: $service"
    matches_container "$service" "$resolved_id" || die "컨테이너와 이전 current가 다릅니다: $service"
    write_state "$service" "$detected" "$prior" - "$pinned" || die "상태 생성 실패: $service"
    printf '상태 초기화: %s %s\n' "$service" "$detected"
}

existing_only() { [[ $mode == existing ]] || die '기존 DEV에서 WLP_DEV_LXC=1이 필요합니다.'; }

prepare_app() {
    local service=$1
    read_state "$service" || die "유효한 상태가 없습니다: $service. 먼저 state-init을 실행하세요."
    recover_pending "$service" || die "미완료 배포 복구 실패: $service"
    resolve_image "$service" "$current" "$local_id" || die "마지막 정상 이미지 확인 실패: $service"
    if docker container inspect "wlp-dev-$service-1" >/dev/null 2>&1; then
        matches_container "$service" "$resolved_id" || die "컨테이너 이미지가 기록과 다릅니다: $service"
    fi
    app_overrides "$service" "$current" "$resolved_ref"
}

start_existing() {
    local name
    local -a app_compose=("${compose[@]}")
    lock_state
    # 누락된 시크릿을 초기화하면 기존 DB 계정과 불일치하므로 검사만 합니다.
    for name in db app grafana; do
        [[ -f $WLP_DEV_SECRETS_DIR/$name && -s $WLP_DEV_SECRETS_DIR/$name ]] ||
            die "필요한 기존 시크릿 파일을 확인하세요: $name"
    done
    prepare_app web
    prepare_app was
    "${app_compose[@]}" up -d --no-recreate --pull never --wait --wait-timeout 180
}

# 같은 파일을 정식 경로로 옮길 때만 한 서비스의 bind mount를 교체합니다.
migrate_mount() {
    local service=$1 relative dst volume= volume_dst= source ref current_volume
    local container="wlp-dev-$service-1"
    local mount_format='{{range .Mounts}}{{printf "%s\t%s\t%s\n" .Destination .Source .Name}}{{end}}'
    case "$service" in
        postgres)
            relative=common/postgres/init.sh; dst=/docker-entrypoint-initdb.d/10-wlp-init.sh
            volume=wlp-dev_db; volume_dst=/var/lib/postgresql/data ;;
        nginx) relative=dev/runtime/gateway.conf; dst=/etc/nginx/conf.d/default.conf ;;
        web) relative=dev/runtime/stub-web.conf; dst=/etc/nginx/conf.d/default.conf ;;
        prometheus)
            relative=dev/runtime/prometheus.yml; dst=/etc/prometheus/prometheus.yml
            volume=wlp-dev_prometheus; volume_dst=/prometheus ;;
        grafana)
            relative=dev/runtime/grafana-datasource.yml
            dst=/etc/grafana/provisioning/datasources/prometheus.yml
            volume=wlp-dev_grafana; volume_dst=/var/lib/grafana ;;
        *) die 'mount-migrate {nginx|web|prometheus|grafana|postgres}' ;;
    esac
    lock_state
    if [[ $service == web ]]; then
        read_state web && [[ $current == placeholder && $pending == - ]] ||
            die 'WEB이 안정된 Placeholder 상태일 때만 이 명령을 사용하세요.'
    fi
    local mounts
    mounts=$(docker container inspect --format "$mount_format" "$container")
    source=$(awk -F '\t' -v target="$dst" '$1 == target {print $2}' <<< "$mounts")
    local target
    target=$(realpath -e -- "$runtime_dir/../../$relative")
    if [[ $source == "$target" ]]; then
        printf '이미 정식 경로를 사용합니다: %s\n' "$service"
        return 0
    fi
    [[ $source == /home/*/wlp-dev-deploy.*/"$relative" ]] &&
        cmp -s -- "$source" "$target" || die "임시 경로 또는 두 설정의 내용을 확인하세요: $service"
    ref=$(compose_image "$service")
    local expected_id
    expected_id=$(image_id "$ref")
    matches_container "$service" "$expected_id" || die "이미지가 다릅니다: $service"
    if [[ -n $volume ]]; then
        current_volume=$(awk -F '\t' -v target="$volume_dst" '$1 == target {print $3}' <<< "$mounts")
        [[ $current_volume == "$volume" ]] || die "현재 볼륨이 다릅니다: $service"
    fi
    if [[ $service == postgres ]]; then
        [[ $(docker container inspect --format '{{.State.Health.Status}}' "$container") == healthy ]] ||
            die '정상 PostgreSQL에서만 mount 이전을 진행하세요.'
    fi
    "${compose[@]}" up -d --no-deps --force-recreate --pull never --wait --wait-timeout 120 "$service"
    mounts=$(docker container inspect --format "$mount_format" "$container")
    [[ $(awk -F '\t' -v target="$dst" '$1 == target {print $2}' <<< "$mounts") == "$target" ]] ||
        die "정식 bind mount 확인 실패: $service"
    if [[ -n $volume ]]; then
        [[ $(awk -F '\t' -v target="$volume_dst" '$1 == target {print $3}' <<< "$mounts") == "$volume" ]] ||
            die "기존 볼륨 확인 실패: $service"
    fi
    printf '정식 bind mount 확인: %s\n' "$service"
}

case "${1:-}" in
    init)
        [[ $mode == fresh && ! -d $state_dir ]] || die '기존 서버에서는 시크릿을 새로 생성하지 않습니다.'
        init_secrets ;;
    state-init)
        existing_only; lock_state; init_service_state web; init_service_state was ;;
    recover)
        existing_only
        [[ $# == 2 && ( $2 == web || $2 == was ) ]] || die 'recover {web|was}'
        lock_state; read_state "$2" || die "유효한 상태가 없습니다: $2"
        recover_pending "$2" || die "복구 실패: $2" ;;
    up)
        if [[ $mode == existing ]]; then start_existing
        else
            if [[ ${WLP_DEV_APP:-0} == 1 ]]; then compose+=(-f "$runtime_dir/compose.app.yml"); fi
            init_secrets
            "${compose[@]}" up -d --wait --wait-timeout 180
        fi ;;
    mount-migrate)
        existing_only; [[ $# == 2 ]] || die 'mount-migrate SERVICE'; migrate_mount "$2" ;;
    status) "${compose[@]}" ps ;;
    smoke) smoke ;;
    backup) backup ;;
    restore) restore "${2:-}" "${3:-}" ;;
    *) die '사용법: wlp-dev.sh {init|state-init|recover {web|was}|mount-migrate SERVICE|up|status|smoke|backup|restore <덤프> <새 DB 이름>}' ;;
esac
