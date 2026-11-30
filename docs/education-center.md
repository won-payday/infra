# WLP 교육센터 실행 가이드

현장 작업 순서는 ① PRD Job 등록 및 도구 확인 → ② DEV AI 비활성 설정과 최신 BE·FE 수동 배포 → ③ Webhook 전달 검증 → ④ Infra 반영 대상 확정입니다. PRD 실제 배포는 AWS 초기 검증, HTTPS 및 팀 승인 DDL이 준비된 뒤 별도로 승인합니다.

## 1. PRD Jenkins 일반 Pipeline

### Agent와 Job 설정

1. 기존 Jenkins 컨트롤러의 **Manage Jenkins → Nodes**에서 PRD 전용 실행 노드에 `wlp-prd-release` 라벨을 부여합니다. PRD용 Folder에서 운영자만 Job 설정·실행·재실행 권한을 갖도록 제한합니다.
2. PRD Agent에서 아래를 확인합니다. 기존 DEV용 Jenkins 커스텀 이미지에는 Docker CLI 복사 설정이 있고 AWS CLI 설치는 작업본에서 확인되지 않았습니다. AWS CLI v2를 PRD Agent에 설치하거나 설치된 전용 노드를 사용합니다. 기존 Jenkins 컨트롤러와 Home은 재사용할 수 있습니다. Docker 소켓이 같은 호스트에서는 라벨만으로 DEV와 PRD를 격리할 수 없습니다. 별도 신뢰 경계가 준비되기 전에는 Job 등록과 제한된 도구 점검까지만 진행합니다.
3. PRD Agent의 `/srv/project/infra/wlp-prd-ha`에 최신 HTTP 번들 내용을 관리자 소유, Agent 읽기 전용으로 둡니다. 압축을 새 디렉터리에 풀어 확인한 뒤 이 경로에 연결합니다. 상위 DEV runtime에는 복사하지 않습니다. 번들은 로컬에서 풀었을 때 파일 권한이 소유자 전용일 수 있으므로 Agent가 읽을 수 있게 경로의 그룹/ACL을 지정합니다.

```bash
command -v git bash docker aws python3 awk curl
aws --version
docker version --format '{{.Server.Version}}'
test -r /srv/project/infra/wlp-prd-ha/prd/rollout.sh
test -r /srv/project/infra/wlp-prd-ha/prd/Jenkinsfile.prd
```

**New Item → Pipeline → Definition: Pipeline script**에서 번들의 `prd/Jenkinsfile.prd`를 관리자 Script로 등록합니다. SCM Polling, GitHub hook 트리거, Multibranch는 PRD Job에 설정하지 않습니다. 아래 환경변수는 Job별 Script의 최상위 `environment` 블록에 넣습니다.

| 설정 | PRD WEB Job | PRD WAS Job |
|---|---|---|
| Job 이름 예시 | `wlp-prd-web-deploy` | `wlp-prd-was-deploy` |
| `WLP_RELEASE_ROLE` | `web` | `was` |
| `WLP_STACK_NAME` | `wlp-prd-ha` | `wlp-prd-ha` |
| `WLP_PRD_PROTECTED_MAIN` | `false` | `false` |
| `WLP_PRD_APPROVERS` | 승인자 Jenkins 로그인 ID를 쉼표로 구분 | 동일 |
| `WLP_SLACK_ENABLED` | `false` | `false` |

### Credentials와 최소 IAM

- 번들 그대로 실행하면 Jenkins의 **AWS Credentials** 플러그인이 필요합니다. Script의 `AmazonWebServicesCredentialsBinding`이 PRD Folder의 AWS Credential `wlp-prd-aws`를 승인 이후 배포 단계에만 바인딩합니다. AWS CLI 설치 여부와는 별개입니다. 전용 Agent의 임시 세션/역할을 AWS CLI가 직접 사용하는 구성을 선택하면 해당 바인딩을 관리자 Script에서 교체한 후에는 플러그인이 필요 없습니다.
- 교육센터 PC의 스택 구축용 Access Key와 DEV 자격 증명은 Job에 등록하지 않습니다. 교육센터 IAM 관리자가 PRD 릴리스 권한을 별도로 제공해야 합니다. GitHub 읽기 및 Docker Hub Push도 PRD 전용 Credential을 사용합니다. 번들이 참조하는 `github-pat`, `dockerhub-pat`은 관리자 Script에서 PRD Folder의 전용 ID로 교체하세요. PC에서 생성한 `wlp-prd-pull`은 AWS 노드의 Pull용입니다.
- 번들의 `prd/jenkins-iam-policy.example.json`에서 해당 스택, `AppDeployDocument` 출력, `WebTargetGroup` ARN, 스택별 배포 락 경로를 사용합니다. `ssm:SendCommand`는 해당 문서와 WEB/WAS 4대에만 허용합니다. 실제 인스턴스 ARN 4개를 사용할 수 있으면 태그 조건과 함께 제한합니다. WAS 전용 자격 증명을 따로 발급한다면 WEB 대상 등록·해제 권한은 제외합니다. EC2·CloudFormation 생성, DB 접근, SSM 비밀값 조회, 임의 Run Command 권한은 주지 않습니다. 예제의 조회 권한은 서울 리전으로 제한합니다.
- 자격 증명 적용 확인은 Job과 같은 AWS Credential 바인딩 범위에서 `aws sts get-caller-identity`와 해당 스택의 `cloudformation describe-stacks`로 합니다. 관리자 PC의 성공 결과는 Agent 권한 검증으로 대체할 수 없습니다.

### 첫 Job 실행

- 검토·승인된 최신 `main` HEAD의 40자리 SHA를 `SOURCE_SHA`로 입력합니다. Job은 체크아웃 SHA가 현재 원격 `main`과 정확히 같아야 진행합니다. `main`이 이동하면 새 HEAD 승인부터 다시 확인합니다.
- `DEPLOY_PRD=false`는 Build/Test와 **Docker Hub Push까지** 실행합니다. Job 저장만으로 이미지 Push는 발생하지 않습니다. Dockerfile 테스트가 실패하면 Push도 중단됩니다.
- 스택·HTTPS·DDL 준비 후 `DEPLOY_PRD=true`로 실행하고 Jenkins 승인 화면의 Digest를 검토합니다. WEB과 WAS는 각각 한 노드씩 교체하고 상태를 확인합니다. 실패하면 기존 롤백 경로가 동작합니다. 롤백 결과가 불명확하면 배포 락을 유지하고 두 노드의 상태와 SSM 결과를 확인합니다.

## 2. DEV Spring AI

1. 실제 서버의 `/srv/project/infra/dev/runtime`을 기준으로 현재 WAS Compose 파일, 로드 순서, 배포·복구 경로를 확인합니다. AI 설정은 실 이미지 WAS override에만 추가합니다. Pinned image, DB/JWT의 기존 환경변수와 파일 마운트, Health Check 및 공통 배포 락은 그대로 사용합니다.
2. WAS 환경에 아래 두 항목을 더합니다. 기존 `SPRING_CONFIG_IMPORT=configtree:/run/secrets/`는 그대로 사용합니다. 기본 모드는 호스트 키 파일도 요구하지 않아야 합니다.

```yaml
environment:
  AI_CHAT_PROVIDER: "${AI_CHAT_PROVIDER:-none}"
  OPENAI_MODEL: "${OPENAI_MODEL:-gpt-5-mini}"
```

3. 팀 승인 후에만 활성화용 WAS override에서 기존 Secret 목록에 파일 기반 Secret을 추가합니다. 대상 파일명은 `/run/secrets/OPENAI_API_KEY`입니다. 서버에서 이미 검증된 DB 파일 bind 패턴을 사용하는 경우 OpenAI에도 동일한 읽기 전용 bind와 `create_host_path: false`를 적용합니다. 기존 마운트를 덮어쓰는 `!override` 적용 순서에 주의하세요. CLI의 Secret 파일 UID/GID 설정만 믿지 말고 호스트 파일 권한과 이미지의 실행 UID/GID를 맞춥니다. 키는 Jenkins·Docker Build·환경변수 값·Git에 넣지 않습니다.
4. 먼저 `none` 상태에 키 없이 배포합니다. 기존 배포 명령 `bash /srv/project/infra/dev/runtime/deploy.sh was '<승인된 전체 Digest>'`를 쓰고 Gateway와 WAS DB Health를 확인합니다. 실제로 AI 기능 검증을 시작하기 전에는 임시 더미 파일을 격리 컨테이너에만 마운트하여 읽기만 확인합니다. OpenAI 호출은 실행하지 않습니다.
5. 활성화 후 아래처럼 컨테이너의 기본 실행 사용자로 접근 여부만 확인합니다. 권한이나 파일이 준비되지 않았다면 실행 중인 WAS를 교체하지 않습니다. 배포와 롤백이 같은 설정을 사용하게 하고, 이전 컨테이너에 필요한 키를 롤백 확인 전 회수하거나 덮어쓰지 않습니다.

격리 읽기 검증은 서버에 이미 내려받은 실제 WAS Digest를 사용합니다. 아래 명령은 더미 파일만 마운트하며, 네트워크와 포트를 연결하지 않습니다.

```bash
(
  set -euo pipefail
  image='quipu1/won-payday@sha256:<서버에 있는 승인된 WAS digest>'
  tmp=$(mktemp -d)
  trap 'rm -rf -- "$tmp"' EXIT
  printf '%s' synthetic-only > "$tmp/key"
  chmod 0444 "$tmp/key"
  sudo docker run --rm --pull=never --network none --entrypoint /bin/sh \
    --mount "type=bind,src=$tmp/key,dst=/run/secrets/OPENAI_API_KEY,readonly" "$image" \
    -ec 'test "$(id -u)" -ne 0 && test -r /run/secrets/OPENAI_API_KEY && test -s /run/secrets/OPENAI_API_KEY'
)
```

실제 활성화 뒤에는 실행 중인 WAS를 확인합니다.

```bash
sudo docker exec wlp-dev-was-1 /bin/sh -ec '
  test "$(id -u)" -ne 0
  test -r /run/secrets/OPENAI_API_KEY
  test -s /run/secrets/OPENAI_API_KEY
'
```

## 3. LocalXpose와 GitHub Webhook

1. 검토된 최신 `develop`을 현재 DEV 관리자 Job에서 먼저 수동 배포합니다. Backend #59와 Frontend #29의 Merge 상태를 확인하고, 병합됐다면 해당 변경이 포함된 SHA를 기록합니다. 수동 WEB/WAS 배포 성공과 상태 파일을 확인한 뒤 Webhook을 연결합니다.
2. LocalXpose의 공개 HTTPS URL은 기존 서명 검증 경로 **하나만** 전달하도록 구성합니다. 내부 origin은 기존에 경로 제한이 적용된 Gateway/relay를 사용합니다. 포트 전체가 전달되거나 다른 경로도 열리는 설정이라면 연결을 보류합니다. Jenkins UI·Login·API, DB 5432, Grafana는 교육장 내부 정책대로 두고 터널에 연결하지 않습니다.
3. Backend와 Frontend GitHub Webhook의 Payload URL을 해당 경로로 지정하고 `application/json`, Push 이벤트, 기존 공유 Secret을 사용합니다. 기존 검증기는 JSON을 파싱하기 전에 raw body에서 `X-Hub-Signature-256`의 HMAC을 확인해야 합니다. Ping, 다른 브랜치·저장소, 삭제/강제 Push, 재전송된 delivery ID는 배포를 유발하지 않아야 합니다. LocalXpose URL이나 Secret 값을 Git에 기록하지 않습니다.
4. **서명 성공은 전달 출처 확인입니다.** 브랜치 보호가 없으므로 관리자 승인 전에는 이벤트를 알림·대기열로만 사용합니다. 무인 트리거를 허용하려면 저장소·`refs/heads/develop`·`after` SHA를 검증하고, 저장소 외부의 관리자 승인 목록과 정확히 일치할 때만 Checkout/Build하도록 해야 합니다. 실행 SHA가 승인 SHA 또는 원격 브랜치에서 벗어나면 중단합니다. 이 게이트가 없다면 기본 GitHub hook 빌드 트리거와 SCM Polling은 끄고 수동 배포를 유지합니다.
5. 검증 순서는 GitHub Recent Deliveries의 Ping → 다른 브랜치가 Job을 실행하지 않는지 확인 → 유효하지 않은 서명과 공개 URL의 일반 경로 차단 → 승인 SHA 이벤트 정확히 1회 → Redelivery 중복 방지입니다. GitHub 응답 코드, delivery ID, Jenkins Job 번호와 SHA만 기록합니다.

## 4. Infra GitHub 반영 준비

| 기준 | 반영 검토 대상 |
|---|---|
| 실제 DEV 서버 `/srv/project/infra` | `dev/bootstrap.sh`, `dev/runtime/`의 실제 Compose 및 Jenkins override, `Dockerfile.jenkins`, `deploy.sh`, `runtime.sh`, `wlp-dev.sh`, `gateway.conf`, 실제 적용 중인 모니터링 설정 |
| 실제 Webhook 설정 | Gateway/relay의 경로 제한과 서명 검증 코드, 검증 방법. 공개 URL·Shared Secret·Jenkins 구성 전체 제외 |
| 최신 HTTP HA 번들 | `prd/stack.yml`, `prd/deploy.sh`, `prd/verify.sh`, 기존 HA·롤아웃 코드와 `prd/Jenkinsfile.prd`, `prd/jenkins-iam-policy.example.json`. 기준 브랜치에 없는 파일만 반영 |
| 기존 문서 | DEV 접근과 Swagger, 수동 승인·Webhook 정책, PRD HTTP → HTTPS, Windows IAM 사용자 CLI 인증, 예산 $150 및 Billing/Budget 권한 미확인을 실제 상태에 맞게 갱신 |

실서버 파일을 별도 스테이징으로 복사해 Git 작업본과 diff를 확인합니다. 기존 Cloud DEV 번들로 서버 파일을 덮어쓰지 않습니다. 상태 디렉터리, 백업·볼륨, Secret, 실제 계정 정책/토큰, Jenkins Home, 테스트 이미지·압축본은 제외합니다. DEV 배포 변경은 기존 Infra #8/#12 범위를 대조해 중복을 피하고, PRD는 기존 팀 Issue에 포함되는지 확인한 뒤 별도 승인 절차를 따릅니다.
