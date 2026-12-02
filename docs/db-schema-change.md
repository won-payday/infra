# DEV·PRD DB 스키마 변경 가이드

**대상** · DB·BE 담당자와 승인된 운영자. 전달된 DEV WAS override와 PRD 이미지 교체 스크립트는 Hibernate `ddl-auto=validate`를 설정합니다. 공유 환경에는 승인된 SQL을 먼저 적용합니다. 조직 컨벤션의 `update` 표기는 격리 DB 검증과 환경별 런타임 설정을 대조할 때 참고하며, 실제 가동 WAS 속성은 운영 증빙으로 확인합니다.

[ERD v2.1](https://github.com/won-payday/backend/tree/develop/docs/erd/v2.1), [API 계약](https://github.com/won-payday/backend/tree/develop/docs/api), [AI v5](https://github.com/won-payday/backend/tree/develop/docs/ai/personas-v5)를 기준으로 검토합니다. Backend [PR #69](https://github.com/won-payday/backend/pull/69)의 최초 적재·보완 제약·복구 검증은 격리 환경에서 통과했습니다. 실제 DEV 적용 및 최초 적재는 [Backend #70](https://github.com/won-payday/backend/issues/70)에서 확인합니다. `docs/erd/v2.1/schema.sql`은 참고용이므로 공유 환경에 직접 적용하지 않습니다.

## 1. DB 담당자 인수인계

| 산출물 | 필수 내용 |
|---|---|
| ERD와 변경 명세 | ERD 편집 원본과 열람본, 엔티티·테이블 매핑, 제약·인덱스 변경, 변경 전후 호환 범위, 리뷰 담당자 |
| 버전 관리 DDL | 변경 ID, 대상 버전, 적용 순서, UTF-8/LF SQL, 파일 SHA-256, 승인된 커밋 SHA, 트랜잭션 가능 여부와 예상 잠금 시간 |
| 사전·사후 검증 SQL | 기대하는 적용 전 상태, 적용 후 카탈로그·제약·권한·인덱스 비교, 행 수나 검증 결과의 합격 기준 |
| 초기 데이터 | 별도 버전의 필수 참조 데이터와 DEV 전용 샘플 분리, 재실행 키·순서·행 수, 검증·되돌리기 방법 |
| RAG 데이터 | 별도 원본·권한·라이선스, 버전/체크섬·문서 ID·업데이트/삭제 방식, 임베딩 모델·차원·재처리 비용·검증 기준. 실제 데이터는 승인된 보관소에 둡니다. |
| 배포·복구 명세 | 구·신 WAS와 각 스키마의 호환성, 중단 필요 여부, 백업 확인, 실패 시 롤백 또는 수정 적용 기준 |

DDL, 초기 데이터, RAG 데이터는 별도 승인·실행 단위로 관리합니다. Hibernate validate는 엔티티와 스키마의 호환을 점검합니다. 데이터 적재·권한·쿼리 결과·RAG 품질은 담당자가 별도로 검증합니다.

환경별 앱 역할로 실제 필요한 테이블·시퀀스 권한과 앱의 읽기·쓰기 경로를 격리 DB에서 검증합니다. `develop`·`main` 병합은 Jenkins 자동 배포를 촉발할 수 있으므로 스키마 의존 변경을 병합하기 전에 대상 환경의 DDL·권한과 롤백 이미지 호환성을 확인합니다.

## 2. DEV 적용과 검증

1. DB 담당자와 BE 담당자가 변경 ID·SHA·파일 해시를 고정합니다. 여러 환경에 다른 SQL을 복사해 관리하지 않고 같은 승인 파일을 사용합니다.
2. 실제 DEV 원본을 건드리기 전에 최신 DEV 백업을 격리 DB에 복원합니다. 운영과 동일한 PostgreSQL·pgvector 범위에서 승인된 스키마·초기 데이터 검증을 수행합니다. 이후 공유 DEV에 적용할 때도 먼저 최신 상태와 백업을 확인합니다.
3. 트랜잭션 가능한 파일은 `psql -X -v ON_ERROR_STOP=1 --single-transaction -f ...`로 적용합니다. `CREATE INDEX CONCURRENTLY`처럼 트랜잭션 외부 실행이 필요한 DDL은 별도 변경 ID와 중간 상태 확인·복구 절차가 필요합니다.
4. 카탈로그 검증, 역할·권한, 초기 데이터 행 수·중복, 구·신 WAS validate/Health, 승인한 통합 테스트를 확인합니다. RAG 적재는 별도로 검증하고 재실행해 중복 처리 기준을 확인합니다. 결과와 소요 시간, 잠금을 변경 기록에 남깁니다.

## 3. PRD에서 한 번 적용

**선행 조건** · bootstrap과 복제 정상 확인, DEV 결과 리뷰, 승인된 배포 창, WAL 복제 확인, 검증된 복원 절차, 동일 SQL SHA가 필요합니다. 작업 중 운영자 외 스키마 작업을 막고 팀에 앱 쓰기 정책을 알립니다.

```bash
# 최신 HA 번들 디렉터리에서 관리자 실행
set -euo pipefail
source prd/aws-common.sh
bash prd/db-ops.sh status
writer=$(bash prd/verify.sh writer)
[[ $writer == Primary || $writer == Replica ]]
standby=Primary
[[ $writer != Primary ]] || standby=Replica
output "$writer"
output "$standby"
```

`Primary`와 `Replica`는 스택 출력 이름입니다. 그날 실제 쓰기 역할은 Monitor와 DB 상태를 함께 확인합니다. 다른 관리자 실행과 충돌하지 않도록 기존 롤아웃 락을 사용합니다. 아래 명령은 **팀 승인 이후** 단계별로 실행합니다.

```bash
# 이름을 확인해 설정합니다. 기존 락이 있으면 중단합니다.
lock="/$stack/app-rollout"
change_id='<승인된 변경 ID>'
lock_value="schema-change $change_id $(date -u +%Y%m%dT%H%M%SZ)"
aws_wlp ssm put-parameter --name "$lock" --type String \
  --value "$lock_value" --no-overwrite
bash prd/verify.sh backup
# 백업 키를 기록하고 동일 버전 덤프의 별도 DB 복원과 검증 결과를 확인합니다.
bash prd/verify.sh restore '<기록한 백업 키>' wlp_restore_change_gate
bash prd/db-ops.sh status
test "$(bash prd/verify.sh writer)" = "$writer"
```

관리자는 위에서 확인한 인스턴스에 SSM Session Manager로 접속합니다. 팀 승인 SQL만 승인된 전송 경로로 루트 전용 디렉터리에 놓고 해시를 대조합니다. SSM 명령 이력에 남을 수 있는 민감한 데이터·인증 정보는 명령 인자 또는 SQL 파일에 넣지 않습니다. 스키마 SQL 해시와 변경 ID를 작업 기록에 남기고 적용 전 검증 SQL을 먼저 실행합니다. 실행 역할은 준비된 전용 마이그레이션 역할이 있으면 그 역할을 사용합니다. 초기 구축의 기존 로컬 관리자 경로는 컨테이너 내부 PostgreSQL OS 사용자와 Unix socket으로 접속하므로 PRD 비밀번호를 읽거나 공유할 필요가 없습니다. 해당 경로를 사용할 수 없으면 승인된 관리자 인증 절차를 사용합니다.

```bash
# 확인한 현재 writer의 SSM 셸, root 전용 스테이징 위치에서 실행
set -euo pipefail
sql_file='<확인한 SQL 파일의 절대 경로>'
expected_sha='<팀 승인 SHA-256>'
printf '%s  %s\n' "$expected_sha" "$sql_file" | sha256sum -c -
sudo docker exec -u postgres wlp-postgres /usr/local/bin/wlp-ha backup-writer
{
  cat <<'SQL'
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
SELECT pg_advisory_xact_lock(hashtextextended('wlp:schema-change',0));
DO $check$
BEGIN
    IF pg_is_in_recovery() OR current_setting('transaction_read_only') <> 'off' THEN
        RAISE EXCEPTION 'Current database is not writable';
    END IF;
END;
$check$;
SQL
  cat -- "$sql_file"
  printf '\n'
} | sudo docker exec -i -u postgres wlp-postgres psql -X -U postgres -d wlp \
      -v ON_ERROR_STOP=1 --single-transaction -f -
```

잠금·시간 값은 예시이며 DEV에서 확인한 변경에 맞춰 승인합니다. SQL 파일은 독립적인 `BEGIN/COMMIT`, psql 메타 명령, 외부 시스템 호출이 없는 일반 트랜잭션 DDL로 리뷰합니다. 위 SSM 배포 락은 사람·Jenkins 롤아웃과 계획 전환을 막고 PostgreSQL advisory lock은 같은 규칙을 따르는 DB 작업을 직렬화합니다. 자동 장애 전환은 별개입니다. 역할 변화나 연결 종료로 결과가 모호하면 새 writer의 카탈로그, 서버 로그, 변경 기록을 대조할 때까지 재실행하지 않습니다.

**한 번 적용 기준** · 변경 ID와 SHA가 작업 기록에서 승인·미적용 상태인지 확인한 뒤 실행합니다. 적용 성공은 사후 검증과 복제 확인까지 완료한 뒤 기록합니다. 현재 자동 마이그레이션 원장을 가정하지 않습니다. 운영자가 같은 SQL을 다시 실행하면 잠금만으로 재실행을 방지할 수 없으므로 사전·사후 검증으로 판별합니다. DB 안에서 정확한 중복 차단이 필요하면 팀이 승인한 변경 원장 및 동일 트랜잭션 기록을 후속으로 도입합니다.

## 4. 복제 확인과 실패 처리

```bash
# 동일 Primary/타임라인에서 커밋 이후 WAL 위치를 기록합니다.
commit_lsn=$(shell_on "$writer" \
  'docker exec -u postgres wlp-postgres psql -XAt -U postgres -d wlp -c "SELECT pg_current_wal_lsn()"')
[[ $commit_lsn =~ ^[0-9A-F]+/[0-9A-F]+$ ]] &&
  shell_on "$standby" "docker exec -u postgres wlp-postgres psql -XAt -U postgres -d wlp -c \"SELECT pg_is_in_recovery(), pg_last_wal_replay_lsn() >= '$commit_lsn'::pg_lsn\""
```

Standby에서 `t|t`이고 같은 읽기 전용 카탈로그 검증 결과를 확인합니다. 같은 타임라인인지 불명확하면 Monitor 역할과 복제를 먼저 확인하고, 현재 writer 기준으로 사후 검증을 다시 수행합니다. 검증이 끝난 뒤 작업자가 자신이 만든 락만 해제합니다. 적용·복제 상태가 불명확하면 락을 유지합니다.

```bash
# 사후 승인과 작업 기록 업데이트 뒤, 원격 락 값이 자신의 작업과 일치할 때만 해제합니다.
test "$(aws_wlp ssm get-parameter --name "$lock" --query Parameter.Value --output text)" = "$lock_value" &&
  aws_wlp ssm delete-parameter --name "$lock"
```

- 커밋 전 실패는 psql 종료와 트랜잭션 롤백을 확인하고, 사전 상태 및 실패 원인을 기록합니다.
- 이미 커밋됐다면 신규 WAS 배포와 필요 시 쓰기를 중단합니다. 팀 승인된 보정 SQL을 우선 검토합니다. 복원이 필요하면 격리 DB에서 먼저 확인한 뒤 데이터 손실 범위와 서비스 전환을 별도 승인합니다. 실제 PRD DB를 덮어쓰거나 새 WAL을 폐기하는 명령을 자동 실행하지 않습니다.
- 논리 백업은 덤프 이후 변경을 보존하지 않습니다. 신규 쓰기가 있다면 복원 전 누락분 정합성과 RPO를 확인합니다. 복제만으로 변경 오류를 되돌릴 수 없습니다.

### 분석 세션과 모의 실행 확인값

- `analysis_session`은 분석 중 JSONB를 보관하는 일반 PostgreSQL 테이블입니다. `execution_check`는 일회성 모의 실행 확인값을 보관합니다. 만료·삭제·동시 실행 및 중복 실행 방지는 백엔드가 처리하며, 최종 적용안·승인·모의 실행 증빙은 영구 보관합니다.
- 전달된 DEV·PRD 덤프 명령에는 두 테이블의 행을 빼는 옵션이 없습니다. 테이블이 존재하면 덤프에 행이 포함됩니다. PRD 템플릿에서 `postgres/` 객체 만료는 30일이며 적용된 S3 정책은 운영에서 확인합니다. 두 테이블의 데이터만 덤프에서 제외하는 안과 복원 후 만료·중복 처리 정책은 팀 합의 대기입니다.
- WAS 교체와 DB 승격을 각각 검증합니다. 교체 전 승인된 합성 세션과 실행 확인값을 만든 뒤, 전환 후 유효 세션의 재개, 만료된 세션·확인값의 거부, 확인값 재사용 차단, 적용안·승인·모의 실행 기록 보존을 확인합니다. 복원 검증도 새 격리 DB에서 같은 계약으로 수행합니다.

## 5. WAS 배포 순서와 도구 선택

1. 기존 WAS가 계속 동작하는 추가형 변경을 적용하고 Standby 복제를 확인합니다.
2. 승인된 Digest를 기존 롤아웃으로 첫 WAS에 배포합니다. Hibernate validate·DB Health와 승인된 읽기 API가 정상이면 두 번째 WAS를 교체합니다.
3. 실패 시 이전 Digest가 확장된 스키마에서도 동작하는지 검증하고 기존 롤백을 사용합니다. 삭제·이름 변경·타입 축소는 두 WAS와 롤백 대상에서 해당 구조가 필요 없어진 뒤 별도 작업 창에서 처리합니다. 호환성이 없으면 사전 승인된 중단 배포가 필요합니다.

| 방식 | 판단 |
|---|---|
| 관리자 승인 SQL | 발표 전 채택. 승인 SHA/체크섬·백업·순서·증빙이 핵심이며 수동 재실행 통제가 필요합니다. |
| Flyway | 버전 이력과 체크섬 보장이 필요해지고 변경이 빈번해지면 재검토합니다. 기존 DB의 baseline, 복구·권한·CI 설계와 팀 결정이 선행돼야 합니다. |
| Jenkins Migration Job | 발표 전 보류. 초기 DDL은 소수 관리자가 1회 적용합니다. 후속 도입 시 전용 권한, 관리자 승인, 환경과 락, 변경 원장, 별도 실패·복원이 필요합니다. 앱 기동 시 자동 실행은 팀 합의 후 검토합니다. |
