# AWS PRD 실제 검증 결과

## STEP 113 PRD HTTPS 전환

**2026-12-02 운영자 검증** · 서울 리전 기존 스택에서 ALB TLS를 활성화했습니다. 내부 ALB → WEB → WAS는 HTTP입니다. 이 시점의 WEB 응답은 `WLP WEB placeholder`입니다.

| 항목 | 결과 |
|---|---|
| DNS·ACM | Google·Cloudflare에서 Route 53 네임서버와 두 ACM 검증 CNAME 조회 정상. ACM `ISSUED`, `www` A 레코드 공개 조회 정상, Route 53 변경 `INSYNC` |
| CloudFormation | 기존 `https-plan`·`https-apply` 사용. `AlbHttps`·`Https`·`Dns` 추가, `Http` 수정(`Replacement=False`). EC2·EBS·ALB·Target Group 교체 없이 `UPDATE_COMPLETE` |
| 루트·`www` HTTPS | 두 호스트의 `/`와 `/healthz` 모두 HTTP 200. WEB A/B 타깃 모두 `healthy` |
| 루트·`www` HTTP | 두 호스트 모두 `301` → `https://wonpayday.site:443/` |

실제 애플리케이션 PRD 배포, WEB/WAS API 통신, 업무 데이터 복원과 k6 부하는 미검증입니다. [DNS 관리와 적용 절차](aws.md#dns-관리) · [외부 점검 및 k6 절차](validation-guide.md)

## 2026-12-01 초기 HTTP 검증

**기준** · 2026-12-01 02:12 KST. 운영자가 Windows Git Bash와 AWS CLI에서 교육센터 IAM 사용자 프로필로 실행한 기록입니다. 스택은 초기 HTTP, WEB/WAS는 Placeholder, Spring AI는 비활성 상태였습니다. 명령 블록은 실제 수행 흐름을 재구성한 발췌이며, 계정·인스턴스 ID·ARN·백업 키는 변수로 가렸습니다.

| 시나리오 | 실제 결과 |
|---|---|
| 구축과 정상 경로 | CloudFormation `CREATE_COMPLETE`, 리소스 83개, EC2 6대·SSM 연결 확인. ALB 타깃 정상, Gateway 세 경로 HTTP 200, PostgreSQL·pgvector·복제 확인 |
| WEB A EC2 중지·복구 | 첫 WEB HTTP 504, 첫 API HTTP 200. 이후 WEB/API 각 10/10 성공, 복구 뒤 두 타깃 healthy |
| WAS A EC2 중지·복구 | Placeholder API 10/10 HTTP 200. 2초 이상 지연 4건. 재시작 후 bootstrap 통과 |
| DB Primary 중지·재합류 | DB B 자동 승격, DB A가 Secondary로 재합류. 장애 명령부터 승격 확인 후 기록까지 87초 |
| S3 백업·복원 | 새 Primary에서 백업 성공. 별도 DB 복원과 pgvector 조회 성공, 테스트 DB 정리 완료 |
| 전체 종료·재시작 | 6대 순차 종료와 재시작 확인. DB 역할과 timeline 유지, ALB 정상 및 최종 `EXIT_CODE=0` |

## 1. 초기 구축과 동작 확인

**기대 결과** · 검토한 변경 세트가 실행되고, 스택 생성 후 EC2·SSM과 각 서비스의 초기 준비를 확인할 수 있어야 합니다.

```bash
bash prd/deploy.sh prepare
bash prd/deploy.sh registry "$REGISTRY_USER"
bash prd/deploy.sh plan
aws cloudformation describe-change-set --change-set-name "$WLP_CHANGE_SET"
aws cloudformation execute-change-set --change-set-name "$WLP_CHANGE_SET"
aws cloudformation wait stack-create-complete --stack-name "$WLP_STACK_NAME"
```

운영자는 `deploy`로 변경 세트를 새로 생성하는 대신, 검토한 ARN을 직접 실행했습니다. `describe-stacks`, `describe-instances`, `describe-instance-information`으로 스택과 EC2·SSM을 확인했습니다.

```bash
bash prd/verify.sh bootstrap
echo "EXIT_CODE=$?"
bash prd/db-ops.sh status
bash prd/verify.sh writer
curl -i --max-time 15 "$SERVICE_URL/healthz"
curl -i --max-time 15 "$SERVICE_URL/"
curl -i --max-time 15 "$SERVICE_URL/api/health"
```

세 경로 모두 HTTP 200, pgvector 조회 `[1,2,3]`, DB A Primary와 DB B Secondary 및 streaming을 확인했습니다. 첫 통합 검사는 curl 23으로 실패했습니다. Windows 출력 경로를 고친 뒤 장애 및 재시작 검증에서 재실행해 통과했습니다. [진단과 해결](troubleshooting.md)

## 2. WEB A 단일 장애

**사전 조건과 기대 결과** · 두 WEB 타깃이 정상이며 A를 중지하면 B가 계속 요청을 받습니다. A 재가동 후 두 타깃이 다시 정상이어야 합니다.

```bash
aws ec2 stop-instances --instance-ids "$WEB_A"
aws ec2 wait instance-stopped --instance-ids "$WEB_A"
aws elbv2 describe-target-health --target-group-arn "$WEB_TG" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]' --output table
for i in {1..10}; do
    echo "===== Test $i | $(date '+%H:%M:%S') ====="
    curl -sS --max-time 15 -o NUL -w 'WEB: %{http_code}\n' "$SERVICE_URL/"
    curl -sS --max-time 15 -o NUL -w 'API: %{http_code}\n' "$SERVICE_URL/api/health"
    sleep 1
done
```

**관측** · WEB A는 `unused / Target.InvalidState`, WEB B는 `healthy`였습니다. 반복에 앞선 첫 WEB 요청은 HTTP 504, 첫 API 요청은 HTTP 200이었습니다. 01:32:56~01:33:09 KST 반복에서는 WEB 10/10 및 API 10/10 성공했습니다. 초기 504가 있으므로 완전한 무중단으로 해석하지 않습니다.

```bash
aws ec2 start-instances --instance-ids "$WEB_A"
aws ec2 wait instance-running --instance-ids "$WEB_A"
aws elbv2 wait target-in-service --target-group-arn "$WEB_TG" --targets "Id=$WEB_A"
```

복구 뒤 두 WEB 타깃 모두 healthy였습니다.

## 3. WAS A 단일 장애

**사전 조건과 기대 결과** · 두 Placeholder WAS가 동작 중입니다. 한 대를 중지해도 외부 API가 남은 WAS로 처리되고 재시작 후 통합 검사가 정상이어야 합니다. 실제 실행은 가이드의 컨테이너 중지와 달리 **WAS A EC2 중지**였습니다.

```bash
aws ec2 stop-instances --instance-ids "$WAS_A"
aws ec2 wait instance-stopped --instance-ids "$WAS_A"
for i in {1..10}; do
    echo "===== Test $i | $(date '+%H:%M:%S') ====="
    curl -sS --max-time 15 -o NUL -w 'API: %{http_code} | %{time_total}s\n' "$SERVICE_URL/api/health"
    sleep 1
done
```

**관측** · 01:43:40~01:43:59 KST, HTTP 200 10/10, 오류 0건. 최소 10.491ms, 최대 2040.911ms, 2초 이상 지연 4건.

| 요청 | 초 | 요청 | 초 |
|---:|---:|---:|---:|
| 1 | 2.029341 | 6 | 2.032636 |
| 2 | 2.040911 | 7 | 0.037010 |
| 3 | 0.026705 | 8 | 0.015991 |
| 4 | 0.010491 | 9 | 0.023349 |
| 5 | 2.013459 | 10 | 0.032113 |

Nginx가 장애 upstream에 연결을 시도한 뒤 정상 upstream으로 우회했을 가능성이 있습니다. 약 2초 지연의 원인은 upstream 로그를 대조해야 확정할 수 있습니다. WAS A 재시작 후 bootstrap `EXIT_CODE=0`을 확인했습니다. 이 표본의 대상은 Placeholder입니다.

## 4. DB 자동 승격, 새 Primary 백업, 구 Primary 재합류

**사전 조건과 기대 결과** · DB A Primary, DB B Secondary, 양쪽 timeline 1 및 LSN `0/3069550`. 기존 Primary EC2를 멈추면 B가 수동 명령 없이 쓰기 역할을 획득하고, A는 재가동 후 Secondary로 재합류해야 합니다.

```bash
source prd/aws-common.sh
export OLD_PRIMARY=$(output "$(bash prd/verify.sh writer)")
echo "FAILOVER_START=$(date -Iseconds)"
aws ec2 stop-instances --instance-ids "$OLD_PRIMARY"
aws ec2 wait instance-stopped --instance-ids "$OLD_PRIMARY"
bash prd/db-ops.sh status
bash prd/verify.sh writer
date -Iseconds
```

| 관측 | 결과 |
|---|---|
| 01:47:19 KST | 장애 유발 명령 실행 |
| 01:48:46 KST | 승격 확인 후 시간 기록. A assigned `demoted`, B `wait_primary / read-write`, B timeline 2 |
| 현재 writer | 출력은 `Replica`. 이는 CloudFormation 논리 이름이며 실제 쓰기 역할은 DB B Primary |
| 구 Primary 격리 | EC2 조회에서 A `stopped`. 수동 승격 미실행 |

**87초**는 중지 명령 실행부터 승격 확인 뒤 시간 기록까지의 경과입니다. 실제 승격 순간, 서비스 중단 시간, RTO, RPO는 이 기록으로 계산하지 않습니다.

```bash
# DB A가 stopped인 상태에서 DB B를 대상으로 자동 선택
bash prd/verify.sh backup
echo "EXIT_CODE=$?"
aws ec2 start-instances --instance-ids "$OLD_PRIMARY"
aws ec2 wait instance-running --instance-ids "$OLD_PRIMARY"
bash prd/db-ops.sh status
```

DB B에서 S3 덤프 객체가 생성됐고 백업 `EXIT_CODE=0`이었습니다. A 재가동 뒤 `Secondary / read-only`, B `Primary / read-write`, 양쪽 timeline 2 및 LSN `0/30BF138`을 확인했습니다. Reported/Assigned State가 일치했고, 수동 역할·복제 설정 변경은 없었습니다.

## 5. S3 복원과 시험 DB 정리

**기대 결과** · 새 Primary가 만든 덤프를 별도 DB에 복원하고 pgvector가 동작해야 합니다.

```bash
bash prd/verify.sh restore "$FAILOVER_BACKUP_KEY" wlp_restore_smoke
echo "EXIT_CODE=$?"
```

복원 `EXIT_CODE=0` 뒤 `pg_database`에서 별도 DB를 확인했습니다. 아래는 이 시험에서 실행한 SQL입니다. 운영자는 현재 Primary에서 테스트 DB만 삭제했고 삭제도 종료 코드 0이었습니다.

```sql
-- 복원한 wlp_restore_smoke에서 검증
SELECT '[1,2,3]'::vector;
-- 검증 뒤 현재 Primary의 다른 DB에 접속해 테스트 DB만 정리
DROP DATABASE wlp_restore_smoke;
```

벡터 조회는 `[1,2,3]`을 반환했습니다. 기존 `wlp`와 S3 백업은 보존했습니다. 업무 데이터 정합성과 데이터 손실률은 미측정입니다.

이어 통합 `verify.sh bootstrap`은 `EXIT_CODE=0`이었고, DB A Secondary·DB B Primary, timeline 2, 양쪽 LSN `0/3571928`, streaming을 확인했습니다.

## 6. 전체 순차 종료·재시작

**기대 결과** · 완전히 중지한 뒤 Monitor와 DB를 먼저 복구하면 기존 역할과 Placeholder 서비스 상태가 돌아와야 합니다.

```bash
bash prd/verify.sh writer > .prd-last-writer
cat .prd-last-writer
bash prd/verify.sh backup
```

종료 전 writer는 `Replica`(DB B)였고 S3 백업이 성공했습니다.

| 작업 | 운영자 실행 순서와 기준 |
|---|---|
| 중지 | WEB A·WAS A/B → DB A(Secondary) → DB B(writer) → WEB B(Monitor). 단계별 `stop-instances`·`wait instance-stopped` 후 6대 stopped 확인 |
| 재시작 | WEB B·Monitor → 기록한 writer DB B → DB A → WEB A·WAS A/B. 단계별 `start-instances`·`wait instance-status-ok`, Monitor와 DB 상태, 마지막 ALB `target-in-service` 확인 |

재시작 뒤 A Secondary, B Primary, timeline 2 및 양쪽 LSN `0/3574370`을 확인했습니다. 마지막 `bash prd/verify.sh bootstrap`은 **`EXIT_CODE=0`**이었습니다.

## DEV DB 백업·복원 재검증

2026-12-02 운영 기록. Custom Format 백업과 TOC 조회, 별도 임시 DB 복원 성공. PostgreSQL 17.12 환경에서 원본과 복원 DB의 확장 버전이 일치했고, 양쪽 모두 서비스 테이블은 0개였습니다. 이번 테스트용 DB와 백업을 정리했으며 원본 DB는 유지했습니다. 업무 데이터 정합성과 정기 백업은 검증 범위에 포함되지 않았습니다.

## 측정 범위

실제 React/Spring Boot, 운영 DDL, HTTPS, 실제 서비스의 PRD Jenkins 배포·순차 교체·롤백, 상세 모니터링, k6 부하 및 실제 HikariCP/JDBC 재연결은 아직 검증되지 않았습니다. 업무 데이터 정합성·RTO·RPO 역시 미측정입니다. 원본 타임스탬프가 없는 사건 및 전체 중지의 소요 시간은 추정하지 않았습니다. [현재 작업 상태](status.md) · [빈 결과 양식](results-template.md)
