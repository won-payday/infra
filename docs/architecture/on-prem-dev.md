# 온프레미스 DEV · 한 대에서 팀 개발 환경 만들기

**먼저 볼 것** · DEV는 교육센터 Ubuntu LXC 한 대에서 팀의 공용 통합 환경을 제공하기 위한 구성입니다. Docker Compose가 서비스·네트워크·볼륨의 실행 단위를 정의합니다. PRD와는 운영 목적과 장애 허용 범위가 다릅니다.

```mermaid
flowchart LR
  T["교육센터 팀원"] --> G["Gateway Nginx<br/>WEB · API · Swagger"]
  T --> J["Jenkins 내부 접속"]
  T --> F["Grafana 내부 접속"]
  T --> SSH["SSH 로컬 포워딩"]
  G --> W["WEB · app 네트워크"]
  G --> A["WAS · app + data"]
  A --> D["PostgreSQL/pgvector · data"]
  SSH --> L["호스트 루프백 DB 포트"] --> D
  P["Prometheus · app + monitor"] --> A
  F --> P
  J --> R["관리자 승인 Digest 배포"] --> W
  R --> A
```

## 1. 구축을 어떻게 나눴나

1. **기반 점검** · Docker 데몬과 Compose, 공용 디렉터리 권한, 디스크를 먼저 확인했습니다. 기존 설치와 볼륨을 보존했습니다. 공용 프로젝트 그룹과 Docker 소켓 권한은 별개입니다.
2. **DB 먼저** · 고정 PostgreSQL 17 + pgvector 이미지를 준비하고 데이터 볼륨을 분리했습니다. PostgreSQL 기동과 pgvector를 확인한 뒤 다른 서비스를 올렸습니다. 초기화 SQL은 새 데이터 디렉터리에서만 실행되며 기존 데이터를 유지한 재배포와 구분합니다.
3. **앱 경로** · React·Spring Boot 이미지가 준비되기 전 Gateway의 경로를 검증할 수 있도록 WEB/WAS Placeholder를 사용했습니다. WEB은 `app`, WAS는 `app`과 `data`, PostgreSQL은 `data`에 둬 서비스의 연결 범위를 드러냅니다.
4. **운영 도구** · Jenkins Home, Prometheus 기록, Grafana 설정을 데이터 볼륨 또는 설정 파일로 분리했습니다. Prometheus가 내부 WAS Actuator를 수집하고 Grafana가 시각화합니다. 기동과 메트릭 수집은 서비스 별로 확인합니다.
5. **앱 배포** · 관리자 Pipeline이 승인된 `develop`을 체크아웃하고 빌드·테스트, Docker Hub Push, Digest 기반 Compose 교체를 수행합니다. 기존 WAS 실패 이미지에서 이전 이미지 복구를 실서버에서 확인했습니다. 최신 WEB/WAS와 외부 Webhook 자동 배포는 별도 증빙을 봅니다.

## 2. 왜 한 대, 왜 포트를 분리했나

| 구성 | 선택 이유 및 제약 |
|---|---|
| 단일 LXC·Compose | 교육센터 기존 자원을 활용해 통합 검증을 시작할 수 있습니다. 같은 호스트의 컨테이너가 여러 개여도 호스트 장애에 대한 이중화는 생기지 않습니다. |
| Gateway 하나와 팀 할당 포트 | 브라우저는 WEB·API·Swagger를 같은 Gateway로 사용합니다. 호스트 공개 포트와 컨테이너 내부 포트를 분리했습니다. Jenkins·Grafana는 교육장 접근 정책 범위에서 따로 사용합니다. |
| DB 루프백·SSH 터널 | 승인된 팀원이 로컬 포트를 통해 접근할 수 있고, DB를 교육장 네트워크에 직접 게시할 필요가 없습니다. |
| Docker 권한·배포 락 | 소켓 접근은 호스트 제어로 이어집니다. 승인된 관리자와 신뢰한 코드를 통해 실행합니다. 동시에 실행하는 배포와 Gateway 교체는 락으로 조정합니다. |
| LXC 전용 예외 | PostgreSQL 시작 문제는 비교 재현 후 PostgreSQL 컨테이너에 한정해 AppArmor 예외를 적용했습니다. Nginx 시그널 제약은 Gateway만 재생성해 피했습니다. 이 조치는 DEV의 LXC 특성에만 해당합니다. |
| k6 실행 위치 | DEV와 부하 생성기가 같은 머신이면 CPU, 네트워크, 메모리가 경쟁합니다. 로컬 Smoke와 별도 머신에서 측정한 성능 결과를 구분합니다. |

작업본의 구성 파일은 `compose.yml`, LXC·Jenkins·앱 override, `gateway.conf`, 배포 상태를 관리하는 `deploy.sh`·`runtime.sh`, 내부 수집 설정입니다. 운영 중 서버 파일의 최신 버전이 우선합니다. 교육센터 외부에서의 접근, 최신 WEB/FE와 PRD 권한 분리는 사용자 시험 기록이 도착하면 확인합니다.

[팀원 접속·실행 안내](../dev.md) · [교육센터 Jenkins 설정](../education-center.md) · [LXC 장애 대응](../troubleshooting.md)
