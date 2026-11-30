# AGENTS.md · infra

WON Life Planning 인프라 작업은 `/workspace/infra`를 기준으로 진행합니다. 백엔드·프론트엔드·조직 공통 저장소는 참조용이며 변경에는 사용자 승인이 필요합니다.

공통 기준: [CONTRIBUTING.md](https://github.com/won-payday/.github/blob/main/CONTRIBUTING.md), [공통 AGENTS.md](https://github.com/won-payday/.github/blob/main/AGENTS.md). 조직 PR #4 병합 전에는 [기존 Notion 합의](https://app.notion.com/p/4213c9cbb5a480ecaf7df88391ea5bf6)와 최신 팀 결정 및 [개정 PR](https://github.com/won-payday/.github/pull/4)을 참조한다.

## 작업 시작 전 필수 확인 (모든 AI 도구 및 GitHub API 작업)

- 반드시 현재 저장소의 AGENTS.md, 적용 경로의 추가 지침, [팀 컨벤션](https://github.com/won-payday/.github/blob/main/CONTRIBUTING.md), 최신 develop 및 기존 Issue/PR을 조회한다. 접근 불가 시 확인하지 못한 항목을 보고하고 임의의 양식으로 대체하지 않는다.
- Issue 생성·수정 전 [조직 Issue 템플릿](https://github.com/won-payday/.github/tree/main/.github/ISSUE_TEMPLATE)의 해당 YAML을 실제로 읽고 제목 말머리, 필수 항목, WBS 옵션, 라벨, 담당자를 반영한다. 마일스톤·Projects·Development 연결은 실제 설정을 확인하고 미지원 사항을 보고한다.
- PR 생성·수정 전 [조직 PR 템플릿](https://github.com/won-payday/.github/blob/main/pull_request_template.md)을 실제로 읽고 모든 공통 섹션과 해당 조건부 체크리스트를 채운다. 검증하지 않은 항목을 체크하지 않는다. 제목·브랜치·관련 Issue 번호를 대조한다. 다른 사람의 Issue/PR을 임의 수정하지 않는다.
- 기존 승인 범위, 브랜치/커밋/PR 컨벤션, 리뷰·CI 통과 후 병합 규칙을 그대로 적용한다. 최종 보고에 사용한 템플릿과 확인하지 못한 검증을 명시한다.
- 파일 지침 자동 로딩 여부와 무관하게 위 절차를 수행한다. GitHub API/CLI에서 자동으로 템플릿이 채워진다고 가정하지 않는다.

## 작업을 시작할 때

- 현재 체크아웃, 작업 트리, 필요한 원격 기준을 확인합니다. 작업 Issue의 범위·작성자, 연결 Branch, 선행 작업, 최신 승인 결정과 마지막 검증 결과를 읽습니다. 새 Cloud 환경에서는 로컬 변경, 도구 설정과 실행 상태의 지속을 가정하지 않습니다.
- Issue·Branch 작업, 검증 증거 기록 또는 환경을 옮겨 재개할 때는 [작업 절차](docs/workflow.md)의 해당 항목을 읽습니다. 설계·구축·검증에는 [인프라 기준](docs/infrastructure.md)의 해당 환경과 결정만 참조합니다. 팀 규칙은 접근 가능한 저장소 지침·조직 양식·사용자 전달 사항을 기준으로 확인합니다.
- 일반 구현·오류 수정·Cloud 검증은 승인 범위에서 자율적으로 진행합니다. 주요 도구·아키텍처·비용·보안·데이터 정합성·장애 대응·운영/배포 정책, 다른 팀원에게 영향을 주는 변경, 권한·승인 규칙 변경은 사전에 사용자와 협의합니다. 자료가 충돌하면 승인된 결정과 현재 설정을 대조하고, 중요한 충돌은 근거와 추천안을 제시합니다.
- 이전 문서의 Flyway 지침과 최신 팀 결정이 충돌하면 [인프라 기준의 Flyway 미사용 결정](docs/infrastructure.md#확정-설계와-운영-경계)을 적용합니다.

## 보안과 변경 범위

1. 실제 DEV·PRD 서버, 운영 DB, AWS 리소스에 직접 접근하거나 변경하지 않습니다. 실제 Docker Registry Push와 서버 적용·검증은 사용자가 승인된 환경에서 수행합니다. Codex는 적용 명령, 순서, 검증, 복구 방법을 제공합니다. 승인 범위 내 격리된 Cloud 테스트에는 필요한 도구·서비스를 사용할 수 있습니다.
2. 실제 비밀번호, 토큰, 웹훅 URL, SSH 키, AWS 자격 증명을 요청·조회·출력·기록하지 않습니다. 실제 `.env`, `~/.aws`, 개인 키 파일은 읽지 않습니다. Jenkins Credentials·SSM Parameter Store 등은 이름으로만 참조하고 예시는 `CHANGE_ME` 또는 테스트 전용 값을 사용합니다. 실제 금융 개인정보를 Cloud 테스트에 사용하지 않습니다.
3. 포트는 필요한 것만 엽니다. 현재 온프레미스 DEV는 SSH로 접속합니다. PRD는 SSH 22번을 열지 않는 기존 SSM 기준을 적용하고 최종 SSM/Bastion 선택은 AWS 설계에서 결정합니다. PRD DB의 애플리케이션 접근은 WAS 보안 그룹으로 제한합니다. DB 노드 간 Streaming Replication과 승인된 관리·백업 접근은 각각 필요한 권한만 부여합니다. 구체적인 보안 그룹은 AWS 설계에서 결정합니다.
4. 패키지와 Docker 이미지 버전을 고정합니다. 이미지에 `latest`를 사용하지 않고 digest를 검토하며 `linux/amd64`를 기준으로 합니다. 스크립트는 사전 조건, 멱등성, 기존 데이터 보존, 실패 메시지, 재검증 및 복구를 갖춥니다. 데이터·볼륨 삭제와 초기화는 기본 실행에서 제외합니다.
5. Bash는 `#!/usr/bin/env bash`, `set -euo pipefail`과 필요한 한국어 주석을 사용합니다. 변경된 YAML·conf 설정은 변경 이유를 한국어 주석으로 남깁니다. A/B 배포는 한 대씩 배포하고 헬스체크를 거쳐 다음 대상으로 진행하는 방식을 기본으로 검토합니다.
6. DEV와 PRD의 설정·권한·네트워크 차이를 확인합니다. 재사용이 확인된 코드만 공통화하고, 미확정 PRD 설계를 선행 구현하지 않습니다. 실제 서버에서 확인한 재현 가능한 오류 수정이나 수동 설정은 스크립트에 반영합니다.
7. **IAM 권한은 최소로** 씁니다. `*` 권한, `AdministratorAccess`를 제안하지 않습니다.
8. **DB 스키마는 여기서 바꾸지 않습니다.** 스키마는 backend 레포의 JPA 엔티티가 관리합니다(Flyway 미사용). 이 레포의 DB 파일은 컨테이너 구성, 복제 설정, 계정·권한 초기화만 다룹니다.
9. **요청받은 범위만 수정합니다.**

## GitHub와 완료 기준

- 한 번에 Issue 하나를 진행합니다. 연결 계정과 작성자를 확인하고 사용자 작성 Issue만 재사용합니다. 팀원 Issue는 참조합니다. 신규는 조직 양식을 사용합니다. 최신 `develop`에서 `type/#이슈번호-영문설명`으로 작업 Branch를 만들고 실제 Development 연결을 확인합니다. 지원되지 않는 항목은 상태와 사용자 조치를 보고합니다.
- **Commit·Push·PR 생성은 사용자 명시적 승인 후 수행합니다.** `work`와 `main`·`develop`에 직접 Push하지 않습니다. 일반 PR은 `develop` 대상, 기존 PR 양식 및 이슈 연결, 팀 리뷰·CI 통과 후 Squash Merge 및 작업 Branch 삭제 규칙을 따릅니다. 릴리스와 hotfix는 팀 규칙을 확인합니다.
- 브랜치 type은 `feat`, `fix`, `refactor`, `docs`, `chore`, `test`, `hotfix`입니다. 일반 Commit·PR 제목은 `type: 요약 (#이슈번호)`이며 type은 `feat`, `fix`, `refactor`, `test`, `docs`, `style`, `chore`, `db`입니다.
- 변경에 맞는 검증을 수행하고 구현, 문법, Cloud 실행, 실제 DEV·PRD 결과를 구분합니다. 관련 Issue·Branch, 바꾼 파일과 이유, 검증 및 미확인 사항, 환경 영향, 실제 적용·복구 순서, 필요한 인증 참조 이름·포트·권한을 해당하는 범위에서 보고합니다.
