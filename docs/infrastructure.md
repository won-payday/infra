# WLP 인프라 기준

WON Life Planning은 금융 데이터를 기반으로 생애 현금흐름을 분석하고 대안을 제시하는 팀 프로젝트입니다. 인프라는 공용 개발·통합 검증, 운영 시연, CI/CD, 모니터링, 이중화와 복구를 지원합니다. 개발 기간은 약 1개월이고 AWS 예산은 150 USD입니다. AWS는 테스트와 시연에 필요한 기간에 운영합니다.

## 확정 설계와 운영 경계

| 환경 | 기준 |
|---|---|
| Cloud | WLP-infra에서 테스트 전용 데이터와 서비스를 사용합니다. FE·BE가 준비되기 전에도 임시 서비스와 헬스체크로 DB·라우팅·지속성을 검증합니다. |
| DEV | 온프레미스 단일 Ubuntu LXC 서버에서 Compose 기반 WEB·WAS·PostgreSQL 17 + pgvector, Jenkins, Prometheus·Grafana, k6 및 독립 백업을 준비합니다. |
| PRD | AWS 서울 `ap-northeast-2a`·`ap-northeast-2c`. Internet-facing ALB, HTTPS/ACM, Docker 기반 WEB·WAS 각각 2대 Active-Active, PostgreSQL Primary–Replica Streaming Replication의 Active-Standby. pgvector는 PostgreSQL과 같은 인스턴스에 둡니다. WAS는 Stateless를 지향합니다. |
| DB 소유권 | 백엔드가 스키마를 관리합니다. 기존 문구와 충돌하면 팀의 Flyway 미사용 결정을 적용합니다. 기존 infra 문구 수정 이력은 [Issue #4](https://github.com/won-life-planning/infra/issues/4)와 [PR #5](https://github.com/won-life-planning/infra/pull/5)에서 확인합니다. |

PRD의 기준 흐름은 Client → HTTPS/ALB → WEB(Nginx·React) → WAS(Java 21·Spring Boot·Spring AI) → PostgreSQL Primary → Replica입니다. 외부 API·LLM 접근 경로가 필요합니다. Public Subnet 두 개와 WEB·WAS·DB 계층별 Private Subnet을 우선 검토합니다. Jenkins와 관측·백업 관리 기능이 온프레미스 장애에 영향을 받더라도 PRD의 요청 처리는 독립적으로 지속될 수 있도록 설계합니다. Loki는 현재 범위에서 제외합니다.

Prometheus의 WAS 메트릭 수집 경로는 내부에 유지하고 Grafana는 외부에 공개하지 않습니다. 적용할 포트·접속 경로와 Jenkins 알림·인증 참조 이름은 실제 구성 Issue에서 확인합니다.

## 검토 중인 결정

| 범위 | 검토 기준과 참조 |
|---|---|
| 네트워크·비용 | ALB→WEB→WAS와 ALB 경로 라우팅, NAT Gateway/Instance, CIDR·Subnet, EC2/EBS, 내부 TLS를 비교합니다. PRD의 최종 SSM/Bastion 선택과 DB 접근별 보안 그룹은 [접근 기준](../AGENTS.md#보안과-변경-범위)에 따라 AWS 설계에서 결정합니다. ALB·NAT·디스크 등 운영 및 유휴 비용을 150 USD 한도와 비교하고 CloudFormation을 우선 검토합니다. [#9](https://github.com/won-life-planning/infra/issues/9) |
| DB·복구 | 운영 DB 배치, 동기/비동기 복제, Failover와 WAS 재연결, 백업 주기·보관·전송·암호화를 결정합니다. Failover는 멘토링 후 repmgr·pg_auto_failover·Patroni 등 기존 도구를 먼저 비교하고 이중 Primary 방지, 허용 데이터 손실, 복구 시간과 독립 백업 복원을 검증합니다. 공용 스키마 변경과 초기화 정책은 백엔드와 협의합니다. [backend PR #31](https://github.com/won-life-planning/backend/pull/31) · [#9](https://github.com/won-life-planning/infra/issues/9) |
| 배포·관측 | PR의 GitHub Actions 빌드·테스트, 리뷰·Merge 후 온프레미스 Jenkins의 이미지 빌드·Docker Hub·환경 배포·Health Check가 기본 방향입니다. `develop`은 DEV, `main`은 PRD 방향입니다. 트리거, 이미지 태그, 운영 승인, 이전 이미지 롤백, 인증 관리, 환경 간 메트릭 수집은 협의합니다. 릴리스 Merge 방식과 현재 Squash-only 설정의 충돌은 실제 릴리스 전에 해결합니다. [#8](https://github.com/won-life-planning/infra/issues/8) |

중요 결정을 확정하거나 변경할 때 상태·선정 근거·영향·관련 Issue를 해당 항목에 연결합니다. 설계 근거는 [아키텍처 Issue #3](https://github.com/won-life-planning/infra/issues/3)에서 찾을 수 있습니다.

## 구축 및 검증 현황

| 환경 | 확인한 근거 | 다음 검증 |
|---|---|---|
| Cloud | 초기 검증에서 네 체크아웃, JDK·Gradle 캐시, Docker·Compose, 고정 pgvector 이미지를 확인했습니다. 셸 초기 위치와 WLP 환경 변수는 별도 확인이 필요합니다. [#10](https://github.com/won-life-planning/infra/issues/10) | 작업별 필요한 도구·포트·서비스를 현재 세션에서 확인합니다. |
| DEV | 사용자 인수인계 기준으로 Ubuntu 24.04 LXC, amd64, 4 vCPU·16GB RAM·150GB 디스크, Docker 공식 저장소와 버전 고정, Compose·hello-world, `/srv/project` 공용 그룹·SetGID와 백업 경로 제한을 구성했습니다. Codex의 실제 DEV 검증 기록은 없습니다. [관련 범위 #6](https://github.com/won-life-planning/infra/issues/6) | 저장소 연결, 기존 데이터 보존, 포트·볼륨·LXC 재시작 지속성, PostgreSQL·pgvector를 먼저 검증합니다. |
| PRD | AWS 실구축·검증 결과 미확인입니다. [#9](https://github.com/won-life-planning/infra/issues/9) | 미결 설계와 비용을 확정한 뒤 네트워크, 계층별 배치, 데이터 복구를 검증합니다. |

DEV 작업 순서는 기반 환경의 재현·기존 디렉터리 보존 → Compose 네트워크·볼륨·접근 제어 → PostgreSQL·pgvector 연결 및 지속성 → 임시 WEB/WAS를 통한 Nginx 라우팅 → Jenkins → 모니터링 → 백업·복구입니다. 백업은 테스트 데이터로 복원까지 검증합니다. 실제 FE·BE 빌드, 배포 파이프라인, 통합·부하 테스트는 앱이 준비되면 수행합니다. AWS의 미결 결정은 독립적인 DEV 작업을 막지 않습니다.

새 실행 구성은 실제 작업과 함께 추가합니다. `dev/`와 `prd/`에 환경별 설정을 두고, 공통화는 재사용 계약이 확인된 시점에 진행합니다. 정확한 패키지 버전, 이미지 digest, 환경 변수와 포트는 해당 설정·실행 안내를 기준으로 확인합니다.
