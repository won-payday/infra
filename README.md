# 우리WON 페이데이 · Infra

공용 개발 환경, 운영 환경, 배포, PostgreSQL, 모니터링과 복구 자동화를 관리합니다. 애플리케이션은 [frontend](https://github.com/won-payday/frontend)와 [backend](https://github.com/won-payday/backend)에 있습니다.

| 찾는 정보 | 위치 |
|---|---|
| 저장소 작업에 적용되는 규칙 | [AGENTS.md](AGENTS.md) |
| Issue·Branch·PR, 검증 기록 및 작업 재개 | [작업 절차](docs/workflow.md) |
| DEV·PRD 설계, 결정 및 구축 현황 | [인프라 기준](docs/infrastructure.md) |
| 팀 공통 Issue·PR 양식과 팀 컨벤션 링크 | [조직 공통 양식](https://github.com/won-payday/.github) · [팀 컨벤션](https://github.com/won-payday/.github/blob/main/CONTRIBUTING.md) |
| 설계 선택과 IaC 구현 | [AWS 네트워크](docs/architecture/aws-network.md) · [온프레미스](docs/architecture/on-prem-dev.md) · [CloudFormation](docs/architecture/cloudformation.md) · [DB HA·CAP](docs/architecture/database-ha.md) · [구성 대조](docs/architecture/evidence.md) |
| 환경 운영자 | [AWS 구축·HTTPS 전환](docs/aws.md) · [교육센터 실행 절차](docs/education-center.md) |
| DB·관측 담당 | [스키마 변경](docs/db-schema-change.md) · [모니터링과 통합 테스트 배치](docs/monitoring.md) |
| 테스트 담당 | [HA 및 k6 실행](docs/validation-guide.md) · [k6 코드](tests/k6/wlp.js) · [실제 AWS 검증 결과](docs/validation-results.md) · [빈 결과 양식](docs/results-template.md) |
| 작업 현황과 판단 근거 | [현재 상태](docs/status.md) · [기술 결정](docs/decisions.md) · [트러블슈팅](docs/troubleshooting.md) |
| 회고 및 발표 준비 | [인프라 수행 경험](docs/experience.md) |

## 시작하기

Codex Cloud의 WLP-infra에서 `/workspace/infra`를 작업 디렉터리로 사용합니다. 실행이 필요한 작업은 [Cloud 준비 절차](docs/workflow.md#cloud-준비)를 확인하세요. DEV·PRD에 적용할 설정은 해당 구축 Issue와 실제 설정 파일을 기준으로 검토합니다.

큰 구성은 온프레미스 DEV와 AWS 서울 리전 PRD로 나뉩니다. 현황, 최신 결정과 별도 정비 중인 기존 문구는 [인프라 기준](docs/infrastructure.md)에서 확인하세요. 운영 배포용 인증 정보의 실제 값은 승인된 환경에서 관리하고 저장소에는 참조 이름만 기록합니다.

## 시스템 아키텍처

온프레미스 DEV와 AWS 서울 리전 PRD의 네트워크, WEB·WAS·DB 구성 및 배포·운영 지원 환경을 나타낸 초기 설계도입니다.

![시스템 아키텍처 초기 설계도](docs/architecture/system_architecture.svg)

> 제공된 SVG를 원본 그대로 보존했습니다. 그림의 기존 명칭(WON Life Planning), HTTPS/ACM, NAT 유형 미확정, 외부 Embedding·금융 API 표기는 초기 설계 기준이며 현재 구현 완료를 의미하지 않습니다.
>
> 최신 운영 문서 검토안 [PR #18](https://github.com/won-payday/infra/pull/18)에는 단일 NAT Gateway, pg_auto_failover 기반 DB 역할 전환, S3 백업·복원 및 Placeholder 장애 검증을 기록하고 있습니다. 실제 서비스 배포와 HTTPS 전환은 별도 검증 대상입니다. 운영 코드 반영은 [PR #22](https://github.com/won-payday/infra/pull/22)를 참고하세요.

[시스템 아키텍처 SVG 원본](docs/architecture/system_architecture.svg) · [인프라 기준](docs/infrastructure.md) · [소프트웨어 아키텍처](https://github.com/won-payday/backend/blob/develop/docs/architecture/payday_architecture_vector.svg)

## DB

- Primary 1대, Replica 1대 (Streaming Replication). 애플리케이션은 Primary에 씁니다.
- 스키마는 backend 레포의 JPA 엔티티가 관리합니다(`ddl-auto: update`, Flyway 미사용). DB에 직접 DDL을 실행하지 않습니다.

## 담당

| 영역 | 담당 |
|---|---|
| 인프라 전체, CI/CD, 모니터링 | 성루비 |
| 리뷰 백업 | 이채원 |

공통 개발 컨벤션: [CONTRIBUTING.md](https://github.com/won-payday/.github/blob/main/CONTRIBUTING.md) (조직 PR #4 병합 후). 병합 전에는 기존 Notion 합의와 최신 팀 결정을 따른다.
