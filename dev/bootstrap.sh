#!/usr/bin/env bash
set -euo pipefail

readonly docker_source='https://download.docker.com/linux/ubuntu'
readonly docker_key_fingerprint='9DC858229FC7DD38854AE2D88D81803C0EBFCD88'
readonly -a docker_packages=(
    'docker-ce=5:29.10.0-1~ubuntu.24.04~noble'
    'docker-ce-cli=5:29.10.0-1~ubuntu.24.04~noble'
    'containerd.io=2.4.2-4~ubuntu.24.04~noble'
    'docker-buildx-plugin=0.39.1-1~ubuntu.24.04~noble'
    'docker-compose-plugin=5.8.0-1~ubuntu.24.04~noble'
)
readonly -a repositories=(infra backend frontend)
readonly repository_branch=develop

project_root=/srv/project
project_group=

usage() {
    cat <<'USAGE'
사용법: bootstrap.sh [check|install-docker|checkout] [--root 절대경로] [--group 그룹명]

check           DEV 서버, Docker, 경로 권한, 저장소 읽기 전용 점검 (기본)
install-docker  Ubuntu 24.04 amd64에 빠진 Docker 패키지를 고정 버전으로 설치
checkout        누락된 GitHub 저장소를 빈 경로에 develop으로 복제
--root          프로젝트 경로 (기본 /srv/project)
--group         공용 그룹 이름 (생략 시 프로젝트 경로의 그룹 사용)
USAGE
}

die() {
    printf '오류: %s\n' "$*" >&2
    exit 1
}

require_commands() {
    local name
    for name in "$@"; do
        command -v "$name" >/dev/null || die "필요한 명령이 없습니다: $name"
    done
}

check_target_os() {
    local ID= VERSION_ID= VERSION_CODENAME=
    # OS 정보는 서버가 제공하는 표준 파일에서 확인합니다.
    [[ -r /etc/os-release ]] || return 1
    # shellcheck source=/dev/null
    . /etc/os-release
    [[ $ID == ubuntu && $VERSION_ID == 24.04 && $VERSION_CODENAME == noble &&
        $(uname -m) == x86_64 ]]
}

package_version() {
    local status_version
    status_version=$(dpkg-query -W -f='${db:Status-Status} ${Version}' -- "$1" 2>/dev/null) ||
        return 0
    if [[ $status_version == 'installed '* ]]; then
        printf '%s' "${status_version#installed }"
    elif [[ $status_version != 'config-files '* && $status_version != 'not-installed '* ]]; then
        # 부분 설치 상태는 자동으로 복구하거나 덮어쓰지 않습니다.
        printf '%s' "${status_version%% *}"
    fi
}

check_docker() {
    local entry package installed holds failed=0
    if ! holds=$(apt-mark showhold 2>/dev/null); then
        printf '확인 필요: APT hold 상태를 읽을 수 없습니다.\n' >&2
        failed=1
    fi
    for entry in "${docker_packages[@]}"; do
        package=${entry%%=*}
        installed=$(package_version "$package")
        if [[ $installed == "${entry#*=}" ]]; then
            printf '정상: %s %s\n' "$package" "$installed"
            if ! grep -Fxq -- "$package" <<< "$holds"; then
                printf '확인 필요: %s 버전은 일치하지만 APT hold가 없습니다.\n' "$package" >&2
                failed=1
            fi
        else
            printf '확인 필요: %s 현재=%s 기준=%s\n' "$package" "${installed:-미설치}" "${entry#*=}" >&2
            failed=1
        fi
    done

    if command -v docker >/dev/null &&
        env -u DOCKER_CONTEXT -u DOCKER_HOST -u DOCKER_TLS_VERIFY docker \
            --host unix:///var/run/docker.sock version --format '로컬 Docker 서버 {{.Server.Version}}' 2>/dev/null &&
        docker compose version 2>/dev/null; then
        return "$failed"
    fi
    printf '확인 필요: 로컬 Docker 소켓 접근 또는 Compose 실행 실패\n' >&2
    return 1
}

check_directory() {
    local path=$1 role=$2 info mode owner group bits
    if [[ -L $path || ! -d $path ]]; then
        printf '확인 필요: %s 경로가 실제 디렉터리가 아닙니다.\n' "$path" >&2
        return 1
    fi
    info=$(stat -c '%a %U %G' -- "$path") || return 1
    read -r mode owner group <<< "$info"
    bits=$((8#$mode))
    printf '권한: %s %s:%s %s\n' "$path" "$owner" "$group" "$mode"
    if [[ $role == backup ]]; then
        if (( (bits & 0007) == 0 )); then return 0; fi
        printf '확인 필요: 백업 경로에 기타 사용자 권한이 있습니다.\n' >&2
    elif [[ $group == "$project_group" ]] && (( (bits & 02072) == 02070 )); then
        return 0
    else
        printf '확인 필요: %s 공용 그룹(%s), SetGID, 그룹 rwx 및 기타 사용자 쓰기 권한을 확인하세요.\n' \
            "$path" "$project_group" >&2
    fi
    return 1
}

check_project_directory() {
    if [[ -L $project_root || ! -d $project_root ]]; then
        printf '확인 필요: 프로젝트 경로가 실제 디렉터리가 아닙니다: %s\n' "$project_root" >&2
        return 1
    fi
    if [[ -z $project_group ]]; then
        project_group=$(stat -c '%G' -- "$project_root") || return 1
        printf '공용 그룹: %s (프로젝트 경로 기준)\n' "$project_group"
    elif ! getent group "$project_group" >/dev/null; then
        printf '확인 필요: 지정한 공용 그룹이 없습니다.\n' >&2
        return 1
    fi
    check_directory "$project_root" project
}

expected_origin() {
    local url=$1 repo=$2
    case "$url" in
        "https://github.com/won-payday/$repo"|"https://github.com/won-payday/$repo.git"|\
        "git@github.com:won-payday/$repo"|"git@github.com:won-payday/$repo.git"|\
        "ssh://git@github.com/won-payday/$repo"|"ssh://git@github.com/won-payday/$repo.git")
            return 0 ;;
        *) return 1 ;;
    esac
}

inspect_repository() {
    local repo=$1 path="$project_root/$1" top origin stored_origin branch changes marker
    if [[ ! -e $path && ! -L $path ]]; then
        printf '복제 필요: %s (경로 없음)\n' "$repo"
        return 2
    fi
    if ! check_directory "$path" repo; then
        return 1
    fi
    marker=$(find "$path" -mindepth 1 -maxdepth 1 -printf x -quit) || return 1
    if [[ -z $marker ]]; then
        printf '복제 필요: %s (빈 디렉터리)\n' "$repo"
        return 2
    fi

    # 원격 URL과 변경 파일명은 출력하지 않습니다.
    if ! top=$(git -C "$path" rev-parse --show-toplevel 2>/dev/null) ||
        [[ $top != "$(realpath -e -- "$path")" ]] ||
        ! git -C "$path" rev-parse --verify --quiet 'HEAD^{commit}' >/dev/null 2>&1; then
        printf '확인 필요: %s 기존 내용이 있는 경로가 독립 Git 체크아웃인지 확인하세요.\n' "$repo" >&2
        return 1
    fi
    stored_origin=$(git -C "$path" config --get-all remote.origin.url 2>/dev/null) || stored_origin=
    origin=$(git -C "$path" remote get-url --all origin 2>/dev/null) || origin=
    branch=$(git -C "$path" symbolic-ref --quiet --short HEAD 2>/dev/null) || branch=
    if ! expected_origin "$stored_origin" "$repo" || ! expected_origin "$origin" "$repo"; then
        printf '확인 필요: %s origin이 지정된 GitHub 저장소와 일치하지 않습니다.\n' "$repo" >&2
        return 1
    fi
    if [[ $branch != "$repository_branch" ]]; then
        printf '확인 필요: %s 로컬 브랜치가 %s가 아닙니다.\n' "$repo" "$repository_branch" >&2
        return 1
    fi
    if ! changes=$(git --no-optional-locks -C "$path" status --porcelain=v1 --untracked-files=normal 2>/dev/null) ||
        [[ -n $changes ]]; then
        printf '확인 필요: %s 로컬 변경이 있거나 작업 트리 상태를 읽을 수 없습니다.\n' "$repo" >&2
        return 1
    fi
    printf '정상: %s 원격·브랜치·작업 트리\n' "$repo"
}

check_host() {
    local failed=0 repo container_type cgroup_type
    printf '아키텍처: %s\n' "$(uname -m)"
    container_type=$(systemd-detect-virt --container 2>/dev/null) || container_type=none
    printf '컨테이너 유형: %s\n' "$container_type"
    if [[ $container_type != lxc && $container_type != lxc-libvirt ]]; then
        printf '확인 필요: 대상 환경의 LXC 여부를 확인하세요.\n' >&2
        failed=1
    fi
    if cgroup_type=$(stat -fc '%T' -- /sys/fs/cgroup 2>/dev/null); then
        printf 'cgroup 파일시스템: %s\n' "$cgroup_type"
    else
        printf '확인 필요: cgroup 파일시스템을 읽을 수 없습니다.\n' >&2
        failed=1
    fi
    if ! check_target_os; then
        printf '확인 필요: 설치 기준은 Ubuntu 24.04 amd64입니다.\n' >&2
        failed=1
    fi
    check_docker || failed=1

    if check_project_directory; then
        df -hP -- "$project_root" || failed=1
        check_directory "$project_root/backups" backup || failed=1
        for repo in "${repositories[@]}"; do
            inspect_repository "$repo" || failed=1
        done
    else
        failed=1
    fi
    return "$failed"
}

checkout_repositories() {
    local repo code directory_lock url effective_url
    local -a missing=()
    check_project_directory || die '프로젝트 권한을 먼저 확인하세요.'
    require_commands flock
    # 이 스크립트의 동시 실행을 막되 프로젝트에 잠금 파일을 남기지 않습니다.
    exec {directory_lock}<"$project_root"
    flock -n "$directory_lock" || die '같은 프로젝트 경로에서 다른 checkout이 실행 중입니다.'
    umask 0007
    for repo in "${repositories[@]}"; do
        code=0
        inspect_repository "$repo" || code=$?
        case "$code" in
            0) ;;
            2) missing+=("$repo") ;;
            *) die '기존 경로를 보존했습니다. 체크아웃 상태를 확인한 뒤 다시 실행하세요.' ;;
        esac
    done
    for repo in "${missing[@]}"; do
        url="https://github.com/won-payday/$repo.git"
        effective_url=$(git ls-remote --get-url "$url" 2>/dev/null) ||
            die "$repo Git URL 설정을 확인할 수 없습니다."
        expected_origin "$effective_url" "$repo" || die "$repo Git URL 재작성 설정을 확인하세요."
    done
    for repo in "${missing[@]}"; do
        # 직전에 빈 경로인지 다시 확인합니다. Git은 실패한 clone을 정리합니다.
        code=0
        inspect_repository "$repo" || code=$?
        [[ $code == 2 ]] || die "$repo 경로가 점검 이후 변경되었습니다."
        if ! GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git clone --quiet \
            --branch "$repository_branch" --single-branch -- \
            "https://github.com/won-payday/$repo.git" "$project_root/$repo" 2>/dev/null; then
            die "$repo 복제에 실패했습니다. GitHub 접근과 해당 경로 상태를 확인하세요."
        fi
        inspect_repository "$repo" || die "$repo 복제 후 검증에 실패했습니다."
    done
}

configure_docker_apt() (
    local key_path=/etc/apt/keyrings/wlp-docker.asc
    local sources_path=/etc/apt/sources.list.d/wlp-docker.sources
    local source_file output temp_dir temp_key fingerprint expected_source
    for source_file in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
        [[ -f $source_file ]] || continue
        if grep -Eq '^[[:space:]]*(deb[[:space:]]|URIs:).*https://download\.docker\.com/linux/ubuntu([[:space:]/]|$)' "$source_file"; then
            printf '기존 Docker APT 소스 재사용\n'
            return
        fi
    done

    require_commands curl gpg install
    [[ ! -e $sources_path && ! -L $sources_path && ! -L $key_path ]] ||
        die '기존 WLP APT 설정을 확인하세요. 파일을 덮어쓰지 않습니다.'
    temp_dir=$(mktemp -d)
    temp_key="$temp_dir/docker.asc"
    trap 'rm -rf -- "$temp_dir"' EXIT
    if [[ -e $key_path ]]; then
        [[ -f $key_path ]] || die 'WLP Docker 키 경로가 일반 파일이 아닙니다.'
        cp -- "$key_path" "$temp_key"
    else
        curl --fail --silent --show-error --proto '=https' --max-time 30 \
            --output "$temp_key" "$docker_source/gpg" || die 'Docker APT 키를 내려받지 못했습니다.'
    fi

    # 공식 Docker 서명 키 하나만 허용합니다.
    output=$(gpg --batch --no-options --homedir "$temp_dir" --show-keys --with-colons "$temp_key" 2>/dev/null) ||
        die 'Docker APT 키를 읽을 수 없습니다.'
    fingerprint=$(awk -F: '$1=="pub"{pub++} $1=="fpr"&&!seen++{fpr=$10} END{if(pub==1)print fpr}' <<< "$output")
    [[ $fingerprint == "$docker_key_fingerprint" ]] || die 'Docker APT 키 지문이 일치하지 않습니다.'

    [[ -d /etc/apt/keyrings ]] || install -d -m 0755 /etc/apt/keyrings
    if [[ ! -e $key_path ]]; then
        (set -o noclobber; umask 0022; cat "$temp_key" > "$key_path") ||
            die 'Docker APT 키 파일을 추가하지 못했습니다.'
    fi
    expected_source=$(printf 'Types: deb\nURIs: %s\nSuites: noble\nComponents: stable\nArchitectures: amd64\nSigned-By: %s\n' \
        "$docker_source" "$key_path")
    (set -o noclobber; umask 0022; printf '%s\n' "$expected_source" > "$sources_path") ||
        die 'Docker APT 소스를 추가하지 못했습니다.'
    printf '추가한 APT 설정: %s, %s\n' "$key_path" "$sources_path"
)

install_docker() {
    local entry package installed plan
    local -a missing=() missing_names=()
    require_commands dpkg-query
    check_target_os || die 'Docker 설치는 Ubuntu 24.04 amd64에서만 지원합니다.'

    # 정상 설치는 권한 상승, APT 갱신, 데몬 재시작 없이 재사용합니다.
    for entry in "${docker_packages[@]}"; do
        package=${entry%%=*}
        installed=$(package_version "$package")
        if [[ -z $installed ]]; then
            missing+=("$entry")
            missing_names+=("$package")
        elif [[ $installed != "${entry#*=}" ]]; then
            die "$package 현재=$installed 기준=${entry#*=}. 기존 패키지는 변경하지 않습니다."
        fi
    done
    if (( ${#missing[@]} == 0 )); then
        printf '고정 버전이 모두 설치되어 있습니다. 설치를 건너뜁니다.\n'
        check_docker
        return
    fi

    (( EUID == 0 )) || die '누락 패키지 설치에는 sudo가 필요합니다.'
    require_commands apt-get apt-mark
    for package in docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc; do
        [[ -z $(package_version "$package") ]] ||
            die "충돌 가능 패키지 $package 설치가 확인됐습니다. 자동 제거하지 않습니다."
    done
    configure_docker_apt
    apt-get update
    plan=$(LC_ALL=C apt-get --simulate --no-remove --no-upgrade install "${missing[@]}") ||
        die '고정 버전을 설치할 수 없습니다. APT 소스와 버전 가용성을 확인하세요.'
    if grep -Eq '^Remv |^Inst [^ ]+ \[' <<< "$plan"; then
        die '기존 패키지 변경이 필요합니다. 설치를 중단합니다.'
    fi
    apt-get --no-remove --no-upgrade install "${missing[@]}"
    apt-mark hold "${missing_names[@]}"
    check_docker
}

main() {
    local action=check
    if [[ ${1:-} != -* && $# -gt 0 ]]; then
        action=$1
        shift
    fi
    while (( $# )); do
        case "$1" in
            --root|--group)
                (( $# >= 2 )) && [[ -n $2 && $2 != -* ]] || die "$1 값이 필요합니다."
                if [[ $1 == --root ]]; then project_root=$2; else project_group=$2; fi
                shift 2 ;;
            -h|--help) usage; return ;;
            *) die "알 수 없는 옵션: $1" ;;
        esac
    done
    [[ $project_root == /* && $project_root != / ]] || die '프로젝트 경로는 절대경로로 지정하세요.'
    while [[ $project_root == */ && $project_root != / ]]; do
        project_root=${project_root%/}
    done
    [[ -n $project_root && $project_root != / ]] || die '루트 디렉터리는 프로젝트 경로로 사용할 수 없습니다.'
    # 개인 Git 작업 트리 설정이 대상 경로 판단에 영향을 주지 않게 합니다.
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
    case "$action" in
        check)
            require_commands stat getent git find realpath dpkg-query df
            check_host ;;
        install-docker) install_docker ;;
        checkout)
            require_commands stat getent git find realpath
            checkout_repositories ;;
        *) usage >&2; die "알 수 없는 작업: $action" ;;
    esac
}

main "$@"
