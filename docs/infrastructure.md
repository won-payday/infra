# WLP 시스템·소프트웨어 아키텍처

**대상** · 서비스 흐름과 환경별 책임을 파악하려는 팀원. 동작 검증 결과는 [현재 현황](status.md), 설계 근거는 [기술 결정](decisions.md)에 기록합니다.

## 구성별 학습 경로

| 궁금한 점 | 문서 |
|---|---|
| 왜 사설 서브넷과 Multi-AZ를 택했나? | [AWS 네트워크와 요청 흐름](architecture/aws-network.md) |
| 교육센터 한 대를 어떻게 공용 DEV로 만들었나? | [온프레미스 DEV와 Compose](architecture/on-prem-dev.md) |
| IaC를 어떤 순서로 설계하고 적용했나? | [CloudFormation과 User Data](architecture/cloudformation.md) |
| 왜 DB를 이중화했고 CAP에서 무엇을 고려했나? | [DB 이중화와 복구](architecture/database-ha.md) |
| 합의된 변경 외에 실제 차이나 검증 공백이 있나? | [구성 대조와 발표 근거](architecture/evidence.md) |

## 서비스 요청

React WEB은 정적 화면과 SPA 라우팅을 제공하고 같은 출처의 `/api/`를 호출합니다. Spring Boot WAS는 API와 DB 접근을 담당합니다. PostgreSQL 17과 pgvector는 데이터와 벡터 검색 기반입니다. Spring AI는 기본 비활성입니다. DB 스키마의 책임은 BE에 있으며 공유 환경의 적용 절차는 [스키마 변경](db-schema-change.md)을 따릅니다.

```mermaid
flowchart LR
  C[브라우저] --> D["DEV Gateway"]
  D -->|화면| DW["DEV WEB"]
  D -->|API| DA["DEV WAS"]
  DA --> DP["DEV PostgreSQL"]
  C --> LB["PRD ALB"]
  LB --> W["PRD WEB · Nginx / React"]
  W -->|API| A["PRD WAS A/B"]
  A --> P[PostgreSQL 쓰기 노드]
  P -->|PRD Streaming Replication| S[Standby]
  P -->|PRD 논리 백업| B[S3]
  J[Jenkins Poll SCM] --> R[Docker Hub Digest]
  R --> DW
  R --> DA
  R --> W
  R --> A
```

## 환경과 네트워크

| 영역 | DEV | PRD |
|---|---|---|
| 실행 기반 | 교육센터 Ubuntu LXC, Docker Compose, 공용 작업 경로 | 서울 2a/2c, CloudFormation, WEB·WAS·DB 사설 서브넷 |
| 사용자 요청 | Nginx Gateway를 통해 WEB/API/Swagger | `https://wonpayday.site` → Public ALB(TLS 종료) → WEB Nginx → 사설 WAS. 내부 HTTP |
| 이중화 | 단일 노드, 통합 개발·검증 | WEB·WAS 각각 두 AZ에 한 대. ALB가 WEB을, WEB Nginx가 WAS를 분산 |
| DB·복구 | PostgreSQL, 팀 DB 접속은 승인된 SSH 터널 | PostgreSQL Primary/Standby, WEB B Monitor, EBS, S3 백업. JDBC Multi-host가 쓰기 노드에 연결 |
| 운영 접근 | 교육센터 승인 계정과 보안 경로 | Private EC2에 SSM. 앱 DB 접근은 WAS 보안 그룹으로 제한하며 복제·관리 권한은 별도로 적용 |
| 비밀·관측 | 호스트 파일 또는 Compose 설정을 통한 런타임 주입, Prometheus/Grafana | SSM SecureString과 WAS 런타임 파일, 기본 CloudWatch. Actuator와 DB 관리 포트 외부 노출 금지 |

PRD의 단일 NAT가 중단되면 외부 API, Registry 및 공개 SSM 연결에 영향이 생길 수 있습니다. WEB B가 위치한 AZ의 전체 손실 시 Monitor를 잃으므로 자동 승격을 보장할 수 없습니다. 애플리케이션 요청 경로에는 온프레미스 Jenkins가 필요하지 않습니다. GitHub Actions는 PR 검증, Jenkins는 브랜치 변경에 따른 이미지 빌드 및 Digest 배포를 담당합니다.

관련 범위 [아키텍처 #3](https://github.com/won-payday/infra/issues/3) · [DEV #6](https://github.com/won-payday/infra/issues/6) · [CI/CD #8](https://github.com/won-payday/infra/issues/8) · [AWS #9](https://github.com/won-payday/infra/issues/9)
