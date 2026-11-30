# 인프라 수행 경험 · 사실과 증빙

**대상** · 담당자의 회고, 포트폴리오, 면접 준비. 아래는 경험을 설명하기 위한 근거입니다. 외부 발표용 사본에서는 내부 접속·계정 식별자, 설정값, 미공개 데이터가 제거됐는지 다시 확인합니다.

## 역할 범위

- **직접 수행** · 실제 교육센터 DEV 명령 실행, Gateway·Swagger·Jenkins·WAS 배포 및 롤백 확인, Windows 로컬 스크립트 보완, AWS 변경 세트 검토·실행, 장애 유발·복구·복원·재시작과 Windows curl 비교 테스트는 담당자 실행 기록을 기준으로 정리했습니다.
- **팀** · 서비스 설계·ERD·승인 DDL·RAG 데이터와 앱 계약은 해당 파트의 책임입니다. 팀 정책과 배포 승인은 공동 결정·리뷰 기록에서 확인합니다. 개별 기여가 불분명한 건은 본인 성과로 집계하기 전에 확인합니다.
- **AI 활용** · Codex가 자동화 코드·검증 키트·문서의 작업본을 작성하고 격리 환경에서 검증했습니다. ChatGPT는 절차·원인 후보를 검토하는 데 활용했습니다. 실제 운영 적용과 검증은 담당자 실행 이력을 기준으로 합니다.

| 주제 | 제약·판단·수행 근거 | 확인한 결과와 개선 질문 |
|---|---|---|
| 아키텍처, AWS HA와 DEV/PRD 분리 | 예산 $150와 교육센터 단일 LXC를 전제로 운영 요청은 별도 AWS 스택에 두었습니다. 단일 NAT와 기존 6대에 Monitor를 배치하는 결정은 추가 비용과 AZ 장애 범위를 맞바꿉니다. 담당자가 변경 세트를 검토·적용했습니다. | 스택·Placeholder 확인. WEB 초기 504 뒤 WEB/API 각 10/10, WAS 장애 중 API 10/10과 2초 이상 지연 4건 관측. WEB B 및 NAT AZ 의존도는 한계입니다. [아키텍처](infrastructure.md) · [AWS #9](https://github.com/won-payday/infra/issues/9) |
| 공용 DEV와 협업 | 교육센터 승인 접근과 기존 볼륨을 유지했습니다. PostgreSQL의 LXC 시그널 제한을 비교 재현했고 Nginx는 락 아래 서비스 단위 재생성으로 반영했습니다. | PostgreSQL·pgvector 및 Swagger 확인. 팀 재현에는 실제 서버 운영본과 권한 기준이 필요합니다. [DEV](dev.md) · [트러블슈팅](troubleshooting.md) |
| CI/CD와 롤백 | 일반 Jenkins Job, Git SHA와 Docker Hub Digest, 상태 락과 이전 이미지 복구 조합을 사용했습니다. 브랜치 보호가 없는 환경에서 자동화보다 신뢰 SHA를 우선했습니다. | 기존 DEV WAS 배포·롤백 확인. 최신 PR 배포와 PRD 순차 배포의 근거는 진행 후 추가합니다. [CI/CD #8](https://github.com/won-payday/infra/issues/8) · [실행 가이드](education-center.md) |
| DB 이중화와 복구 | 수동 복구본을 보존하고 pg_auto_failover, JDBC Multi-host, EBS와 S3를 조합했습니다. 복제·승격·백업은 별도 검증 단계로 나눴습니다. | DB B 자동 승격, A Secondary 재합류, 새 writer의 S3 백업과 pgvector 복원 확인. 87초는 관측 구간이며 RTO/RPO·업무 정합성은 미측정. [실제 결과](validation-results.md) [결정](decisions.md) · [검증](validation-guide.md) |
| 비밀값과 운영 접근 | 사설 EC2의 SSM, 역할별 자격 증명, 앱 런타임 전용 파일과 AI 기본 `none`을 적용 기준으로 삼았습니다. | SSM Online과 준비 작업 확인. PRD Jenkins 권한 분리·실제 OpenAI 호출은 별도 확인 대상입니다. [AWS 운영](aws.md) · [스키마 권한](db-schema-change.md) |
| 모니터링·성능 | DEV의 기존 Prometheus/Grafana, PRD CloudWatch 기본 지표와 기존 SSM을 활용합니다. 로컬 모의 Smoke와 실제 AWS 테스트를 분리했습니다. | 실제 부하 수치·개선율 미측정. 발신 위치·승인 읽기 경로와 측정 조건을 고정해야 비교할 수 있습니다. [모니터링](monitoring.md) · [결과 양식](results-template.md) |
| Windows/Linux 실행 차이 | Git Bash에서 파일을 열 주체가 Windows AWS CLI인지 구분하고 경로 변환, UTF-8, 표준 입력 패치 적용을 정리했습니다. | 담당자 로컬 prepare·plan·스택 생성 확인. Windows curl의 /dev/null과 기본 출력을 비교 후 NUL 적용, 최종 bootstrap 종료 0 확인. [트러블슈팅](troubleshooting.md) |

미확인 공로, 성능 수치, 추정 개선율은 발표용 성과에 포함하지 않습니다. 새 근거가 생기면 날짜·변경 PR 또는 로그·환경·검증 여부를 [현황](status.md)에 연결합니다.
