# 온프레미스 DEV 구축과 사용

**대상** · DEV 환경을 이용하는 FE·BE 팀원과 구축 운영자. 주소, 승인된 계정, SSH 포트는 내부 안내에서 받습니다. 아래 실행은 실제 서버 관리자가 승인된 작업 창에서 진행합니다.

## 구축 순서

1. 교육센터 Ubuntu LXC에서 Docker·Compose 및 공용 작업 디렉터리 접근 권한을 확인합니다. 기존 디렉터리·볼륨·Docker를 보존합니다.
2. 실제 환경의 승인된 Infra 소스를 공용 정식 경로에 준비하고 `dev/bootstrap.sh check --root /srv/project`로 사전 점검합니다. Docker 소켓 권한과 프로젝트 공용 그룹은 별개입니다. Docker 권한이 없으면 승인된 관리자 경로를 사용합니다.
3. 운영 중인 Compose 파일과 override 순서를 확인합니다. PostgreSQL을 먼저 실행하고 DB Health·pgvector를 확인한 뒤 WEB·WAS·Nginx, Jenkins, Prometheus·Grafana 순으로 올립니다. 기존 가동 서버는 [교육센터 절차](education-center.md)와 운영본을 우선합니다.
4. Gateway와 승인된 Swagger 경로를 확인합니다. 실제 FE·BE는 검토받은 `develop` SHA를 관리자 Pipeline으로 수동 검증합니다. 서비스 재생성을 포함하는 명령은 현재 Docker 볼륨과 배포 상태를 확인한 뒤 사용합니다.

## 팀원이 사용하는 경로

| 목적 | 접근 |
|---|---|
| WEB·API | 승인된 교육장 Gateway URL. FE는 상대 경로 `/api/` 사용 |
| API 명세 | DEV Gateway의 `/swagger-ui/`, `/v3/api-docs`. 설계 명세는 팀이 관리하는 파일을 확인 |
| DB | 승인된 개인 접근 경로와 DB 역할. DB 직접 공개는 보류 |
| Jenkins·Grafana | 승인된 내부 접속 경로. 외부 Webhook 터널은 관리 화면을 전달하지 않음 |

개인 PC의 Git Bash에서 SSH 로컬 포워딩으로 DB를 사용할 수 있습니다. 명령이 실행되는 동안 로컬의 `127.0.0.1:<로컬 포트>`로 접속합니다. 아래 주소·계정·포트는 운영자에게 받은 값으로 바꿉니다.

```bash
ssh -p '<SSH 포트>' -N -o ExitOnForwardFailure=yes \
  -L '127.0.0.1:15432:127.0.0.1:5432' '<계정>@<DEV SSH 호스트>'
```

Spring Boot 개발 환경의 DB URL과 계정은 팀이 승인한 로컬 설정을 사용하고, React는 프로젝트의 lockfile과 테스트 절차를 따릅니다. 공개 개발 문서에는 인증값을 넣지 않습니다.

## 장애·배포 확인

Gateway → WAS → DB Health 순으로 확인하고, Jenkins Job SHA·Digest·상태 파일을 대조합니다. Nginx 설정 변경 시 LXC의 시그널 제한과 배포 락을 포함한 [장애 대응 기록](troubleshooting.md)을 확인합니다. 백업은 최신 운영본에서 승인된 격리 복원으로 검증합니다. [스키마 변경](db-schema-change.md) · [테스트](validation-guide.md)
