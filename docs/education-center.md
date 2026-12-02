# WLP 교육센터 실행 가이드

## 1. Jenkins 자동 배포

| Job | Agent | 브랜치 |
|---|---|---|
| `wlp-dev-backend-deploy` | `built-in` | `develop` |
| `wlp-dev-frontend-deploy` | `built-in` | `develop` |
| `wlp-prd/wlp-prd-was-deploy` | `wlp-prd-release` | `main` |
| `wlp-prd/wlp-prd-web-deploy` | `wlp-prd-release` | `main` |

네 Job은 동일한 관리자 관리 Pipeline을 사용합니다. Poll SCM(`H/2 * * * *`)이 변경을 감지하고, Checkout HEAD와 원격 추적 브랜치 SHA가 일치하면 자동으로 진행합니다. PRD의 README-only 트리는 성공으로 건너뜁니다. 서비스 소스는 Dockerfile 확인 후 `linux/amd64` 이미지로 빌드하고 SHA 태그로 Push한 뒤 Registry Digest를 배포합니다.

- DEV는 `/srv/project/infra/dev/runtime/deploy.sh`로 역할별 배포합니다. PRD는 `/srv/project/infra/wlp-prd-ha/prd/rollout.sh`로 순차 교체합니다.
- PRD는 Jenkins 공통 락 `wlp-prd-rollout`과 AWS SSM 락 `/wlp-prd-ha/app-rollout`을 사용합니다. Health Check 실패 시 이전 Digest로 복구하며, 복구가 불명확하면 기존 AWS 락을 유지합니다.
- GitHub·Docker Hub·PRD AWS 자격 증명은 Jenkins에서 분리합니다. PRD Agent는 전용 라벨과 실행기 1개를 사용합니다.
- 배포마다 Jenkins 입력이나 승인 단계를 거치지 않습니다. 팀의 PR·리뷰·CI 및 DB 변경 승인 절차는 유지합니다. PR 병합 SHA 검증은 향후 개선입니다.
- 실제 검증 범위는 [현황](status.md)을 참조합니다.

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

## 3. Infra GitHub 반영 준비

- 실제 가동 컨테이너의 라벨 7개와 운영 번들의 DEV [Compose 파일 순서](dev.md#구축-순서)가 일치했습니다. Windows PRD 번들과 DEV의 PRD 사본에서 공통 파일 19개가 바이트 단위로 일치했습니다.
- 관리자 관리 STEP 104 Pipeline 원문에서 네 Job의 브랜치·역할, Checkout SHA 대조, PRD README-only Skip, Digest Push·Pull, 배포 스크립트 경로와 인자, PRD Jenkins 락을 확인했습니다. DEV `deploy.sh web|was <전체 Digest>`는 후보 이미지를 로컬에서 찾아 배포 락 아래 교체합니다. PRD `rollout.sh web|was <전체 Digest>`는 AWS SSM 락과 순차 교체를 처리합니다. 운영 코드 PR의 `prd/archive/Jenkinsfile.prd`는 별도 승인 단계가 있던 이전 구성 기록입니다.
- 비밀값, Jenkins Home, 백업, 볼륨, 배포 상태 및 임시 파일은 반영 대상에서 제외합니다. 관련 이슈는 #8·#12·#17을 우선 검토합니다.
