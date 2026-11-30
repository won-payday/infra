# AGENTS.md · infra

이 파일은 이 레포에서 일하는 AI 코딩 도구(Claude Code, Cursor, Copilot, Codex 등)가 따를 규칙입니다.
사람용 설명은 README.md, 팀 규칙 전체는 노션 '팀 컨벤션'에 있습니다.

## 프로젝트

- 우리WON 페이데이의 서버 구성·배포·DB·모니터링 설정
- AWS(VPC 2 AZ: ap-northeast-2a/2b, ALB, EC2, NAT Gateway, SSM), Docker, Docker Compose, PostgreSQL 17 Primary–Replica, 로컬 Jenkins, Docker Hub, Prometheus, Grafana
- 폴더: `db/` · `jenkins/` · `monitoring/` · `scripts/`

## 반드시 지킬 것

현재 저장소는 인프라 설계 문서 중심이다. 기존 런타임 이름 및 연결 설정은 일괄 치환하지 않고 실제 배포 설정과 함께 검증한다.

1. **실제 환경에 영향을 주는 명령을 실행하지 않습니다.** `aws ...`, `aws ssm send-command`, `docker push`, `terraform apply`, 서버 접속, DB 접속 명령은 파일에 작성하거나 제안만 하고 직접 실행하지 않습니다. 실행은 사람이 합니다.
2. **비밀값을 파일에 쓰지 않습니다.** 비밀번호, 토큰, 액세스 키, 웹훅 URL은 Jenkins Credentials나 SSM Parameter Store 이름으로만 참조합니다(예: `credentials('dockerhub')`). 예시 값이 필요하면 `CHANGE_ME`를 씁니다.
3. **`~/.aws`, `.env`, 키 파일(`*.pem`)을 읽거나 내용을 출력하지 않습니다.**
4. **Docker 이미지는 버전 태그를 고정합니다.** `latest`를 쓰지 않습니다(예: `postgres:17.x`).
5. **이미지는 `linux/amd64`로 빌드합니다.** (`docker build --platform linux/amd64`, 팀원 중 Apple Silicon Mac 사용자가 있음)
6. **보안 그룹·포트는 필요한 것만 엽니다.** SSH(22)를 열지 않고 접속은 SSM을 씁니다. DB 포트는 BE 보안 그룹에서만 허용합니다. 포트를 새로 열면 결과 보고에 이유를 적습니다.
7. **IAM 권한은 최소로** 씁니다. `*` 권한, `AdministratorAccess`를 제안하지 않습니다.
8. **DB 스키마는 여기서 바꾸지 않습니다.** 스키마는 backend 레포의 JPA 엔티티가 관리합니다(Flyway 미사용). 이 레포의 DB 파일은 컨테이너 구성, 복제 설정, 계정·권한 초기화만 다룹니다.
9. **요청받은 범위만 수정합니다.**

## 작성 방식

- 셸 스크립트는 `#!/usr/bin/env bash`와 `set -euo pipefail`로 시작하고, 각 단계에 한국어 주석을 답니다.
- 설정 파일(yml, conf)의 바꾼 줄 위에는 이유를 한국어 주석으로 남깁니다.
- 배포는 A/B 서버를 한 대씩 차례로 바꾸는 방식을 기본으로 합니다(한 대 배포 → 헬스 체크 → 다음 대).
- 문법 확인이 가능한 도구가 있으면 실행합니다(`bash -n`, `docker compose config`, `promtool check config`).

## Git

- 브랜치: `feat/#이슈번호-설명` (feat, fix, refactor, docs, chore, test, hotfix)
- 커밋·PR 제목: `type: 요약 (#이슈번호)` — type은 feat, fix, refactor, test, docs, style, chore, db
- 사람이 요청하지 않으면 commit, push, PR 생성을 하지 않습니다.

## 작업을 끝낼 때 보고할 것

1. 바꾼 파일 목록과 각 변경 이유 (한 줄씩)
2. 실행한 문법 확인과 결과
3. 사람이 직접 실행해야 할 명령과 순서
4. 새로 필요한 Credentials·Parameter 이름, 새로 연 포트, IAM 권한 변경
5. 확신이 없는 부분, 팀 확인이 필요한 부분
