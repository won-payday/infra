# WLP 성능·HA 검증 실행 가이드

검증 가이드와 k6 스크립트는 HA 운영 번들과 별도로 사용합니다. PRD의 현재 WEB 응답은 Placeholder입니다. 실제 서비스는 배포 승인 및 팀 승인 DDL·Hibernate validate 통과 뒤 검증합니다. 금융 데이터, 유료 AI, 외부 결제·금융 API를 호출하는 경로는 시험 대상에서 제외합니다.

12월 1일 초기 장애 시험과 12월 2일 STEP 113 HTTPS 확인은 [실제 검증 결과](validation-results.md)에 기록했습니다.

## PRD 외부 접속 점검

기본 주소는 `https://wonpayday.site`입니다. `https://www.wonpayday.site`도 별도로 접속해 `/`와 `/healthz`의 200 응답을 확인합니다. HTTP 접속은 두 호스트에서 각각 301과 `https://wonpayday.site:443/` 이동을 확인할 때 사용합니다. ALB에서 WEB A/B 타깃의 Health를 확인하고, 실제 앱 배포 후에는 승인된 읽기 API를 별도로 검증합니다.

## 1. k6 실행

교육장 DEV는 Gateway 주소를 사용합니다. PRD의 `BASE_URL`은 스택의 HTTPS `ServiceUrl`인 `https://wonpayday.site`입니다. k6가 리다이렉트를 따라가지 않으므로 PRD 테스트에는 HTTPS 주소를 직접 지정합니다. 부하 발생기는 가능하면 WEB/WAS/DB를 호스팅하는 머신과 분리합니다. Windows에서는 k6 실행 파일을 설치한 후 Git Bash에서 실행할 수 있습니다. [k6 설치](https://grafana.com/docs/k6/latest/set-up/install-k6/)

| PROFILE | 요청률 | 용도 |
|---|---|---|
| `smoke` | 1회/초, 30초 | 경로·응답·실행환경 확인 |
| `load` | 3회/초, 3분 | 짧은 기준선 |
| `stress` | 1에서 3 → 5 → 10회/초, 총 3분 30초 | 단계별 지연과 오류 확인. 별도 승인과 `RUN_STRESS=YES` 필요 |
| `failover` | 1회/초, 10분 | 관리자 장애 조작 전후에 관측 유지. 오류가 발생해도 관측 지속 |

기본 WEB t3.micro, WAS·DB t3.small 기준의 보수적인 **투입 목표**입니다. 용량이나 측정 결과로 인용하지 않습니다. 한 번에 한 프로필만 실행하고, 기준선과 T3 CPU 크레딧을 확인한 뒤 다음 단계로 진행합니다. 오류율이 load 1% 또는 stress 5% 이상이면 초기 30초 이후 중단될 수 있습니다. 연속 오류, CPU 크레딧 고갈 또는 모니터링 이상은 관리자가 즉시 중단합니다. 발전된 경로로 바꿀 때도 합의한 예산과 작업 창을 확인합니다.

```bash
# 저장소 루트에서 실행합니다.
mkdir -p evidence
# PRD 검증은 승인된 작업 창에서 실행합니다. DEV는 Gateway 주소로 바꿉니다.
export BASE_URL='https://wonpayday.site'
PROFILE=smoke TARGET=placeholder k6 run --summary-export evidence/smoke-placeholder.json tests/k6/wlp.js
PROFILE=load TARGET=placeholder k6 run --summary-export evidence/load-placeholder.json tests/k6/wlp.js
# 별도 승인 뒤 아래 한 줄만 실행합니다.
RUN_STRESS=YES PROFILE=stress TARGET=web k6 run --summary-export evidence/stress-web.json tests/k6/wlp.js
```

- `TARGET=web`은 루트 응답을 확인합니다. `TARGET=placeholder`는 `/api/health`의 WAS Placeholder JSON을 확인합니다. 실제 서비스 수치를 Placeholder 결과에서 추정하지 않습니다.
- `TARGET=service`는 팀이 지정한 부작용 없는 GET 경로만 사용합니다. 사용자가 `SERVICE_PATH`와 `SERVICE_READ_ONLY=YES`를 제공해야 합니다. 로그인 정보, 토큰, 실제 금융 데이터를 전달하지 않습니다. 서비스 모드의 HTTP 2xx는 HTTP 응답 성공으로 해석하고, 내용·DB 정합성은 별도 확인합니다.
- 장애 시 한 실행은 한 경로만 측정합니다. 서비스 경로가 준비되지 않았으면 Placeholder로 WEB/WAS 장애 영향은 볼 수 있습니다. **DB 장애 중 실제 사용자 영향을 측정하려면 DB 읽기를 하는 승인된 경로가 필요합니다.** 해당 경로가 없으면 사용자 영향은 미측정으로 남기고 WAS별 DB Health를 사용합니다.

```bash
# 팀 승인 DB 읽기 경로가 있을 때. 아래 변수에 실제 경로를 넣어 별도 터미널에서 실행합니다.
export SERVICE_PATH='<팀 승인 /api/ 읽기 경로>'
PROFILE=failover TARGET=service SERVICE_READ_ONLY=YES k6 run \
  --out json=evidence/db-failover-series.json \
  --summary-export evidence/db-failover-summary.json tests/k6/wlp.js
# WEB 또는 Placeholder 관측은 TARGET을 web 또는 placeholder로 바꿉니다.
```

한 iteration당 GET 한 건입니다. `http_reqs`의 초당 시도 건수를 전체 TPS, `wlp_successful_requests`의 초당 건수를 성공 TPS로 기록합니다. 애플리케이션 전체 업무 처리량으로 환산하지 않습니다. `wlp_elapsed_ms` p50/p95/p99는 요청을 시작해 결과를 처리할 때까지의 시간입니다. `wlp_request_error`는 상태·네트워크·Placeholder 내용 오류를 포함합니다. `dropped_iterations`는 생성기가 예정 시각에 시작하지 못한 요청이므로 서버 오류와 별도로 기록합니다. k6의 JSON 시계열에는 요청 결과 관측 시각이 남습니다. 1Hz 샘플 사이의 짧은 장애는 관측에서 빠질 수 있고, Smoke의 작은 표본에서 p99는 참고값입니다.

```bash
# 장애 타임라인용 요청별 UTC와 성공/실패. 전체 구간을 보존합니다.
python3 - evidence/db-failover-series.json > evidence/db-api-timeline.tsv <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as samples:
    for line in samples:
        row = json.loads(line)
        if row["type"] == "Point" and row["metric"] == "wlp_request_error":
            point = row["data"]
            print(point["time"], "failed" if point["value"] else "ok", sep="\t")
PY
```

## 2. 공통 사전 확인과 수동 승인

아래 AWS 블록은 **최신 HA 번들을 푼 디렉터리**에서 관리자만 실행합니다. 현재 작업 창, 대상 계정·스택·노드, 직전 정상 Digest, 복구 담당자, 중단 기준을 확인합니다. 한 번에 한 가지 장애만 검증합니다. DB 테스트 시 WEB B Monitor를 유지하고, 부하 검증에 사용할 테스트 데이터와 외부 API 비활성 상태를 확인합니다. 모든 터미널은 시각을 동기화합니다.

```bash
source prd/aws-common.sh
aws_wlp sts get-caller-identity
bash prd/deploy.sh status
bash prd/db-ops.sh status
# 초기에는 bootstrap, 실제 아티팩트 4대가 준비된 상태에서는 ready를 사용합니다.
# Windows Git Bash는 troubleshooting.md의 curl 출력 경로 호환성을 확인합니다.
bash prd/verify.sh bootstrap
utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }
approve() {
  local typed
  printf '관리자 승인 후 다음 문구를 입력: %s\n' "$1" >&2
  IFS= read -r typed </dev/tty && [[ $typed == "$1" ]]
}
```

`approve` 성공에 연결된 블록만 장애 조작을 수행합니다. 읽기 전용 관측 터미널과 장애 조작 터미널을 구분합니다. 표·로그에는 UTC, 명령 요청 시각, EC2/SSM 이벤트 시각, 첫 관측 시각을 각각 기록합니다. 중단 기준에 도달하면 해당 시나리오의 복구 명령을 먼저 수행합니다.

### WEB A 단일 노드 장애

- **사전 조건** 두 WEB 대상이 정상이고 WEB B의 Monitor가 정상입니다. `PROFILE=failover TARGET=web`을 시작합니다.
- **실행**

```bash
web_a=$(output WebA)
tg=$(output WebTargetGroup)
aws_wlp elbv2 describe-target-health --target-group-arn "$tg" --output table
approve "STOP WEB-A $web_a" && {
  utc
  aws_wlp ec2 stop-instances --instance-ids "$web_a"
}
# 별도 터미널에서 반복 관측
aws_wlp elbv2 describe-target-health --target-group-arn "$tg" --output table
```

- **기대 및 성공 기준** ALB에서 WEB A가 트래픽 대상에서 제외되고 WEB B가 정상 요청을 계속 처리합니다. 제외 전 과도기의 HTTP 오류와 ALB 감지 시간, 최소 HealthyHostCount, 외부 p95·오류율을 기록합니다. WEB B의 Monitor가 정상이어야 합니다.
- **복구**

```bash
approve "START WEB-A $web_a" && aws_wlp ec2 start-instances --instance-ids "$web_a"
aws_wlp ec2 wait instance-status-ok --instance-ids "$web_a"
aws_wlp elbv2 wait target-in-service --target-group-arn "$tg" --targets "Id=$web_a"
```

### WAS A 단일 노드 장애

- **사전 조건** WAS 두 대의 내부 Probe가 정상입니다. 승인된 서비스 읽기 또는 Placeholder WAS 경로로 발신합니다. PRD Nginx upstream은 passive failure 감지를 사용합니다. AWS ALB의 HealthyHostCount는 WEB 대상 지표입니다.
- **실행**

```bash
shell_on WasA 'bash /opt/wlp/prd/replace-app.sh probe'
shell_on WasB 'bash /opt/wlp/prd/replace-app.sh probe'
approve "STOP WAS-A $(output WasA)" && {
  utc
  shell_on WasA 'docker stop wlp-was'
}
```

- **기대 및 성공 기준** WAS B의 내부 Probe가 성공하고 외부 API 요청이 회복됩니다. 과도기 502/503/504와 실패 요청 수, 첫 안정 응답, WAS B의 지연과 CPU를 기록합니다. 서비스 상태를 변경하는 요청의 재시도 성공률로 확대 해석하지 않습니다.
- **복구** 아래 명령과 `verify.sh bootstrap` 또는 `ready`로 확인합니다.

```bash
approve "START WAS-A $(output WasA)" && shell_on WasA 'docker start wlp-was'
shell_on WasA 'bash /opt/wlp/prd/replace-app.sh probe'
```

### DB Primary 장애, 자동 승격과 구 Primary 재합류

- **사전 조건** 두 DB가 streaming 중이고 WEB B Monitor가 정상입니다. 실제 DB 읽기 부하와 WAS별 직접 Probe를 먼저 시작합니다. DB 역할은 출력의 이름이 아니라 Monitor로 조회합니다. 이 실험은 EC2 중지 후 자동 승격 확인입니다. `db-ops.sh switchover CONFIRM-DB-SWITCH`는 별도의 계획 전환입니다.
- **실행과 관측**

```bash
writer=$(bash prd/verify.sh writer)
standby=Primary
[[ $writer != Primary ]] || standby=Replica
old_id=$(output "$writer")
new_id=$(output "$standby")
printf '%s writer=%s standby=%s\n' "$(utc)" "$old_id" "$new_id"
approve "STOP DB-WRITER $old_id" && {
  utc
  aws_wlp ec2 stop-instances --instance-ids "$old_id"
}
# 역할과 명령 지연을 포함해 타임스탬프를 기록하고, 준비될 때까지 관측합니다.
utc
bash prd/db-ops.sh status
bash prd/verify.sh writer
shell_on WebB 'docker exec -u postgres wlp-db-monitor pg_autoctl show events --pgdata /state/pgdata --count 20 --json'
shell_on "$standby" 'docker exec -u postgres wlp-postgres psql -U postgres -d wlp -AtX -v ON_ERROR_STOP=1 -c "select pg_is_in_recovery(), current_setting('\''transaction_read_only'\'');"'
# 두 WAS에서 개별 관측. 각기 다른 터미널이면 같은 샘플 주기로 기록하기 쉽습니다.
utc
shell_on WasA 'bash /opt/wlp/prd/replace-app.sh probe'
utc
shell_on WasB 'bash /opt/wlp/prd/replace-app.sh probe'
```

직접 Probe는 장애 전부터 별도 터미널에서 WAS마다 반복합니다. 명령 시작과 응답 시각을 기록하면 첫 회복 관측의 불확실성을 남길 수 있습니다. 아래의 `WasA`를 다른 터미널에서는 `WasB`로 바꿉니다.

```bash
for attempt in {1..24}; do
  printf '%s start WasA\n' "$(utc)"
  if shell_on WasA 'bash /opt/wlp/prd/replace-app.sh probe'; then
    printf '%s ok WasA\n' "$(utc)"
  else
    printf '%s failed WasA\n' "$(utc)"
  fi
  sleep 5
done
```

- **기대 및 성공 기준** 기존 리더 EC2가 격리된 상태에서 다른 DB만 Monitor의 writer로 보이고 PostgreSQL이 `f|off`를 반환합니다. 실제 WAS 두 대의 JDBC Health가 UP으로 복구되고 승인된 읽기 경로가 안정화됩니다. RTO/RPO는 팀이 사전에 승인한 목표와 비교합니다.
- **구 Primary 복구 및 성공 기준** 새 Primary가 안정된 뒤 아래 명령을 실행합니다. 구 노드가 recovery와 streaming으로 복귀하고, 두 노드에서 전환 이후 테스트 마커가 일치합니다. 이전 Primary를 별도로 강제 승격하지 않습니다.

```bash
approve "REJOIN OLD DB $old_id" && aws_wlp ec2 start-instances --instance-ids "$old_id"
aws_wlp ec2 wait instance-status-ok --instance-ids "$old_id"
bash prd/db-ops.sh status
shell_on "$writer" 'docker exec -u postgres wlp-postgres psql -U postgres -d postgres -AtX -v ON_ERROR_STOP=1 -c "select pg_is_in_recovery(); select status from pg_stat_wal_receiver;"'
bash prd/verify.sh ready  # Placeholder면 bootstrap
```

#### 시간과 RPO 산출 방법

| 측정 | 기준 |
|---|---|
| t0 장애 시작 | 중지 요청 UTC와 EC2 이벤트 UTC 모두 저장합니다. 실제 DB 연결 단절을 직접 포착했다면 그 시각을 t0으로 씁니다. 요청 시각만 있으면 추정 기준임을 기록합니다. |
| 장애 감지 | t0부터 Monitor가 구 Primary의 이상을 처음 보고하거나 이벤트 로그에서 해당 전이를 확인할 때까지입니다. 클라이언트 첫 실패 시각도 따로 기록합니다. |
| 체감 서비스 중단 | k6 최초 실패부터 안정 복구 연속 성공 구간의 첫 성공까지입니다. 관측 실패가 없으면 `1Hz에서 실패 미관측`으로 기록합니다. 드롭된 iteration은 누락으로 표시합니다. |
| RTO | t0부터 새 Primary가 쓰기 가능하고 승인된 API 또는 WAS 검증이 안정 상태에 도달할 때까지입니다. 예를 들어 1Hz에서 연속 5건 성공을 안정 상태로 사전 합의할 수 있습니다. 실서비스 경로가 없으면 서비스 RTO 대신 인프라·JDBC 관측 시각을 기록합니다. |
| JDBC 재연결 | 새 Primary 쓰기 가능 확인 시각에서 각 실제 WAS의 DB Health가 다시 UP으로 확인된 시각까지입니다. SSM 왕복과 Probe 간격을 기록합니다. 이는 WAS의 JDBC 회복 관측치입니다. JDBC 드라이버의 핸드셰이크만 직접 분리 측정한 값은 아닙니다. |
| RPO·정합성 | 장애 전 별도 클라이언트에 기록된 커밋 승인 ID 집합을 새 Primary의 행과 비교합니다. 누락 수, 마지막 연속 보존 승인 시각, 마지막 승인 시각의 차이를 기록합니다. 승인 누락이 없으면 시험 범위에서 누락 미관측으로 기록합니다. 쓰기 표본이 없으면 RPO는 미측정입니다. |

**합성 쓰기 표본이 필요한 경우** 별도로 승인한 테스트 DB에서만 아래 방식으로 진행합니다. 실제 업무 데이터와 DB에는 실행하지 않습니다. `wlp_ha_probe` 같은 전용 테스트 DB를 관리자가 미리 준비하고, 호스트는 Monitor로 확인한 현재 Primary를 선택합니다. psql 클라이언트는 autocommit을 유지하고 서버 바깥의 운영자 터미널에서 결과와 확인 시각을 저장합니다. EC2 콘솔/SSM에 접속한 경우 세션이 끊기기 전 외부에 저장된 행만 승인 표본으로 인정합니다.

```bash
# Primary의 운영자 SSM 셸에서 실행. DB 생성·합성 쓰기는 별도의 관리자 승인 대상입니다.
sudo docker exec -it -u postgres wlp-postgres psql -X -v ON_ERROR_STOP=1 -U postgres -d wlp_ha_probe
```

```sql
CREATE TABLE IF NOT EXISTS failover_marker (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id text NOT NULL,
    payload text NOT NULL,
    written_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
INSERT INTO failover_marker(run_id, payload)
VALUES ('approved_run_01', md5(clock_timestamp()::text))
RETURNING id, run_id, payload, written_at;
\watch 1
```

승격 후 새 리더에서 같은 `run_id`의 행을 `SELECT id,payload,written_at FROM failover_marker WHERE run_id='approved_run_01' ORDER BY id;`로 조회합니다. 재합류 후 Standby에서 동일 조회를 반복합니다. 승인된 ID와 payload를 비교하고, 응답이 유실돼 커밋 여부가 미확정인 행과 단순 시퀀스 공백을 데이터 손실로 집계하지 않습니다.

### 현재 Primary S3 백업과 별도 DB 복원

- **사전 조건** Monitor가 단일 Primary를 확인하고, 복원 대상 DB 이름이 미사용 상태입니다. 자동 타이머 검증은 기존 스케줄 로그를 활용합니다.
- **실행 및 복구** 백업·복원은 운영 데이터 정책에 따라 별도 승인합니다. 기존 `verify.sh`를 사용합니다.

```bash
approve 'BACKUP CURRENT WRITER' && bash prd/verify.sh backup
restore_db="wlp_restore_$(date -u +%Y%m%d%H%M%S)"
backup_key='<backup 출력의 postgres/...dump 키>'
approve "RESTORE ISOLATED $restore_db" && bash prd/verify.sh restore "$backup_key" "$restore_db"
aws_wlp s3api head-object --bucket "$(output BackupBucketName)" --key "$backup_key" \
  --query '{Bytes:ContentLength,LastModified:LastModified}' --output table
[[ $restore_db =~ ^wlp_restore_[a-z0-9_]{1,40}$ ]] &&
  shell_on "$(bash prd/verify.sh writer)" \
    "docker exec -u postgres wlp-postgres psql -U postgres -d '$restore_db' -AtX -v ON_ERROR_STOP=1 -c \"SELECT '[1,2,3]'::vector;\""
```

- **기대 및 성공 기준** S3 객체 키·시간·크기와 복원 종료 상태를 저장합니다. 승인된 합성 데이터의 행 개수·checksum, pgvector 확장 확인 결과를 기록합니다. 운영 DB 연결 대상은 그대로 유지합니다. 증빙 보존이 끝난 뒤 해당 격리 DB만 관리자 승인 후 정리하고 S3는 기존 보존 정책을 따릅니다.

### 실패한 배포와 이전 Digest 자동 롤백

- **사전 조건** 두 노드의 현재 Digest와 정상 Health를 기록합니다. 별도 실험 창에서 의도한 실패가 **Pull 이후 후보 Health 단계**에서 발생하는 승인된 합성 테스트 이미지를 사용합니다. 잘못된 Digest나 Pull 오류는 교체 전 방어 검증으로만 기록합니다. 실패 이미지로 외부 API를 호출하거나 DB 마이그레이션을 실행하지 않습니다.
- **실행**

```bash
shell_on WasA 'bash /opt/wlp/prd/replace-app.sh status'
shell_on WasB 'bash /opt/wlp/prd/replace-app.sh status'
test_digest='<승인된 registry 전체 Digest>'
approve 'ROLLBACK REHEARSAL WAS' && bash prd/rollout.sh was "$test_digest"
shell_on WasA 'bash /opt/wlp/prd/replace-app.sh status'
shell_on WasB 'bash /opt/wlp/prd/replace-app.sh status'
bash prd/verify.sh ready
aws_wlp ssm describe-parameters --parameter-filters "Key=Name,Option=Equals,Values=/$stack/app-rollout" \
  --query 'Parameters[].Name' --output text
```

- **기대 및 성공 기준** 후보는 Health 실패로 배포 실패를 반환하고, 교체됐던 노드는 사전 Digest로 돌아갑니다. WEB 연습은 `web` 및 `WebA/WebB`를 쓰고 ALB 정상 대상 수를 추가 검증합니다. 실패 감지와 복구 시간, 외부 오류 수, 대기 상태를 기록합니다.
- **원상복구** 두 노드 Health와 이전 Digest, pending 및 배포 락 상태를 확인합니다. 상태가 불명확하면 기존 락을 보존하고 해당 노드의 SSM·컨테이너 출력을 먼저 확인합니다. 관리자 승인 후 대상 노드의 기존 `replace-app.sh recover` 절차를 사용하고, 양쪽 정상 확인 전 릴리스를 재시도하지 않습니다.

## 3. 기존 모니터링 활용

DEV Prometheus는 기존 `job="was"`의 `was:8080/actuator/prometheus`를 사용합니다. Grafana의 기존 Prometheus 데이터 소스에서 검증용 패널 또는 Explore로 확인합니다. 아래 지표는 실제 노출 여부를 먼저 확인합니다. 템플릿은 신규 Exporter나 Dashboard 설치를 요구하지 않습니다.

```promql
up{job="was"}
wlp_placeholder_up{job="was"}
sum(rate(http_server_requests_seconds_count{job="was"}[1m]))
sum(rate(http_server_requests_seconds_count{job="was",status=~"5.."}[1m]))
histogram_quantile(0.95, sum by (le) (rate(http_server_requests_seconds_bucket{job="was"}[5m])))
```

`http_server_requests_seconds_bucket`이 없으면 백엔드 히스토그램 지연은 미수집으로 표시하고, 외부 p50/p95/p99는 k6에서 봅니다. PRD 사설 EC2를 DEV Prometheus에서 직접 읽는 경로는 이 실험의 전제가 아닙니다. AWS 콘솔 기본 지표와 읽기 전용 SSM을 사용합니다.

| 범위 | 관측 지표·출처 |
|---|---|
| WEB/ALB | `HealthyHostCount`, `UnHealthyHostCount`, `RequestCount`, `HTTPCode_ELB_5XX_Count`, `HTTPCode_Target_5XX_Count`, `TargetResponseTime`(p95), 대상 Health 상태·사유 |
| WAS | EC2 `CPUUtilization`, `CPUCreditBalance`, `StatusCheckFailed`, 각 노드 내부 Actuator DB Health, 외부 API 지연·오류 |
| DB | Monitor 상태 및 이벤트, `pg_is_in_recovery()`, `transaction_read_only`, `pg_stat_replication`의 state/replay_lsn, `pg_stat_wal_receiver` 상태, 필요 시 EBS 읽기·쓰기 추세, S3 백업과 복원 로그 |
| 재합류·롤백 | Monitor 단일 writer와 streaming 재개, 노드별 Digest와 pending 상태, Jenkins 결과·릴리스 락 |

CloudWatch 기본 수집 주기는 수초 장애 판정에 부족합니다. 감지·복구 시각은 k6와 Monitor 또는 SSM에서 얻고, CloudWatch는 추세와 교차 증빙에 사용합니다. Monitor가 있는 2c 전체 장애에서는 자동 승격을 보장할 수 없고, 2a의 단일 NAT 장애는 Docker Hub·외부 API·공개 SSM 연결에 영향을 줄 수 있습니다. 해당 경계는 실험 결과와 별도로 기록합니다.

## 4. 발표와 증빙

[검증 결과 기록 양식](results-template.md)에 실제 측정값을 입력합니다. 동일한 SHA·프로필·실행 위치·샘플 간격으로 반복한 실행만 전후 수치를 직접 비교합니다. k6 원시 파일, 그래프 캡처, Monitor 및 SSM 로그, 배포 Digest, 복원 비교를 증빙으로 남깁니다. 발표용 사본에서 계정 ID, IP·호스트 식별자, 비밀값, 업무 데이터는 제거합니다.
