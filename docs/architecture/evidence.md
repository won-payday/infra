# 설계와 실제 구성 대조 · 발표 근거

12월 1일 02:12 KST AWS 스냅샷과 운영자 기록, 12월 2일 STEP 113 결과를 기준으로 합니다.

| 증거 | 확인한 것 | 증거가 필요한 항목 |
|---|---|---|
| CloudFormation 리소스 JSON과 HTTP HA 템플릿 | 리소스 83개가 이름·유형까지 일치했고 모두 `CREATE_COMPLETE`. EC2 6대, 단일 NAT, HTTP 리스너, DB 전용 EBS와 S3 백업 리소스 | 생성된 인스턴스 내부 프로세스, ALB 타깃 상태, 앱 Health |
| 서브넷·라우팅 JSON | 서울 2a/2c의 Public·WEB·WAS·DB 8개. Public 기본 경로는 IGW, Private은 단일 NAT, S3 Endpoint 경로는 active | 보안 그룹의 실제 현재 상태, 외부 API 사용성, NAT/AZ 장애 효과 |
| 12월 1일 운영자 결과 | 개별 HTTP 200, Placeholder, ALB 정상, pgvector·streaming, WEB/WAS 단일 EC2 장애·복구, DB B 자동 승격·A 재합류, 별도 DB 복원 및 전체 재시작. 최종 bootstrap 종료 0 | 실제 서비스·HikariCP/JDBC 재연결, 운영 RTO/RPO·업무 정합성 |
| 12월 2일 STEP 113 | 루트·www DNS와 인증서, HTTPS 200·HTTP 301, WEB 타깃 2개 정상. 기존 스택 리소스 교체 없음 | 실제 앱 배포·API 통신, 업무 데이터 복원, k6 부하. [실제 검증 결과](../validation-results.md#step-113-prd-https-전환) |
| DEV 운영 기록 | 교육센터 단일 LXC에서 DB·Compose·Gateway·Swagger·Jenkins·모니터링 구축. 기존 WAS Digest 배포와 실패 롤백 확인 | 최신 운영 Compose의 세부 설정, 교육장 외부 접근 범위, 최신 WEB/WAS 배포 |

합의해 변경한 사항은 HTTP 선구축 및 동일 스택 HTTPS 전환, 단일 NAT, Docker로 DB 실행, 수동 승격 번들 보존 및 자동 승격 추가, 교육장 DEV 포트와 LXC 제약 반영입니다. 이들을 제외하면 제공된 파일과 기록에서 주요 네트워크 구조 차이를 확인하지 못했습니다.

**운영 권한 확인** · PRD 초기 SQL에는 `wlp_app`에 `public` 스키마 `CREATE`를 부여하는 구문이 있습니다. 관리자 승인 DDL을 DB 권한으로 강제한다면 현재 역할과 최소 권한을 따로 확인해야 합니다. 이는 템플릿·초기화 코드 기준으로 발견한 항목입니다.

**검증 스크립트 확인** · 초기 `public_check` curl 23은 `grep` 변경 후에도 재발했습니다. 운영자 Windows 작업본에서 curl 출력 경로를 NUL로 바꾼 뒤 최종 통합 검증이 통과했습니다. [진단 기록](../troubleshooting.md) · [실제 명령과 결과](../validation-results.md)

발표에서는 공개 서비스 흐름부터 시작하고, 각 장애에서 어떤 경로가 남는지와 어디까지 실제로 검증했는지 설명합니다. 원본 증빙의 계정·리소스 식별자와 비밀값은 발표 자료에서 제외합니다.

[현재 작업 상태](../status.md) · [시스템 전체 구조](../infrastructure.md)
