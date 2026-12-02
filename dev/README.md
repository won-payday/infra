# DEV 운영 구성

공용 DEV의 기존 LXC 기동은 `runtime/wlp-dev.sh`, Jenkins 배포는 `runtime/deploy.sh`가 담당합니다. 가동 컨테이너의 Compose 라벨에서 다음 공통 순서를 확인했습니다.

1. `compose.yml`
2. `compose.lxc.yml`
3. `compose.lxc-apparmor.yml`
4. `compose.jenkins-lts.yml`
5. `compose.jenkins-docker.yml`
6. `compose.existing.yml`

각 앱 컨테이너에는 마지막으로 `compose.web.yml` 또는 `compose.was.yml`이 추가됩니다. 기존 LXC용 구성은 외부 볼륨·네트워크와 저장된 배포 상태를 사용합니다. WAS의 운영 override는 Hibernate 스키마를 검증하고 AI를 기본 비활성화합니다.

`bootstrap.sh`와 `runtime/compose.app.yml`은 신규 환경 재현용입니다. `compose.app.yml`은 신규 환경에서 앱까지 기동할 때 선택합니다. 기본 Compose의 stub 설정은 Placeholder 및 복구 경로에 사용합니다.

관리자 공통 Pipeline은 Jenkins에 등록되어 있으며 `runtime/deploy.sh <web|was> <전체 이미지 Digest>`를 호출합니다. 호스트의 환경값, 시크릿, 볼륨, Jenkins Home과 배포 상태는 운영 환경에서 관리합니다.
