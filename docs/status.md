# WLP 인프라 전체 작업 관리

실제 운영 결과는 **2026-12-02 STEP 113**까지의 운영자 기록 기준이며, 전달된 운영 번들과 GitHub에서 확인한 상태를 포함합니다. 발표 예정은 **12월 10~11일**입니다.

| 상태 | 의미 |
|---|---|
| 검증 완료 | 해당 범위의 실제 실행 확인 |
| 검증 대기 | 설정은 완료됐으나 실제 실행 증빙 대기 |
| 격리 CI 통과 | 격리 환경에서 검증했으며 공유 환경 적용 결과는 별도 확인 |
| 구성 및 일부 검증 완료 | 구성 완료, 표에 명시한 범위만 실제 확인 |
| 보류 | 현재 반영 범위에서 제외 |
| 실제 구축 및 검증 완료 | 사용자가 실제 환경의 적용 또는 개별 검증 완료를 공유함 |
| 코드 작성 완료, 실제 적용 대기 | 스크립트·설정·가이드가 준비됨 |
| 구축 완료, 검증 대기 | 실제 경로에서 확인할 결과가 남아 있음 |
| 팀 협의 대기 | 팀·교육센터의 결정이나 권한이 선행돼야 함 |
| 미착수 | 적용 또는 작업 시작이 확인되지 않음 |
| 진행 중 | 결과가 아직 확정되지 않음 |
| 외부 제약으로 보류 | 외부 권한이나 조건을 현재 충족하지 못함 |

| 범위 | 작업 | 상태 | 구분·선행 조건 |
|---|---|---|---|
| 아키텍처 | 온프레미스 DEV와 서울 2a/2c PRD 분리, 6대, 1 NAT, WEB B Monitor, 독립 S3 백업 기반 | 실제 구축 및 검증 완료 | Placeholder 범위. 초기 HTTP 장애 시험과 STEP 113 HTTPS 검증은 아래 별도 기록 |
| DEV 인프라 | Docker·Compose, PostgreSQL·pgvector, Nginx, Swagger, 팀 DB 접근, Prometheus/Grafana | 실제 구축 및 검증 완료 | 사용자 보고 기준 |
| DEV DB | Custom Format 백업과 임시 DB 복원 | 검증 완료 | PostgreSQL 17.12·pgvector 0.8.7, 원본·복원 확장 일치, 서비스 테이블 0개, 원본 유지 및 시험 자원 정리 |
| DEV CI/CD | FE 수동 배포, BE 수동·Poll SCM 무인 배포 및 실패 이미지 자동 롤백 | 검증 완료 | 실제 Jenkins 실행 |
| DEV CI/CD | FE Poll SCM 브랜치 필터와 No changes 확인 | 검증 완료 | 정상 PR 병합 후 실제 무인 Build·Push·Deploy는 검증 대기 |
| 보안 개선 | Jenkins의 PR 병합 SHA 검증 | 보류 | 향후 개선. 현재 자동 배포와 팀 PR·리뷰·CI 규칙 유지 |
| PRD 인프라 | Windows 호환 패치, S3 Artifact·SSM 준비, CloudFormation CREATE_COMPLETE, EC2 6대 Running, SSM 6대 Online | 실제 구축 및 검증 완료 | 사용자 보고 기준. 확인 시각 기록 |
| PRD 인프라 | 초기 HTTP 구축 당시 외부 세 경로 200, WEB/WAS Placeholder, PostgreSQL·pgvector·streaming | 실제 구축 및 검증 완료 | 12월 1일 초기 검증 기록. 현재 외부 진입은 HTTPS |
| PRD 인프라 | 양쪽 ALB 타깃 healthy 및 전체 재시작 뒤 `bootstrap` 종료 0 | 실제 구축 및 검증 완료 | DB A Secondary, B Primary. 운영자 로컬 curl 수정은 [트러블슈팅](troubleshooting.md) |
| PRD 인프라 | 도메인 `wonpayday.site` 구매 | 완료 | 2026-12-02 가비아 구매 완료 |
| PRD 인프라 | 동일 스택 HTTPS 전환과 DNS·인증서 검증 | 실제 구축 및 검증 완료 | STEP 113. 루트·www HTTPS와 `/healthz` 200, HTTP 301, WEB 타깃 2개 정상. [실제 결과](validation-results.md#step-113-prd-https-전환) |
| PRD CI/CD | WEB/WAS Agent 실행, GitHub 인증·main Checkout·SHA 대조·README-only Skip | 검증 완료 | 공통 Pipeline 및 락 설정 완료, 실제 배포 없이 종료 |
| PRD CI/CD | 실제 앱 Build·Push·Deploy, WEB/WAS API 통신, Poll SCM 무인 실행, 락 획득·순차 교체·롤백 | 검증 대기 | 서비스 소스 main 반영 이후 확인 |
| DB 스키마 | ERD v2.1·초기 데이터·제약 및 복구 | 격리 CI 통과 | Backend #60·#66·#69 병합. 공유 DEV는 Backend #70에서 승인 SQL·앱 권한·호환성을 검증 |
| DB 스키마 | 승인 SQL의 DEV 검증 → PRD writer 1회 적용 → Standby 복제와 Hibernate validate | 미착수 | 실제 WAS 배포 전 필수. 백업·복원 검증과 DDL 승인이 선행 |
| Spring AI | PRD 기본값 `none`, WAS 런타임 Secret 적용 코드 | 코드 작성 완료, 실제 적용 대기 | PRD는 사용자 보고상 none으로 생성. 실제 WAS 기동은 대기 |
| Spring AI | DEV 기본 비활성 기동 및 더미 파일 권한 검증 | 구축 완료, 검증 대기 | 필수. 최신 BE 수동 배포에 포함 |
| Spring AI | v5 실제 호출과 전환 중 세션 재개 | 검증 대기 | 정상 경로는 같은 외부 LLM 엔드포인트에 공통 1회, 준비 3회 병렬, 회의 9턴 순차. Java가 금융 계산·검산을 담당 |
| 모니터링 | DEV·PRD Grafana Overview 등록, DEV scrape up=1, PRD EC2 6대 CPU 조회 및 CloudWatch 알람 7개 | 구성 및 일부 검증 완료 | DEV 사용자 API 패널과 PRD 나머지 패널은 검증 대기 |
| 모니터링 | PRD Agent 기반 상세 메트릭·로그 수집 | 보류 | 비용 범위 내 기본 CloudWatch 지표 유지 |
| 부하·장애 테스트 | k6/HA 키트, 절차와 기록 양식 | 코드 작성 완료, 실제 적용 대기 | 로컬 모의 Smoke 증빙만 있음 |
| 부하·장애 테스트 | PRD WEB/WAS 단일 EC2 장애, DB 자동 승격·재합류, S3 복원, 6대 순차 중지·재시작 | 실제 구축 및 검증 완료 | Placeholder 범위. WEB 초기 504와 WAS 지연 관측. [실제 결과](validation-results.md) |
| 부하·장애 테스트 | 온프레미스 k6 설치·실행, 실제 읽기 API 부하, 업무 데이터 복원, 운영 RTO/RPO·데이터 정합성·JDBC/HikariCP 검증 | 검증 대기 | 발신 환경·실제 읽기 API와 검증용 커밋 표본 필요 |
| 부하·장애 테스트 | AI 분석 중 WAS 교체·DB 승격 | 검증 대기 | API 응답 방식과 실제 지연을 확인한 뒤 ALB·Nginx 타임아웃 및 WAS 사양 검토. 최신 기획에 따른 추가 인프라 없음 |
| 보안·접근 권한 | SSM Online, SSM SecureString과 레지스트리 읽기 자격 등록 | 실제 구축 및 검증 완료 | 운영자 IAM·Agent 격리, 외부 관리 경로 차단은 별도 확인 |
| 비용 및 운영 관리 | $150 예산 유지, Billing/Budget 권한 및 실제 비용 확인 | 외부 제약으로 보류 | 필수. 계정 관리자 요청, EC2 중지 후 잔존 요금 확인 |
| 비용 및 운영 관리 | 최종 백업, AWS 스택·보존 리소스 정리 | 미착수 | 프로젝트 종료 후 필수. 발표·복원·보존 승인 뒤 실행 |
| 팀원 공유 문서 | DEV 접근·Swagger·DB 안전 접속, 교육센터 및 실행 가이드 | 코드 작성 완료, 실제 적용 대기 | 현장 값과 승인 절차 대조 후 팀 공유 |
| GitHub 반영 | 운영 문서·독립 검증 도구 PR | 진행 중 | 문서 PR #18, 운영 코드 PR #22. STEP 113은 파라미터 적용으로 완료 |
| 발표·포트폴리오 | 결과 양식 준비, 실제 명령·로그·스크린샷의 비식별 증빙 수집 | 코드 작성 완료, 실제 적용 대기 | 실측 증빙 수집은 실제 테스트 후 |

## 진행 순서

1. 다음 정상 FE PR 병합에서 무인 배포를 확인하고 실제 DEV·PRD 운영본을 저장소와 대조합니다.
2. PRD 외부 점검과 k6의 기준은 HTTPS `ServiceUrl`을 사용합니다. 실제 앱 배포 이후 승인된 API에서 검증합니다. [검증 가이드](validation-guide.md)
3. DEV에서 승인 DDL을 검증한 후 PRD에 적용합니다. 실제 앱 릴리스는 Poll SCM·Digest·순차 교체·롤백을 검증합니다.
4. Placeholder와 실제 앱의 검증 증빙을 구분합니다. 실제 서비스 장애 복구, k6 및 Spring AI 연동 상태를 기록합니다.
5. **발표 종료 후** 데이터 보존 요구와 다음 운영 일정 확인 뒤 리소스를 정리합니다. 스택 삭제 후 retained DB EBS, S3, 스냅샷과 외부 DNS 비용을 별도로 확인합니다.

갱신할 때는 상태와 함께 확인 날짜·대상 SHA 또는 실행 증빙을 기록합니다. 민감한 식별자와 데이터는 발표본에서 제거합니다.

[DB 변경 가이드](db-schema-change.md) · [모니터링·테스트 설계](monitoring.md) · [실제 검증 결과](validation-results.md) · [검증 가이드](validation-guide.md)
