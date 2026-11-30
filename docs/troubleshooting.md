# 인프라 트러블슈팅

**대상** · 유사 장애를 재현하고 복구해야 하는 운영자. 로그는 확인된 문구만 인용합니다. 확인된 원인과 후보를 구분합니다.

## Windows Git Bash와 AWS CLI

| 사례·환경과 증상 | 영향·원인 확인·실패한 접근 | 조치·변경 위치·검증 | 재발 방지·교훈 |
|---|---|---|---|
| AWS 준비 중 `OSTYPE=cygwin`, UCRT64에서 AWS CLI가 `/tmp` JSON 파일을 열지 못함 | 기존 `OSTYPE == msys` 조건을 지나 Windows CLI에 POSIX 경로를 전달. 정확한 원문은 확인 필요 | 로컬 `prd/deploy.sh`의 `cli_path()`를 `command -v cygpath` 기준으로 변경하고 `cygpath -am` 사용. 실제 문법 검사·prepare 성공 | 셸 이름보다 도구 존재로 경로 변환 여부 판단 |
| Python CP949와 UTF-8 충돌 | Windows Python의 기본 인코딩으로 UTF-8 스크립트 읽기 실패. 전체 traceback 미확인 | 파일 편집에 `encoding="utf-8", newline="\n"` 지정. 작업본 `PYTHONUTF8=1`, CLI 텍스트 읽기에 `AWS_CLI_FILE_ENCODING=UTF-8` 적용 | 파일 인코딩, 파이프 문자셋, 줄바꿈을 각각 지정 |
| S3 아티팩트 임시 경로 | S3 업로드 경로도 Windows CLI가 로컬 파일을 여는 경계. 정확한 개별 실패 로그 미확인 | `prd/deploy.sh`의 S3 로컬 업로드 인자도 `cli_path` 사용. 실제 패치 이후 plan·Change Set 성공 보고 | `file://`, 템플릿, 업로드 인자를 한꺼번에 확인. `s3://`는 그대로 유지 |
| 패치 경로와 `MSYS2_ARG_CONV_EXCL` | 자동 변환 제외 설정 하에 패치 파일 인자 접근 문제 보고. Git 오류 원문과 세션별 조건은 확인 필요 | Bash에서 파일을 열어 `git apply --check < "$patch"` 뒤 `git apply < "$patch"`로 전달. 실제 Windows 패치 적용 완료 보고 | 경로를 해석하는 프로그램이 누구인지 먼저 확인 |

## 교육센터 DEV와 릴리스

| 사례·환경과 증상 | 영향·원인 확인·실패한 접근 | 조치·변경 위치·검증 | 재발 방지·교훈 |
|---|---|---|---|
| Docker 소켓 파일 `root:docker`와 공용 그룹 | `permission denied while trying to connect to the docker API`. 프로젝트 그룹 접근과 소켓 권한은 별개. `sudo -n`은 `a password is required` | 승인 계정의 대화형 sudo로 Docker·볼륨 확인. Jenkins의 읽기 전용 Infra mount와 상태 권한은 실제 설정 기준 | 소켓 권한은 호스트 관리 수준. 임의 그룹 추가나 전역 권한 완화 방지 |
| PostgreSQL on LXC | `pg_ctl: could not send stop signal ... Permission denied`, checkpoint 실패와 unhealthy. 초기 Health 대기만 늘려도 해결되지 않음 | 격리 컨테이너 동일 사용자·이미지에서 AppArmor 적용 여부만 바꿔 시그널 실패 재현. PostgreSQL 전용 LXC override로 예외 적용 후 기존 볼륨, pgvector, 앱 계정 확인 | 정확한 AppArmor 차단 규칙은 미확인. 운영 PRD는 별도 정책 적용 |
| Nginx on LXC | `nginx -s reload`에서 `kill(1, 1) failed (13: Permission denied)`. 설정 반영이 막힘 | 공유 배포 락 아래 Gateway 컨테이너만 재생성. 실제 Gateway Health·Swagger HTTP 200 확인 | 전체 재시작을 피하고 bind mount 변경 시 실제 경로와 서비스 단위를 확인 |
| Jenkins 플러그인과 롤백 | 플러그인 다운로드·연쇄 의존성 오류. 로그에는 Folders/Branch API 및 미러 다운로드 실패가 관측됐으며 단일 원인은 미확인 | Jenkins Home 볼륨 유지 후 고정 LTS Digest 컨테이너에서 Login HTTP 200 확인. 별도 배포 흐름에서 WAS Digest 실패 시 이전 이미지 복구 확인 | Jenkins 기동 성공, 플러그인 설치, 앱 롤백을 각각 검증 |
| GitHub Webhook | 서명 검증 없이 외부 요청이 빌드에 연결되면 승인하지 않은 코드를 실행할 수 있음. 특정 오류 원문 미확인 | 내부 Shared Secret 검증 확인. GitHub 실제 전달, LocalXpose 및 신뢰 SHA 게이트는 후속. [배포 절차](education-center.md) | raw body HMAC과 리뷰된 커밋 허용 검증을 분리 |

## PRD bootstrap `public_check` 종료 코드 23

12월 1일 Windows Git Bash에서 `curl: (23) client returned ERROR on write of 20 bytes`, `검증 실패: public_check`, 통합 종료 코드 1을 관측했습니다. 개별 `/healthz`, `/`, `/api/health`는 HTTP 200이었습니다.

1. 최초에는 `grep -q`가 파이프를 일찍 닫는다고 가정했습니다. `grep -F wlp-was-placeholder >/dev/null`로 바꿔 Bash 문법은 통과했지만 동일 오류가 발생했습니다.
2. HTTP 응답 크기와 출력 옵션을 비교했습니다. `curl -o /dev/null`은 HTTP 200과 종료 코드 23을, 출력 파일 미지정은 HTTP 200과 종료 코드 0을 반환했습니다. Windows용 curl의 출력 대상 처리와 관계된 현상으로 확인했습니다.
3. 로컬 `verify.sh`의 `public_ok` 및 HTTPS redirect 검증에서 출력 경로 두 곳을 `-o "$CURL_NULL"`로 바꿨습니다.

```bash
CURL_NULL=/dev/null
if command -v cygpath >/dev/null 2>&1; then
    CURL_NULL=NUL
fi
```

운영자 Windows 작업본에서 전체 종료·재시작 이후 최종 bootstrap **`EXIT_CODE=0`**을 확인했습니다. 위 변경은 운영자 로컬 작업본에 적용돼 있으며 저장소의 구축 코드 동기화는 후속 작업입니다. 장애 구분 시 HTTP 상태와 curl 종료 코드를 함께 확인합니다. [실제 검증 결과](validation-results.md)
