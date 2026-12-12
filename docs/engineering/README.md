# Infrastructure Engineering · 시스템 설계와 운영 근거

[인프라 README](../../README.md) · [장애 대응 사례](CASE_STUDIES.md)

> 기준일 2026-12-12. 기본 개발 [7fd9c5a](https://github.com/won-payday/infra/tree/7fd9c5a21032e89bf6ab8647926116ec741c42cf), main [4ace19c](https://github.com/won-payday/infra/tree/4ace19c62814db931944c5a2f98dd55289583ac7). 운영 문서 [#18](https://github.com/won-payday/infra/pull/18)과 운영 코드 [#22](https://github.com/won-payday/infra/pull/22)는 미병합 Draft입니다. 이하 운영 구성은 해당 작업본 및 운영 담당자 기록에 근거한 설명으로, 현재 서버 실측 또는 저장소의 병합 완료를 의미하지 않습니다.

## 1. 환경 분리와 아키텍처

![AWS Multi-AZ 시스템 설계](../architecture/payday-system-overview.svg)

| 환경 | 선택 이유 | 범위와 제약 |
| --- | --- | --- |
| DEV | 기존 교육센터 Ubuntu LXC 한 대에서 Compose로 통합 개발·검증 | 컨테이너 단위 분리, 호스트 HA 아님 |
| PRD | 서울 리전 2개 AZ, ALB/HTTPS, WEB·WAS 각각 2대, PostgreSQL 2대 | 사설 계층, 단일 NAT 및 Monitor의 장애 영역 공유 |
| DB | 단일 writer와 Standby, 복제·백업·복원 분리 | 승격 이후 WAS 새 연결과 기존 트랜잭션 회복은 별도 검증 |

[초기 인프라 기준](../infrastructure.md)은 과거 결정·검토 이력을 포함한다. 최신 작업본의 설계 선택은 [온프레미스 DEV](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/on-prem-dev.md)·[AWS 네트워크](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/aws-network.md)·[CloudFormation 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/stack.yml)을 함께 참고한다.

## 2. 네트워크와 접근 경계

외부 HTTPS는 Route 53·ACM·ALB에서 진입하고 사설 WEB Gateway를 거쳐 WAS에 전달한다. PostgreSQL은 업무 접근 경계를 WAS로 제한한다. 운영 접근은 승인된 SSM/IAM 경로를 사용하며 외부 관리 및 메트릭 경로를 분리한다. 내부 주소·계정·실제 보안 설정 및 비밀값은 공개 문서에 나열하지 않는다.

단일 NAT는 비용을 줄이지만 해당 AZ 또는 NAT 장애 시 외부 HTTPS 의존 기능에 영향을 줄 수 있다. WEB B 호스트의 DB Monitor는 별도 컴퓨팅 비용을 줄이지만 해당 호스트·AZ와 장애 영역을 공유한다. 모든 AZ 장애에 무중단이라고 설명하지 않는다.

## 3. CI/CD · 이미지 및 롤백

![CI/CD 흐름](../architecture/payday-deployment-flow.svg)

- PR에서 Actions와 리뷰를 거친 뒤, 환경별 승인된 브랜치의 Git SHA와 Docker Hub 이미지 digest를 배포 기준으로 삼는다.
- DEV는 Compose 및 로컬 배포 락, PRD는 Jenkins/SSM 배포 락과 순차 교체를 사용하도록 구성한다. 이전 이미지와 상태를 보존하고 각 교체의 헬스체크 결과를 판단한다.
- 현재 성공·이전 정상 이미지·미확정 배포 상태를 구분한다. 실패 시 이전 이미지로 복구하며 결과가 불명확한 상황에서 락을 무조건 해제하거나 재배포하지 않는다.
- 실제 Jenkins 관리자 Pipeline의 계약과 저장소 스크립트·mount·배포 이미지의 동일성을 확인해야 한다. 과거 보관된 Jenkinsfile을 현재 운영 기준으로 단정하지 않는다.

근거: [DEV 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/dev/README.md) · [DEV 배포](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/dev/runtime/deploy.sh) · [PRD 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/README.md) · [순차 교체](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/rollout.sh) · [#22](https://github.com/won-payday/infra/pull/22).

## 4. 데이터 지속성·가용성·정합성

PostgreSQL Streaming Replication 위에 pg_auto_failover Monitor/Keeper를 사용한다. 현재 쓰기 노드는 고정 논리 이름이 아닌 실제 DB 역할로 판단한다. JDBC Multi-host와 targetServerType=primary는 신규 연결에서 쓰기 노드를 찾는 경로이며 실행 중인 트랜잭션을 이전하지 않는다.

| 계층 | 해결하는 문제 | 검증해야 할 부분 |
| --- | --- | --- |
| EBS | 노드 재시작 시 데이터 지속성 | 볼륨·데이터 일치 |
| Streaming Replication | Standby를 통한 장애 대비 | WAL·역할·복제 상태 및 구 Primary 안전 재합류 |
| S3 논리 백업 | 별도의 복구 지점 | 현재 writer 확인·덤프 생성·독립 DB 복원 |
| 애플리케이션 | 고객·계획·거래 불변식 | Hibernate/DB 계약·승인·실행 증빙 및 회귀 |

백엔드의 [DB 관리 규칙](https://github.com/won-payday/backend/blob/develop/docs/erd/DB_RULES.md)을 따른다. 참고 DDL을 운영 DB에 일괄 실행하거나 공유 DB를 초기화하지 않는다. 복제는 잘못된 변경도 전달할 수 있으므로 백업을 대체하지 않는다. 정상 동기 복제 설계만으로 장애 구간의 RPO=0을 주장하지 않는다.

근거: [DB HA 설계](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/database-ha.md) · [백업 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/pg-backup.sh) · [DB 검증 결과](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-results.md).

## 5. 관측과 실제 검증

| 범위 | 기록된 근거 | 미확인 |
| --- | --- | --- |
| DEV 관측 | Prometheus scrape 및 Grafana 구성 | 최신 업무 API·지연·현재 DEV 상태 |
| PRD 관측 | CloudWatch EC2 기본 지표와 Grafana 일부 패널 | 최신 앱별 세부 지표·장애 시각 대조 |
| AWS 장애 시험 | 12/01 Placeholder 단일 WEB/WAS 장애·DB 승격·S3 복원 | 최종 앱 API, 실제 RTO/RPO, 다중 AZ 전체 장애 |
| HTTPS 전환 | 12/02 ACM·ALB·DNS, 두 WEB 타깃 healthy | 당시 Placeholder; 최종 배포 별도 |
| 운영 코드 | #22 Compose/Nginx/shell/cfn-lint 등 정적·격리 검증 | 실제 배포 스크립트와 운영 환경 일치 |

설계상 예산은 150 USD였으며 청구 실측은 별도다. 실제 부하(k6), 장애 전후 오류·지연, JDBC/HikariCP 재연결, 승인된 거래 표본의 데이터 손실·복구 시각을 구분해 측정한다.

[검증 결과](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-results.md) · [관측 설계](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/monitoring.md) · [검증 절차](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-guide.md).

## 6. 운영 문서와 코드의 병합 경계

| 자료 | 상태 및 참조 |
| --- | --- |
| 기본 브랜치 | 기존 설계·작업 절차, README와 공개 시각 자료 |
| #18 | 운영 문서 Draft — [상세 사례 원본](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/troubleshooting.md), [수행 경험](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/experience.md), [상태 기록](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/status.md) |
| #22 | 운영 코드 Draft — [작업본](https://github.com/won-payday/infra/tree/408daca93823fc37270280fa909ccdfc472f1a05) |
| #29 | #22 의존 DEV 런타임 설정 — [PR](https://github.com/won-payday/infra/pull/29) |
| #33 | #29 의존 SSE 연결 — [PR](https://github.com/won-payday/infra/pull/33) |

고정 SHA는 당시의 문서/작업본 재현용이다. 기존 #18/#22 작성자 브랜치 및 원본 문서는 이 정비에서 변경하지 않는다. 실제 운영 반영·팀 승인·보안 검토 및 기존 배포/복구 증거는 인프라 담당자와 별도 확인한다.

[장애 대응 사례 →](CASE_STUDIES.md)
