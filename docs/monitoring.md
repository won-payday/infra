# PRD 모니터링과 온프레미스 통합 테스트 설계

## 발표 전 기본안

기존 Grafana의 DEV Prometheus는 유지하고 `DEV`와 `PRD` 폴더를 구분합니다. DEV는 기존 Prometheus 데이터 소스를 선택합니다. PRD는 Grafana의 CloudWatch 데이터 소스에 서울 리전과 PRD 전용 읽기 자격 증명을 지정합니다. EC2·ALB·EBS의 조회 범위를 실제 패널에 필요한 API로 제한하고 Grafana 호스트의 외부 HTTPS 연결을 확인합니다. Grafana 설치 또는 IAM 권한이 아직 준비되지 않았다면 AWS 콘솔의 CloudWatch 기본 지표를 사용합니다. 이 기본안에서는 별도 수집 EC2, 관리형 모니터링, 외부 공개 Actuator 경로를 추가하지 않습니다.

| 방법 | 볼 수 있는 범위 | 비용·접근 조건 | 판단 |
|---|---|---|---|
| 기존 CloudWatch → Grafana | EC2·ALB·EBS, 설정된 Alarm | 별도 수집 리소스가 필요하지 않습니다. Grafana 갱신 횟수에 따른 CloudWatch 조회 비용과 계정의 기존 Alarm 비용은 확인합니다. | 기본안. 대시보드 자동 새로고침은 1~5분부터 시작 |
| SSM 로컬 포워딩·읽기 전용 SSM 명령 | WAS별 Actuator·JVM·Pool, Monitor 및 PostgreSQL 상태 | 기존 SSM·NAT 사용. 승인자만 실행하며 대화형 플러그인·SSM 권한이 필요합니다. API·세션 로그와 전송 비용은 계정 설정을 확인합니다. | 발표 전 필요 시점 채집. 장기 스크래핑은 세션 수명과 장애 영향 때문에 제외 |
| 기존 온프레미스 Prometheus에서 사설망 직접 수집 | 지속적인 WAS 메트릭과 히스토그램 | 승인된 사설 경로와 최소 SG 필요. Site-to-Site VPN·전용 경로는 별도 리소스와 요금이 발생할 수 있습니다. | 이미 운영되는 경로가 없으면 발표 뒤 검토 |
| PRD 내부 수집기 → 승인된 수신처 또는 CloudWatch 커스텀 지표 | 지속적인 앱·DB 시계열 | 내부 수집기 자원, 보안·보존, 데이터 전송 또는 커스텀 지표·로그 비용이 필요합니다. AMP도 유료 사용량이 생길 수 있습니다. | 운영 요구와 비용이 승인되면 별도 검토 |

Grafana에 관리 권한이나 스택 구축용 Access Key를 넣지 않습니다. 조회용 세션/역할과 수집 경로는 관리자만 설정하며, 터널은 로컬 루프백에만 엽니다. ALB와 Nginx에서 `/actuator/*` 또는 Prometheus 관리 경로를 외부로 전달하지 않습니다. 경로 점검 시 본문을 저장하지 않고 외부 차단 상태만 확인합니다.

### 관측 방법

| 지표 | 기존 수집원과 판단 기준 |
|---|---|
| WEB/ALB 상태 | `HealthyHostCount`, `UnHealthyHostCount`, `RequestCount`, `HTTPCode_ELB_5XX_Count`, `HTTPCode_Target_5XX_Count`, `TargetResponseTime` p95. 타깃 상태·사유는 ALB에서 개별 확인 |
| WAS 상태·응답시간 | 각 WAS Actuator DB Health, k6의 외부 지연·오류, EC2 `CPUUtilization`, `CPUCreditBalance`, `StatusCheckFailed`. ALB 지연은 고객 왕복 지연과 별도로 기록 |
| JVM·DB 풀 | 실제 Micrometer 노출 시 `jvm_memory_used_bytes`, `jvm_gc_pause_seconds_count`, `hikaricp_connections_active`, `hikaricp_connections_pending`, `hikaricp_connections_max`. 미노출 항목은 미수집으로 표시 |
| HTTP 애플리케이션 지연 | `http_server_requests_seconds_count`와 응답코드. Histogram bucket 활성화가 확인되면 p95를 계산하고, 없으면 k6로 측정 |
| DB 복제·승격 | Monitor 이벤트 시각 및 리더 상태, `pg_stat_replication`의 state/replay_lsn, `pg_stat_wal_receiver` 상태, `pg_is_in_recovery()`, 실제 WAS별 DB Health 복구 시각. 복제 시간 지연은 활동이 없을 때 오해하기 쉬우므로 WAL 차이와 함께 해석 |

보존·대시보드·추가 지표 비용은 계정 실제 사용량으로 확인합니다. 기본 CloudWatch 관측 주기(일반 EC2 기본 모니터링은 5분)는 수초 단위 장애 판정에 부족합니다. 짧은 장애는 기존 검증 키트의 UTC·k6·Monitor·SSM 로그를 우선 사용합니다.

승인된 운영자 PC에서 WAS 한 대의 메트릭을 채집하는 예시입니다. WAS 실제 이미지에 Actuator/Micrometer가 노출되어 있어야 하며 Session Manager Plugin이 필요합니다. 동일 포트에 사용 중인 로컬 서비스가 있으면 충돌하지 않는 포트로 바꿉니다.

```bash
# 최신 HA 번들 디렉터리, 터미널 1
source prd/aws-common.sh
aws_wlp ssm start-session --target "$(output WasA)" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["8080"],"localPortNumber":["18080"]}'
# 터미널 2. WAS B는 별도 연결과 다른 로컬 포트로 실행합니다.
curl -fsS http://127.0.0.1:18080/actuator/prometheus |
  awk '/^(jvm_memory_used_bytes|jvm_gc_pause_seconds_count|hikaricp_connections_(active|pending|max)|http_server_requests_seconds_count)[ {]/'
```

## 온프레미스 k6 배치

1. **우선** 교육장 네트워크에서 접속 가능한 별도 PC·VM·승인된 별도 노드를 사용합니다. 시간 동기화, k6 버전, 테스트 위치, 네트워크 경로를 기록합니다.
2. **대안** 동일 LXC에서 DEV를 테스트해야 할 경우 Smoke만 먼저 수행합니다. 발신기와 대상 서버의 CPU·메모리·네트워크를 함께 기록합니다. 제한된 CPU·메모리로 발신기를 격리할 수 있다면 한도를 문서화하고, Jenkins 빌드나 백업과 겹치지 않게 스케줄합니다. 같은 서버의 Load/Stress 결과는 독립적인 서버 성능 근거로 사용하지 않습니다.
3. 기존 키트의 `BASE_URL`로 공개 서비스 경로만 점검합니다. `smoke` → 기준선 `load` → 승인된 장애 중 `failover` 순서입니다. Stress는 별도 승인된 창에서만 실행합니다. HTTP 초기 PRD에는 Placeholder를 사용하고, 실제 서비스는 HTTPS와 승인된 읽기 경로가 준비된 뒤 테스트합니다.
4. 운영자가 승인한 장애 명령과 k6를 다른 터미널에서 실행합니다. 결과 파일에는 UTC, 발신 위치, 프로필, SHA/Digest와 클라이언트의 드롭된 iteration을 함께 기록합니다.

[기존 k6·HA 검증 가이드](validation-guide.md) · [결과 기록 양식](results-template.md)

**예산 경계** · $150 기준을 유지합니다. Billing/Budget 권한 회신 전에는 계정 관리자에게 실제 사용액 또는 알림 설정을 요청합니다. 기본 지표부터 사용하고 상시 수집, 추가 리소스와 상세 관측은 비용과 권한을 확인한 뒤 결정합니다.
