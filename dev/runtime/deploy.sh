#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/runtime.sh"

service=${1:-}
target=${2:-}
[[ $# == 2 && ( $service == web || $service == was ) ]] ||
    die "사용법: $0 {web|was} IMAGE_DIGEST"
is_digest "$target" || die 'quipu1/won-payday의 전체 sha256 digest 참조가 필요합니다.'

configure_compose existing
lock_state
read_state "$service" || die '호스트에서 wlp-dev.sh state-init을 실행하세요.'
recover_pending "$service" || die '미완료 배포 복구 실패. 이전 이미지와 상태를 확인하세요.'
read_state "$service" || die '복구 후 상태를 읽을 수 없습니다.'
resolve_image "$service" "$current" "$local_id" || die '롤백 이미지를 준비하세요.'
matches_container "$service" "$resolved_id" || die '실행 컨테이너와 마지막 정상 이미지가 다릅니다.'
resolve_image "$service" "$target" - || die 'Jenkins에서 후보 digest를 먼저 Pull하세요.'

# 후보를 적용하기 전에 복구 기준을 기록합니다.
write_state "$service" "$current" "$previous" "$target" "$local_id" ||
    die '배포 시작 상태 저장 실패. 실행 중인 컨테이너는 유지됩니다.'

if replace_app "$service" "$target" - &&
    write_state "$service" "$target" "$current" - "$local_id"; then
    printf '배포 성공: %s %s\n' "$service" "$target"
    exit 0
fi

printf '배포 실패: %s. 마지막 정상 이미지로 복구합니다.\n' "$service" >&2
pending=$target
if recover_pending "$service"; then
    printf '롤백 성공: %s %s\n' "$service" "$current" >&2
else
    printf '롤백 또는 상태 정리 실패: %s. pending을 보존합니다.\n' "$service" >&2
fi
exit 1
