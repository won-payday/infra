# 우리WON 페이데이 · Infra

우리WON 페이데이의 서버 구성, 배포, DB, 모니터링 설정을 관리합니다.
애플리케이션 코드는 [frontend](https://github.com/won-payday/frontend)와 [backend](https://github.com/won-payday/backend) 레포에 있습니다.

- 팀 컨벤션: [노션 팀 컨벤션](https://app.notion.com/p/4213c9cbb5a480ecaf7df88391ea5bf6)

---

## 구성 요약

아래는 기존 설계 기반 목표 구성이다. 실제 AWS 배포 또는 스크립트 구축 완료를 의미하지 않는다. DB명·컨테이너명·환경 변수 변경은 backend 및 배포 담당과 조율 후 별도 PR로 진행한다.

```
사용자(웹/PWA)
  → Route 53 → ALB (HTTPS)
     → FE EC2 A/B (React 정적 파일 + Nginx, Docker)  ── /api ──▶ BE EC2 A/B (Spring Boot, Docker)
                                                                   → PostgreSQL Primary (Docker)
                                                                       ↳ Streaming Replication → Replica
                                                                   → 외부 LLM API (NAT Gateway 경유)
```

| 구분 | 위치 |
|---|---|
| VPC | 2개 AZ (ap-northeast-2a, 2b) |
| Public Subnet | ALB, Bastion Host, NAT Gateway |
| Private Subnet | FE A/B, BE A/B, DB Primary/Replica |
| 접속 | 서버 접속은 SSM (SSH 포트 열지 않음) |

자세한 그림은 산출물 시트의 '5. 시스템 아키텍처' 탭을 봅니다.

---

## 기술 스택

| 구분 | 기술 | 버전 |
|---|---|---|
| 클라우드 | AWS (VPC, ALB, EC2, NAT Gateway, Route 53, SSM) | |
| 컨테이너 | Docker, Docker Compose | |
| DB | PostgreSQL (Primary–Replica) | 17 |
| CI | GitHub Actions (PR 검사·빌드·테스트) | |
| CD | Jenkins (로컬 실행) → Docker Hub → AWS SSM | Jenkins LTS |
| 모니터링 | Prometheus, Grafana | 버전 태그 고정 |

> 모든 Docker 이미지는 `latest`를 쓰지 않고 버전 태그를 고정합니다.

---

## 폴더 구조

```
infra/
├─ db/            PostgreSQL Primary·Replica docker-compose, 초기화 스크립트
├─ jenkins/       로컬 Jenkins docker-compose, 플러그인 목록
├─ monitoring/    prometheus.yml, Grafana 대시보드·알림 규칙
└─ scripts/       SSM 배포 스크립트 (FE·BE)
```

---

## 배포 흐름

| 이벤트 | 동작 |
|---|---|
| PR 생성·수정 | GitHub Actions가 PR 규칙 검사, 빌드·테스트 |
| `main` merge | 로컬 Jenkins가 이미지 빌드(`linux/amd64`) → Docker Hub push → SSM으로 A/B 서버에 배포 |

- Jenkins는 Poll SCM 또는 수동 실행으로 `main`만 배포합니다. (로컬이라 GitHub 웹훅을 받을 수 없음)
- Apple Silicon Mac에서 빌드할 때는 반드시 `--platform linux/amd64`로 빌드합니다.
- 배포 결과는 Slack으로 알립니다.

---

## Jenkins 실행 (로컬)

```bash
cd jenkins
docker compose up -d
# http://localhost:8080 (포트는 jenkins/docker-compose.yml 기준)
```

### 필요한 Credentials

Jenkins Credentials에만 저장하고, 레포·Slack·캡처에 노출하지 않습니다.

| ID | 내용 |
|---|---|
| `dockerhub` | Docker Hub 계정·Access Token |
| `aws-deploy` | SSM 배포 전용 IAM 사용자 키 (`ssm:SendCommand` 등 최소 권한) |
| `github` | 레포 읽기 토큰 (Poll SCM용) |
| `slack-webhook` | 배포 알림 |

서버에서 쓰는 비밀값(DB 비밀번호, JWT 시크릿, LLM API 키)은 SSM Parameter Store에 두고 컨테이너 실행 때 환경 변수로 넣습니다. 이미지 안에 넣지 않습니다.

---

## DB

- Primary 1대, Replica 1대 (Streaming Replication). 애플리케이션은 Primary에 씁니다.
- 스키마는 backend 레포의 JPA 엔티티가 관리합니다(`ddl-auto: update`, Flyway 미사용). DB에 직접 DDL을 실행하지 않습니다.

---

## 모니터링

- Prometheus가 BE의 `/actuator/prometheus`를 수집하고, Grafana에서 봅니다.
- Grafana는 외부에 열지 않고 SSM 포트 포워딩으로 접속합니다.
- 임계치 초과·서비스 장애 시 지정된 관리자에게 알림을 보냅니다.

---

## 운영 규칙

- 설정 변경은 모두 PR로 올리고 인프라 담당이 확인합니다.
- 보안 그룹은 필요한 포트만 엽니다. 변경 시 PR 본문에 이유를 적습니다.
- 프로젝트 종료 후 AWS 리소스, IAM 키, 토큰을 정리합니다.

---

## 담당

| 영역 | 담당 |
|---|---|
| 인프라 전체, CI/CD, 모니터링 | 성루비 |
| 리뷰 백업 | 이채원 |
