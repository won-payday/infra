#!/usr/bin/env bash
set -euo pipefail
umask 077
mapfile -t target < /var/lib/wlp/backup-target
region=${target[0]} bucket=${target[1]}
backup_state=/var/lib/wlp
exec 9>"$backup_state/backup.lock"
flock -x 9
mountpoint -q /var/lib/wlp-db
temporary=$(mktemp)
stamp_tmp=
trap 'rm -f -- "$temporary"; if [[ -n $stamp_tmp ]]; then rm -f -- "$stamp_tmp"; fi' EXIT
case "${1:-}" in
    backup|scheduled)
        authority_rc=0
        docker exec -u postgres wlp-postgres /usr/local/bin/wlp-ha backup-writer || authority_rc=$?
        case "$authority_rc" in
            0) ;;
            3) if [[ $1 == scheduled ]]; then exit 0; else exit 1; fi ;;
            *) printf 'Monitor writer check failed; backup not recorded.\n' >&2; exit 1 ;;
        esac
        writable=$(docker exec -u postgres wlp-postgres psql -v ON_ERROR_STOP=1 -U postgres -AtXc \
            "select not pg_is_in_recovery() and current_setting('transaction_read_only')='off'")
        case "$writable" in
            t) ;;
            f) if [[ $1 == scheduled ]]; then exit 0; else exit 1; fi ;;
            *) printf 'DB 역할을 확인할 수 없습니다.\n' >&2; exit 1 ;;
        esac
        local_day=$(TZ=Asia/Seoul date +%F)
        stamp="$backup_state/backup.last-success"
        if [[ $1 == scheduled && -f $stamp && $(< "$stamp") == "$local_day" ]]; then
            exit 0
        fi
        key="postgres/wlp-$(date -u +%Y%m%dT%H%M%SZ)-${temporary##*.}.dump"
        docker exec --user postgres wlp-postgres pg_dump -U postgres -d wlp -Fc > "$temporary"
        docker exec --user postgres -i wlp-postgres pg_restore --list < "$temporary" >/dev/null
        docker exec -u postgres wlp-postgres /usr/local/bin/wlp-ha backup-writer
        aws s3 cp "$temporary" "s3://$bucket/$key" --region "$region" --only-show-errors
        # S3 업로드 성공 후에만 오늘의 백업 성공을 기록합니다.
        stamp_tmp=$(mktemp "$backup_state/.backup.XXXXXX")
        printf '%s\n' "$local_day" > "$stamp_tmp"
        mv -fT -- "$stamp_tmp" "$stamp"
        printf '%s\n' "$key"
        ;;
    restore)
        key=${2:-} db=${3:-}
        [[ $key =~ ^postgres/wlp-[a-zA-Z0-9-]+\.dump$ && $db =~ ^wlp_restore_[a-z0-9_]{1,40}$ ]] || exit 2
        aws s3 cp "s3://$bucket/$key" "$temporary" --region "$region" --only-show-errors
        docker exec --user postgres -i wlp-postgres pg_restore --list < "$temporary" >/dev/null
        docker exec --user postgres wlp-postgres createdb -U postgres "$db"
        docker exec --user postgres -i wlp-postgres pg_restore --exit-on-error --single-transaction -U postgres -d "$db" < "$temporary"
        ;;
    *) exit 2 ;;
esac
