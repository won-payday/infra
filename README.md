# WLP · 인프라

온프레미스 공용 DEV와 AWS 서울 PRD의 아키텍처, 실행 절차, 운영 검증을 관리합니다. 앱 소스는 [frontend](https://github.com/won-payday/frontend)와 [backend](https://github.com/won-payday/backend)에서 관리합니다.

| 찾는 정보 | 문서 |
|---|---|
| 처음 보는 팀원 | [전체 아키텍처와 학습 순서](docs/infrastructure.md) · [DEV 구축과 사용](docs/dev.md) |
| 설계 선택과 IaC 구현 | [AWS 네트워크](docs/architecture/aws-network.md) · [온프레미스](docs/architecture/on-prem-dev.md) · [CloudFormation](docs/architecture/cloudformation.md) · [DB HA·CAP](docs/architecture/database-ha.md) · [구성 대조](docs/architecture/evidence.md) |
| 환경 운영자 | [AWS 구축·HTTPS 전환](docs/aws.md) · [교육센터 실행 절차](docs/education-center.md) |
| DB·관측 담당 | [스키마 변경](docs/db-schema-change.md) · [모니터링과 통합 테스트 배치](docs/monitoring.md) |
| 테스트 담당 | [HA 및 k6 실행](docs/validation-guide.md) · [k6 코드](tests/k6/wlp.js) · [실제 AWS 검증 결과](docs/validation-results.md) · [빈 결과 양식](docs/results-template.md) |
| 작업 현황과 판단 근거 | [현재 상태](docs/status.md) · [기술 결정](docs/decisions.md) · [트러블슈팅](docs/troubleshooting.md) |
| 회고 및 발표 준비 | [인프라 수행 경험](docs/experience.md) |
| 저장소 운영과 리뷰 | [AGENTS.md](AGENTS.md) · [작업 절차](docs/workflow.md) · [조직 컨벤션](https://github.com/won-payday/.github/blob/main/CONTRIBUTING.md) |

Codex Cloud 작업 진입점은 [Cloud 준비](docs/workflow.md#cloud-준비)입니다. 환경을 조작할 때는 승인된 실제 실행 파일과 환경별 가이드를 대조하세요. 내부 접속 정보와 실제 인증값은 승인된 채널에서 공유합니다.

| 영역 | 담당 |
|---|---|
| 인프라 전체, CI/CD, 모니터링 | 성루비 |
| 리뷰 백업 | 이채원 |
