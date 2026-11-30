# 인프라 기술 의사결정

**대상** · 팀 리뷰어와 후속 운영 담당자. 판단 근거가 당시 기록에서 확인되는 범위만 적었습니다. 실제 환경의 완료 여부는 [현황](status.md), 재현 절차는 [검증 가이드](validation-guide.md)를 봅니다.

## 네트워크와 아키텍처

| 결정·배경과 요구 | 검토 대안·비교 | 선택·근거와 구현 | 검증·한계·개선 |
|---|---|---|---|
| DEV/PRD 분리. 공용 개발과 운영 시연을 병행 | 공용 DEV에는 온프레미스 기존 자원을 활용했습니다. 전체 AWS DEV 운영과의 정량비교는 확인 필요 | 단일 LXC Compose DEV, HA는 PRD에 적용. 배포가 중단되어도 PRD 요청은 AWS 안에서 처리 | DEV 구축·기존 배포 확인. AWS 리소스 생성 확인. Placeholder 단일 장애·복구 확인. 실제 서비스 장애 테스트 대기 |
| AWS Multi-AZ 및 사설 계층. 단일 노드 장애 대응과 접근 범위 제한 | 단일 DEV와 달리 PRD는 WEB·WAS·DB 2대씩. 별도 정량비교는 확인 필요 | 서울 2a/2c, Public ALB/NAT, WEB·WAS·DB private. 접근을 계층별 SG로 제한 | 배치와 HTTP 확인. 2c 손실 시 Monitor도 상실. AZ 복합 장애는 별도 검토 |
| NAT 단일 구성. 외부 API·SSM과 $150 제한 | 단일 NAT의 비용과 장애 영역을 비교. 다중 NAT 운영 비용 실측 없음 | NAT 1개를 우선 구축하기로 합의. 외부 HTTPS 통신에 사용 | NAT 및 스택 생성 보고. NAT AZ 장애 시 외부 API·공개 SSM·Registry 영향. 사용량과 비용을 관측 |
| Bastion 대신 SSM. 사설 EC2 접근 | Bastion과 SSM을 후보로 검토. Bastion 운영비 정량 근거는 확인 필요 | 별도 SSH 진입 서버 없이 기존 SSM 접근과 앱 배포 문서 사용 | 6대 Online 확인. 운영자와 Jenkins IAM 구분은 실제 배포 전 확인 |
| ALB와 Nginx, WEB/WAS 분산 | ALB Path Routing과 WEB Nginx 분산을 검토. 실제 비용/지연 비교는 미측정 | ALB는 WEB 타깃 Health, 사설 Nginx upstream은 WAS 두 대를 분산하며 passive failure를 감지 | HTTP 경로 확인. WEB 초기 504 후 회복. WAS API 10/10, 2초 이상 지연 4건. 실제 서비스 지연과 지연 원인은 미확인 |
| CloudFormation과 HTTP 선구축. 도메인 회의 일정과 재현성 | 수동 리소스 생성 대신 IaC. 초기 HTTPS는 도메인·ACM에 의존 | CloudFormation 변경 세트로 검토·적용. 초기 ALB DNS HTTP, 이후 같은 스택에서 443·리다이렉트 추가 | Windows CLI 스택 생성 확인. HTTPS 전환과 리소스 미교체는 실제 변경 세트로 확인 예정 |
| $150 비용 제약 | 필요 시간 운영. 24시간 운영 비용과 EC2 중지 후 남는 비용을 구분 | 추가 EC2 없이 WEB B에 Monitor 배치, NAT 1개, 기본 CloudWatch로 시작 | 실제 결제액과 Budget은 권한 회신 대기. ALB·NAT·EBS 및 보존 리소스 비용이 남음 |

## DB와 복구

| 결정·배경과 요구 | 검토 대안·비교 | 선택·근거와 구현 | 검증·한계·개선 |
|---|---|---|---|
| PostgreSQL Primary–Standby 및 자동 전환 | 초기 수동 승격 번들을 보존. repmgr·pg_auto_failover·Patroni 검토 요청이 있었으나 도구 간 최종 비교 자료는 확인 필요 | 6대 한도에서 pg_auto_failover 2.2 Monitor/Keeper 및 Streaming Replication. 관리 전환과 수동 복구 경로 보존 | 실제 DB B 자동 승격·DB A 재합류 확인. 87초는 장애 명령부터 승격 확인 후 시간 기록까지. 운영 RTO·RPO는 미측정 |
| JDBC Multi-host, DB Proxy 제외 | DB Proxy 추가 리소스보다 기존 JDBC 기능 재사용. 정량 성능 비교는 미측정 | 두 DB 주소를 등록하고 `targetServerType=primary`로 쓰기 연결 선택 | 격리 재연결 검증 근거가 있으며 실제 WAS 재연결은 미검증. 실행 중 요청은 실패할 수 있음 |
| DB Monitor를 WEB B에 배치 | 추가 노드와 기존 노드 공유 사이에서 EC2 6대 제약 적용 | WEB 컨테이너와 별개 프로세스로 배치. WEB 앱 교체와 Monitor 실행 경로를 분리 | 전체 종료·재시작 시 Monitor와 DB 복구 확인. 동일 AZ 상실은 설계 한계 |
| EBS 영속성, S3 독립 백업·복원 | 복제는 가용성을, 백업은 별도 복구 지점을 제공 | DB EBS에 PGDATA/Keeper 보존, 현재 writer 확인 후 S3 논리 백업. 복원은 격리 DB에서 검증 | 재시작 뒤 역할·timeline 유지 및 별도 DB에서 pgvector S3 복원 확인. 업무 데이터 복원 정확도와 RPO는 미측정 |

## 배포와 운영

| 결정·배경과 요구 | 검토 대안·비교 | 선택·근거와 구현 | 검증·한계·개선 |
|---|---|---|---|
| Jenkins CI/CD, Docker Hub와 Digest | Multibranch와 일반 Pipeline 운영 경험, 태그와 Digest의 배포 식별성 차이 | 관리자 Pipeline. 앱별 SHA 태그로 빌드·Push 후 Digest로 재현 가능한 배포 | 기존 DEV WAS 배포 확인. 최신 두 앱과 PRD Job 검증 대기 |
| 순차 배포와 자동 롤백 | 동시 교체 대신 정상 동료 노드를 보존 | WEB A/B 순차 drain·등록, WAS 독립 교체와 Probe, 상태 파일·락과 이전 컨테이너 | 기존 DEV WAS 실패 이미지 롤백 확인. PRD 롤백과 동료 노드 영향 대기 |
| GitHub Webhook과 관리자 승인 | 수동·Webhook·Polling 검토. 보호 강제가 어려워 서명만으로 배포 권한 부여 불가 | 관리자 관리 Job, 승인 SHA 검증 전 단순 Webhook 자동 빌드 보류 | 내부 서명 검증 확인. 실제 LocalXpose 전달과 신뢰 SHA·중복 검사 대기 |
| SSM SecureString과 Spring AI 기본 비활성 | Jenkins나 이미지에 키를 넣는 대신 WAS 런타임에만 주입 | PRD 키는 승인된 암호화 파라미터와 configtree. 기본 `none`, 활성일 때 읽기 전용 파일 주입 | 등록·격리 권한 검증 보고. 실제 OpenAI·비루트 런타임 설정의 운영 검증 대기 |
| Prometheus/Grafana와 CloudWatch | 기존 도구 재사용과 유료 장기 수집 비교 | DEV는 Prometheus/Grafana, PRD는 CloudWatch 기본 지표와 승인된 SSM 채집 | DEV 기동 확인, PRD 상세 수집·측정 미완료. 추가 수집은 예산 승인 뒤 검토 |

### 장애 범위와 향후 개선

- 단일 NAT로 예산을 관리했습니다. 해당 AZ 장애 시 두 AZ의 AWS 공개 서비스·Registry·외부 API 접근이 영향을 받습니다.
- WEB B와 Monitor가 장애 영역을 공유합니다. 제3 AZ의 독립 Monitor는 장애 영역을 나누지만 AWS 자원·권한·비용 검토가 필요합니다. 온프레미스에 두면 새 네트워크 경로와 교육센터 장애에 의존합니다. 두 대안은 개선 후보입니다.
- JDBC Multi-host는 새 쓰기 연결의 후보를 제공합니다. 기존 트랜잭션은 기존 연결과 함께 실패할 수 있으므로 실제 Spring Boot/HikariCP와 데이터 정합성으로 검증합니다.

[실제 장애 검증](validation-results.md)

구현 경로는 [AWS 실행](aws.md), [DEV 실행](dev.md), [교육센터 Pipeline](education-center.md)에 연결했습니다.
