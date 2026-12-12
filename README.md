<div align="center">

# 우리WON 페이데이 · Infrastructure

**금융 서비스의 안정적인 배포와 복구를 위한 인프라**

온프레미스 DEV · AWS Multi-AZ PRD · CI/CD · PostgreSQL HA

`AWS` · `CloudFormation` · `Docker` · `Jenkins` · `Nginx` · `PostgreSQL`

[프로젝트 소개](https://github.com/won-payday) · [Backend](https://github.com/won-payday/backend) · [Frontend](https://github.com/won-payday/frontend)

우리WON 청년 IT 아카데미 · B반 2팀 WLP · 2026 최종 프로젝트

</div>

> PAYDAY는 합성 고객 데이터와 모의 금융 거래를 사용하는 교육용 서비스입니다. 이 문서는 공개 저장소와 운영 담당자의 기록을 기반으로 인프라 설계·운영 작업본·검증 이력을 정리합니다. 현재 실행 중인 AWS 리소스 및 서비스 가용성을 보장하지 않습니다.

## Engineering results · 장애 대응 검증

| **2개 AZ** | **10/10건** | **자동 승격·복원** |
| :---: | :---: | :---: |
| AWS 서울 리전 설계 | WEB·WAS 장애 후 각 API 표본 | PostgreSQL 역할 전환 및 S3 백업 |
| WEB 2대 · WAS 2대 · DB 2대 | 12/01 Placeholder 환경 | 12/01 초기 구축 검증 |

- **배포 복구:** 이미지 digest와 배포 락, 이전 정상 이미지, 헬스체크를 사용해 실패한 교체를 복구하는 구조입니다.
- **장애 검증:** WEB 장애 초기에는 HTTP 504가 있었고, 이후 WEB/API 각각 10/10 성공했습니다. WAS 장애 표본은 API 10/10 성공했으나 2초 이상 지연 4건이 있었습니다.
- **DB 복구:** Standby 자동 승격과 기존 Primary 재합류, S3 백업 후 별도 DB 복원 및 pgvector 확인 기록이 있습니다.
- **비용·가용성:** 인프라 예산 기준 150 USD를 고려해 단일 NAT Gateway와 WEB 호스트의 HA Monitor를 선택했습니다. 예산은 실제 청구액이 아니며 해당 구성은 장애 영역을 공유하는 제약이 있습니다.

출처: 12/01 초기 검증 및 12/10 최종 발표의 인프라 기술 설명. 위 결과는 Placeholder 환경의 제한된 검증이며 실제 금융 서비스 RTO/RPO·무중단·현재 가용성을 보장하지 않습니다.

[상세 검증 범위](#05-validation--evidence) · [기술 설계](docs/engineering/README.md) · [장애 대응 7개 사례](docs/engineering/CASE_STUDIES.md)

## 01. Infrastructure at a glance

공용 개발 환경과 운영 환경을 분리하고, 애플리케이션 배포·데이터 정합성·장애 복구를 각각 검증할 수 있도록 구성했습니다.

| 구분 | DEV | PRD |
| :--- | :--- | :--- |
| 환경 | 교육센터 Ubuntu LXC 단일 호스트 | AWS 서울 리전 2개 AZ |
| 애플리케이션 | Docker Compose 기반 WEB·WAS | WEB 2대 · WAS 2대 |
| 데이터베이스 | PostgreSQL 17 | Primary–Standby Streaming Replication |
| 외부 요청 | Nginx Gateway | Route 53 · ALB · HTTPS/ACM |
| 배포 | Jenkins · Docker Hub · digest | Jenkins · SSM · 순차 교체 |
| 관측 | Prometheus · Grafana | CloudWatch 기본 지표 · Grafana 연계 |
| 복구 | 이전 이미지 복구 및 DB 백업·복원 | 노드 장애 전환, 이전 이미지 복구, S3 백업 |

위 표는 확인된 설계 및 운영 작업본 기준입니다. 실제 배포·검증 범위는 [검증 기록](#05-validation--evidence)에서 구분합니다.

## 02. System architecture

### DEV — 온프레미스 공용 개발 환경

```mermaid
flowchart LR
    U["팀 개발자 · 브라우저"] --> G["Nginx Gateway"]
    subgraph DEV["Ubuntu LXC · Docker Compose"]
        G --> W["WEB · React"]
        G --> A["WAS · Spring Boot"]
        A --> D[("PostgreSQL")]
        P["Prometheus"] -.-> A
        P --> F["Grafana"]
        J["Jenkins"] -.-> W
        J -.-> A
    end
```

교육센터의 기존 자원을 활용해 팀 공용 환경을 마련했습니다. Docker 네트워크와 볼륨을 분리하고 동일 출처 Gateway를 통해 WEB과 API를 연결합니다. Jenkins는 이미지 배포, Prometheus와 Grafana는 관측을 담당합니다. 단일 호스트 DEV는 컨테이너 수준 분리이며 호스트 장애에 대한 HA 환경은 아닙니다.

### PRD — AWS Multi-AZ 구성

![AWS Multi-AZ 시스템 아키텍처](docs/architecture/payday-system-overview.svg)

[SVG 원본](docs/architecture/payday-system-overview.svg)

<details>
<summary>PRD 시스템 구성 · Mermaid 원본 보기</summary>

```mermaid
flowchart TD
    U["사용자"] --> DNS["Route 53"]
    DNS --> ALB["Public ALB · ACM HTTPS"]
    subgraph VPC["AWS 서울 리전 VPC"]
        subgraph AZA["AZ A · Private subnets"]
            W1["WEB A"]
            A1["WAS A"]
            D1[("DB A")]
        end
        subgraph AZC["AZ C · Private subnets"]
            W2["WEB B"]
            A2["WAS B"]
            D2[("DB B")]
            M["DB HA Monitor"]
        end
        ALB --> W1
        ALB --> W2
        W1 --> A1
        W1 --> A2
        W2 --> A1
        W2 --> A2
        A1 --> DB["JDBC Multi-host · 현재 writer"]
        A2 --> DB
        DB --> D1
        DB --> D2
        D1 <-->|"WAL · 역할 전환"| D2
        M -.-> D1
        M -.-> D2
        A1 --> N["단일 NAT Gateway"]
        A2 --> N
    end
    N --> EXT["외부 HTTPS · 승인된 LLM"]
    D1 -. "현재 writer의 백업" .-> S3[("Amazon S3")]
    D2 -. "현재 writer의 백업" .-> S3
    OPS["Jenkins · AWS SSM"] -.-> VPC
```

</details>

WEB과 WAS는 각각 두 AZ에 배치합니다. DB는 고정된 A/B 노드와 동적으로 바뀌는 Primary/Standby 역할을 구분합니다. 다중 호스트 JDBC 연결은 쓰기 가능한 DB를 선택하며 두 DB에 동시에 쓰는 구조가 아닙니다. S3 백업은 현재 writer에서 수행합니다.

- ALB를 외부 진입점으로 사용하며 WEB·WAS·DB는 사설 네트워크에 둡니다.
- CloudFormation으로 네트워크, EC2, 스토리지, 보안 그룹 및 관리 구성을 코드화합니다.
- SSM 기반 관리, 계층별 접근 제어, 비밀값의 런타임 주입을 적용하는 설계입니다.
- 단일 NAT Gateway와 기존 WEB 호스트의 HA Monitor를 사용하여 비용과 장애 영역 사이의 균형을 고려했습니다.

위 그림은 12월 운영 설계 및 작업본의 책임·연결 관계를 재구성한 개념도입니다. 현재 배포 구성의 실측 토폴로지는 아닙니다.

[초기 시스템 설계 SVG](docs/architecture/system_architecture.svg) (이전 Life Planning 명칭·초기 결정 포함, 이력용) · [AWS 네트워크 설계 기록 — PR #18](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/aws-network.md) · [CloudFormation 작업본 — PR #22](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/stack.yml)

## 03. Engineering highlights

### 1) CI/CD와 안전한 배포

![이미지 digest 기반 배포 자동화 및 실패 복구](docs/architecture/payday-deployment-flow.svg)

[SVG 원본](docs/architecture/payday-deployment-flow.svg)

```mermaid
flowchart LR
    PR["Pull Request"] --> CI["GitHub Actions · 리뷰"]
    CI --> MERGE["승인된 브랜치 병합"]
    MERGE --> J["Jenkins"]
    J --> BUILD["Git SHA 기반 이미지 빌드"]
    BUILD --> HUB["Docker Hub · digest"]
    HUB --> LOCK["배포 락 · 이전 이미지 보존"]
    LOCK --> DEP["대상 환경 배포"]
    DEP --> H{"Health check"}
    H -->|"성공"| NEXT["다음 노드 · 배포 완료"]
    H -->|"실패"| RB["이전 이미지 복구"]
```

- FE/BE의 GitHub Actions에서 PR 검사·빌드·테스트를 수행하고, Jenkins가 통합/시연 브랜치의 소스를 배포하는 구조입니다.
- 이미지 digest로 배포 대상을 지정하고 이전 이미지 및 배포 상태를 관리합니다.
- 배포 락으로 동시 작업을 조정하며 PRD의 WEB/WAS는 한 대씩 교체하고 헬스체크를 거쳐 다음 대상으로 진행하도록 구성했습니다.
- 결과가 불명확하면 상태를 확인한 뒤 복구합니다. 배포 성공과 업무 API의 실제 정상 동작은 별도 검증 대상입니다.

[DEV 배포 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/dev/runtime/deploy.sh) · [PRD 순차 교체](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/rollout.sh) · [CI/CD 검증 Issue #8](https://github.com/won-payday/infra/issues/8)

### 2) PostgreSQL HA와 독립 복구

| 설계 요소 | 목적 |
| :--- | :--- |
| Streaming Replication | 다른 AZ의 Standby에 WAL 전달 |
| pg_auto_failover | Monitor와 Keeper 기반 DB 역할 전환 |
| JDBC Multi-host | 새로운 연결에서 현재 쓰기 노드 선택 |
| EBS | 노드 재시작 시 DB 데이터 지속성 |
| S3 논리 백업 | 복제와 별개인 복구 지점 확보 및 별도 DB 복원 검증 |

복제는 백업의 대체 수단이 아닙니다. 잘못된 데이터 변경도 복제될 수 있으므로 별도의 백업·복원 검증을 수행합니다. 백엔드가 JPA Entity와 ERD, 스키마 변경을 관리하며 인프라에서는 DB 가동·복제·백업·복구를 담당합니다. Flyway는 사용하지 않습니다.

[DB HA 설계 기록](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/database-ha.md) · [HA 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/ha/keeper.sh) · [백업 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/pg-backup.sh) · [Backend DB 관리](https://github.com/won-payday/backend/blob/develop/docs/erd/DB_RULES.md)

### 3) 비용과 가용성의 trade-off

| 선택 | 장점 | 확인된 한계 |
| :--- | :--- | :--- |
| 단일 NAT Gateway | 고정 비용 절감 | 해당 AZ/NAT 장애 시 외부 HTTPS 연결 영향 가능 |
| WEB B에 DB Monitor 배치 | 추가 EC2 없이 HA 제어 구성 | Monitor와 해당 WEB 호스트의 장애 영역 공유 |
| Primary–Standby DB | 단일 쓰기 경로로 정합성 관리 | 승격·재접속 시간과 장애 구간 데이터 손실 실측 필요 |
| 기존 관측 도구 재사용 | 추가 운영 비용과 리소스 부담 제한 | 수초 단위 장애 및 업무 API 관측은 별도 측정 필요 |

설계 목표는 각 계층의 단일 노드 장애를 고려하는 것입니다. 두 AZ 중 어느 AZ를 잃어도 모든 기능이 무중단으로 유지된다거나 데이터 손실이 없다는 보장은 하지 않습니다. 프로젝트의 인프라 예산 기준은 150 USD였으며 실제 청구액은 별도 확인 대상입니다.

### 4) 관측과 보안

- DEV: Spring Boot Actuator/Micrometer 수집 및 Prometheus·Grafana 연계.
- PRD: CloudWatch EC2 기본 지표, ALB 타깃 상태, DB 역할 및 복제 상태를 구분하여 확인.
- k6 기반 부하·장애 검증 절차와 결과 기록 양식을 준비. Placeholder 또는 모의 Smoke 결과를 실제 금융 서비스 부하 결과로 확대하지 않습니다.
- 사설망 접근 제어, SSM 기반 관리, 최소 IAM 권한, 서버 측 비밀 관리. 관리·메트릭 경로는 일반 공개 서비스와 분리합니다.

[관측 설계 및 측정 범위](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/monitoring.md) · [부하 테스트 작업본](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/tests/k6/wlp.js)

## 04. Tech stack

| 영역 | 기술 |
| :--- | :--- |
| Local infrastructure | Ubuntu LXC · Docker Compose |
| Cloud / IaC | AWS EC2 · VPC · CloudFormation |
| Traffic / TLS | Nginx · ALB · Route 53 · ACM |
| Data / Recovery | PostgreSQL 17 · Streaming Replication · pg_auto_failover · EBS · S3 |
| CI/CD | GitHub Actions · Jenkins · Docker Hub · digest · SSM |
| Observability / Test | Prometheus · Grafana · CloudWatch · k6 |
| Automation | Bash · YAML · AWS CLI |

## 05. Validation & evidence

아래 결과는 인프라 담당자가 기록한 당시 검증 범위입니다. 본 README 변경에서 실제 환경을 재시험하지 않았습니다.

| 검증 항목 | 당시 확인 결과 | 범위 및 한계 |
| :--- | :--- | :--- |
| DEV 배포·롤백 | BE 무인 배포, 실패 이미지 자동 롤백 | 기존 DEV 검증 기록, FE 전체 무인 배포 별도 |
| AWS 초기 구축 (12/01) | EC2 6대, ALB·DB·복제 동작 확인 | Placeholder 기준 |
| WEB 단일 노드 장애 (12/01) | 초기 HTTP 504 이후 WEB/API 각각 10/10 성공 | 완전 무중단 아님 |
| WAS 단일 노드 장애 (12/01) | API 10/10 성공, 2초 이상 지연 4건 | Placeholder API 표본 |
| DB 장애 전환 (12/01) | Standby 자동 승격, 기존 Primary 재합류 | 87초는 중지 명령부터 승격 확인 후 기록까지의 경과; 서비스 RTO 아님 |
| S3 백업·복원 (12/01) | 새 Primary 백업, 별도 DB 복원 및 pgvector 확인 | 업무 데이터 정합성·RPO 미측정 |
| HTTPS 전환 (12/02) | ACM 발급, HTTPS 200, HTTP 301, WEB 타깃 2개 healthy | 당시 Placeholder |
| 운영 코드 정적 검증 (#22) | Compose 조합 6개, Nginx 설정 3개, 셸 16개, cfn-lint 등 통과 기록 | 실제 AWS 적용·배포 테스트와 별개 |

[상세 검증 결과 — PR #18 작업본](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-results.md) · [검증 절차](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-guide.md) · [운영 코드 PR #22](https://github.com/won-payday/infra/pull/22)

12/10 최종 발표의 실제 서비스 배포 SHA/digest, 최신 실서비스 부하·RTO/RPO 및 업무 데이터 복원, 현재 리소스의 유지 여부는 별도 운영 증빙 확인 대상입니다.

## 06. Repository & documentation

**[기술 설계 및 운영 근거](docs/engineering/README.md) · [장애 대응·복구 사례](docs/engineering/CASE_STUDIES.md)**

### 현재 기본 브랜치와 운영 작업본

2026-12-12 확인 기준으로 기본 브랜치 `develop`에는 공통 규칙과 기존 인프라 설계·작업 문서가 있으며, DEV/PRD 운영 번들은 별도 PR에 있습니다. `main`의 코드 반영 상태 역시 운영 서버에서 실제 적용한 파일과 동일하지 않습니다.

| 자료 | 확인 경로 |
| :--- | :--- |
| 기본 개발 규칙 및 문서 | [AGENTS.md](AGENTS.md) · [작업 절차](docs/workflow.md) · [기존 인프라 기준](docs/infrastructure.md) |
| 기존 초기 설계도 | [SVG](docs/architecture/system_architecture.svg) |
| 최신 운영 문서·검증 기록 검토안 | [PR #18](https://github.com/won-payday/infra/pull/18) — 미병합 Draft |
| DEV/PRD 운영 코드 작업본 | [PR #22](https://github.com/won-payday/infra/pull/22) — 미병합 Draft |
| DEV 설정 후속 작업 | [PR #29](https://github.com/won-payday/infra/pull/29) — 미병합 |
| 관리자 SSE Gateway 후속 | [PR #33](https://github.com/won-payday/infra/pull/33) — 미병합, #29 의존 |

PR #22 기준 작업본의 주요 구조:

```text
infra/
├── dev/
│   ├── README.md
│   ├── bootstrap.sh
│   └── runtime/       # Compose, Gateway, Jenkins, 배포·관측
├── prd/
│   ├── README.md
│   ├── stack.yml      # CloudFormation
│   ├── rollout.sh     # 순차 배포
│   ├── replace-app.sh # 앱 교체·복구
│   ├── ha/            # DB HA
│   ├── pg-backup.sh   # 백업
│   └── verify.sh      # 검증
├── common/            # 공통 PostgreSQL 초기 구성
└── jenkins/           # 보조 스크립트
```

이 트리는 PR #22의 작업본이며 기본 브랜치의 현재 파일 목록이 아닙니다. 실제 운영본·승인·HTTPS 전환 이후 변경점의 대조가 선행되어야 합니다.

### 운영자 및 검토자 가이드

| 문서 | 내용 |
| :--- | :--- |
| [작업 절차](docs/workflow.md) | Issue·Branch·PR 및 격리 환경 준비 |
| [DEV 운영 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/dev/README.md) | 공용 DEV 구성 및 재현 |
| [PRD 운영 작업본](https://github.com/won-payday/infra/blob/408daca93823fc37270280fa909ccdfc472f1a05/prd/README.md) | AWS 구축·배포·복구 |
| [운영 문서 통합 PR](https://github.com/won-payday/infra/pull/18) | 환경별 운영, 상세 설계·관측·트러블슈팅·검증 |
| [인프라 수행 경험](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/experience.md) | 기술 선택의 근거와 실제 검증 범위 |

공용 DEV·PRD 설정을 재현할 때는 담당자가 승인한 환경, 현재 운영본, 권한 및 데이터 보존 절차를 먼저 확인합니다. 단순 clone만으로 실제 환경을 구축할 수 있다고 가정하지 않습니다. 실제 AWS 리소스 생성·변경·삭제, 배포, DB 초기화는 승인된 별도 작업입니다.

## 07. Collaboration

| 기여 영역 | 주요 담당 |
| :--- | :--- |
| 시스템 아키텍처, DEV/AWS, CI/CD, 모니터링, HA·복구 및 기술 발표 | [성루비](https://github.com/quipu1) |
| PL, DB·API·AI 연동, 운영 설정 협업, 배포·시연 검증 및 리뷰 | [이채원](https://github.com/cheiwonlee) |

전체 팀원 역할은 [조직 프로필](https://github.com/won-payday)에서 확인합니다. 기존 `develop` 개발 기준과 `main` 시연·배포 기준을 유지하며 Issue와 PR, 팀 리뷰 및 검증을 거쳐 변경합니다.

공개 저장소에 내부 자료 공유 링크, 운영 인증 정보, 실제 고객 데이터, 비밀값 및 내부 접속 정보를 게시하지 않습니다. [팀 컨벤션](https://github.com/won-payday/.github/blob/main/CONTRIBUTING.md) · [AGENTS.md](AGENTS.md)

---

<div align="center">

[Team WLP · PAYDAY](https://github.com/won-payday) · [Backend](https://github.com/won-payday/backend) · [Frontend](https://github.com/won-payday/frontend)

</div>
