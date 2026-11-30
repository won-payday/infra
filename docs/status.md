# WLP 인프라 전체 작업 관리

기준은 **12월 1일 02:12 KST 운영자 보고**입니다. 발표 예정은 **12월 10~11일**입니다. 필수는 시연 또는 운영 승인에 필요한 작업이며, 실제 서비스가 팀 의존성 때문에 준비되지 않으면 Placeholder 범위에서 검증한 내용을 발표합니다.

| 상태 | 의미 |
|---|---|
| 실제 구축 및 검증 완료 | 사용자가 실제 환경의 적용 또는 개별 검증 완료를 공유함 |
| 코드 작성 완료, 실제 적용 대기 | 스크립트·설정·가이드가 준비됨 |
| 구축 완료, 검증 대기 | 실제 경로에서 확인할 결과가 남아 있음 |
| 팀 협의 대기 | 팀·교육센터의 결정이나 권한이 선행돼야 함 |
| 미착수 | 적용 또는 작업 시작이 확인되지 않음 |
| 진행 중 | 결과가 아직 확정되지 않음 |
| 외부 제약으로 보류 | 외부 권한이나 조건을 현재 충족하지 못함 |

| 범위 | 작업 | 상태 | 구분·선행 조건 |
|---|---|---|---|
| 아키텍처 | 온프레미스 DEV와 서울 2a/2c PRD 분리, 6대, 1 NAT, WEB B Monitor, 독립 S3 백업 기반 | 실제 구축 및 검증 완료 | HTTP·Placeholder 범위. 장애 결과는 아래 별도 기록 |
| DEV 인프라 | Docker·Compose, PostgreSQL·pgvector, Nginx, Swagger, 팀 DB 접근, Prometheus/Grafana | 실제 구축 및 검증 완료 | 사용자 보고 기준 |
| DEV 인프라 | 현재 운영본 기준 DEV 복원 재검증 | 구축 완료, 검증 대기 | 필수. 이전 복원 리허설과 현재 백업·복원 범위를 구분 |
| DEV CI/CD | 일반 WEB/WAS Job 등록, Docker Hub 연동, 기존 BE 배포·롤백, 내부 Webhook 서명 검증 | 실제 구축 및 검증 완료 | 사용자 보고 기준 |
| DEV CI/CD | BE #59·FE #29 병합 상태 확인, 최신 수동 배포 및 이전 Multibranch 비활성 확인 | 구축 완료, 검증 대기 | 필수. 리뷰 완료 SHA와 Digest 확인 |
| DEV CI/CD | LocalXpose 실제 GitHub 연결, 신뢰 SHA 승인 게이트와 중복 실행 방지 검증 | 구축 완료, 검증 대기 | 선택. 최신 수동 배포 완료와 승인 게이트가 선행. 게이트가 없으면 수동 유지 |
| PRD 인프라 | Windows 호환 패치, S3 Artifact·SSM 준비, CloudFormation CREATE_COMPLETE, EC2 6대 Running, SSM 6대 Online | 실제 구축 및 검증 완료 | 사용자 보고 기준. 확인 시각 기록 |
| PRD 인프라 | 외부 세 경로 HTTP 200, WEB/WAS Placeholder, PostgreSQL·pgvector·streaming | 실제 구축 및 검증 완료 | 실제 앱 검증은 별도 |
| PRD 인프라 | 양쪽 ALB 타깃 healthy 및 전체 재시작 뒤 `bootstrap` 종료 0 | 실제 구축 및 검증 완료 | DB A Secondary, B Primary. 운영자 로컬 curl 수정은 [트러블슈팅](troubleshooting.md) |
| PRD 인프라 | 도메인 선정 | 팀 협의 대기 | 실제 서비스 공개 전 필수 |
| PRD 인프라 | 동일 스택 HTTPS 전환과 DNS·인증서 검증 | 미착수 | 도메인·ACM ISSUED·리소스 교체 없는 변경 세트 필요 |
| PRD CI/CD | 관리자 승인 main SHA, Digest, 순차 교체·롤백 코드와 Jenkins 설정안 | 코드 작성 완료, 실제 적용 대기 | 안내와 실제 Job 설정을 구분 |
| PRD CI/CD | PRD 전용 Agent·Job·권한 분리 및 실제 순차 배포·롤백 | 미착수 | 실제 서비스 배포 전 필수. 교육센터 권한 승인과 PRD 검증 필요 |
| DB 스키마 | ERD·DDL·초기 데이터·RAG 기준 확정 | 팀 협의 대기 | ERD·DDL은 실제 앱 배포 전 필수. 초기/RAG는 시연 기능 범위에 따름 |
| DB 스키마 | 승인 SQL의 DEV 검증 → PRD writer 1회 적용 → Standby 복제와 Hibernate validate | 미착수 | 실제 WAS 배포 전 필수. 백업·복원 검증과 DDL 승인이 선행 |
| Spring AI | PRD 기본값 `none`, WAS 런타임 Secret 적용 코드 | 코드 작성 완료, 실제 적용 대기 | PRD는 사용자 보고상 none으로 생성. 실제 WAS 기동은 대기 |
| Spring AI | DEV 기본 비활성 기동 및 더미 파일 권한 검증 | 구축 완료, 검증 대기 | 필수. 최신 BE 수동 배포에 포함 |
| Spring AI | 실제 OpenAI 사용과 RAG | 팀 협의 대기 | 선택. 키·모델·데이터·비용 승인 필요 |
| 모니터링 | DEV 기존 구성, PRD CloudWatch Alarm 정의 및 배포 | 실제 구축 및 검증 완료 | PRD Alarm 평가와 운영 대시보드 동작은 대기 |
| 모니터링 | PRD 기본 지표 확인, Grafana 구분 구성, 상세 앱 메트릭 연동 | 미착수 | 기본 지표는 필수. Grafana 상세 연동은 선택 |
| 부하·장애 테스트 | k6/HA 키트, 절차와 기록 양식 | 코드 작성 완료, 실제 적용 대기 | 로컬 모의 Smoke 증빙만 있음 |
| 부하·장애 테스트 | PRD WEB/WAS 단일 EC2 장애, DB 자동 승격·재합류, S3 복원, 6대 순차 중지·재시작 | 실제 구축 및 검증 완료 | Placeholder 범위. WEB 초기 504와 WAS 지연 관측. [실제 결과](validation-results.md) |
| 부하·장애 테스트 | 온프레미스 k6 설치·실행, 실제 읽기 API 부하, 운영 RTO/RPO·데이터 정합성·JDBC/HikariCP 검증 | 구축 완료, 검증 대기 | 발신 환경·실제 읽기 API와 검증용 커밋 표본 필요 |
| 보안·접근 권한 | SSM Online, SSM SecureString과 레지스트리 읽기 자격 등록 | 실제 구축 및 검증 완료 | 운영자 IAM·Agent 격리, 외부 관리 경로 차단은 별도 확인 |
| 비용 및 운영 관리 | $150 예산 유지, Billing/Budget 권한 및 실제 비용 확인 | 외부 제약으로 보류 | 필수. 계정 관리자 요청, EC2 중지 후 잔존 요금 확인 |
| 비용 및 운영 관리 | 최종 백업, AWS 스택·보존 리소스 정리 | 미착수 | 프로젝트 종료 후 필수. 발표·복원·보존 승인 뒤 실행 |
| 팀원 공유 문서 | DEV 접근·Swagger·DB 안전 접속, 교육센터 및 실행 가이드 | 코드 작성 완료, 실제 적용 대기 | 현장 값과 승인 절차 대조 후 팀 공유 |
| GitHub 반영 | 운영 문서·독립 검증 도구 PR | 진행 중 | 문서 전용. 실제 DEV·PRD 운영 코드 차이와 동기화는 별도 승인 |
| 발표·포트폴리오 | 결과 양식 준비, 실제 명령·로그·스크린샷의 비식별 증빙 수집 | 코드 작성 완료, 실제 적용 대기 | 실측 증빙 수집은 실제 테스트 후 |

## 진행 순서

1. **교육센터** DEV 최신 PR·병합, Spring AI 비활성, 수동 배포·Swagger·DB 확인과 PRD Jenkins Agent·권한 분리를 진행합니다. LocalXpose와 승인 SHA 연동, 모니터링, k6 발신 환경을 확인합니다.
2. **운영 준비** 도메인 결정 후 ACM·HTTPS를 적용하고, 현재 DEV·PRD 작업본과 Infra 저장소의 코드를 별도 범위로 동기화합니다.
3. **팀 산출물 도착 뒤** DEV DDL 검증을 선행합니다. PRD 공개 전 HTTPS·DDL을 적용하고, 권한 분리와 관리자 승인 Pipeline 확인 후 실제 앱을 배포합니다.
4. **발표 전** 실측·실제 환경·코드만 각각 구분해 증빙을 모읍니다. LocalXpose 자동화, Stress, 상세 Grafana 연동, Spring AI가 대기 중이면 해당 범위를 표시합니다.
5. **발표 종료 후** 데이터 보존 요구와 다음 운영 일정 확인 뒤 리소스를 정리합니다. 스택 삭제 후 retained DB EBS, S3, 스냅샷과 외부 DNS 비용을 별도로 확인합니다.

갱신할 때는 상태와 함께 확인 날짜·대상 SHA 또는 실행 증빙을 기록합니다. 민감한 식별자와 데이터는 발표본에서 제거합니다.

[DB 변경 가이드](db-schema-change.md) · [모니터링·테스트 설계](monitoring.md) · [실제 검증 결과](validation-results.md) · [검증 가이드](validation-guide.md)
