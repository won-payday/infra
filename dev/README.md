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

## DEV 상시 회원가입 환경변수 (#28)

[백엔드 상시 가입 구현](https://github.com/won-payday/backend/pull/168) 및 [pack 등록](https://github.com/won-payday/backend/pull/173)이 포함된 호환 이미지에서만 적용합니다. `runtime/compose.was.yml`의 마지막 WAS override에 기존 호스트/Compose 입력값을 전달합니다. 값 미설정 또는 빈 값은 백엔드 기본값과 동일한 OFF/0입니다. 실제 금융 원천 및 운영 승인 전 기본값을 유지합니다.

| 환경변수 | 미설정/빈 값 | 승인 후 의미 |
| --- | --- | --- |
| `APP_SIGNUP_ENABLED` | false | 가입 ON |
| `APP_SIGNUP_ROLLING_ENABLED` | false | 날짜별 등록 pack 사용 |
| `APP_SIGNUP_ACCESS_CONTROLS_APPROVED` | false | 접근 및 AI 비용 통제 실검증·승인 확인 |
| `APP_SIGNUP_MAX_ACCOUNTS` | 0 | DB 전체 가입 정원(승인된 양수) |
| `APP_SIGNUP_MAX_ATTEMPTS_PER_MINUTE` | 0 | WAS별 분당 가입 요청 한도(승인된 1~1000) |
| `APP_SIGNUP_MAX_IN_FLIGHT` | 0 | WAS별 동시 가입 처리 한도(승인된 1~64) |

### 적용 및 되돌리기

1. 운영 담당자가 실제 DEV의 마지막 WAS Compose override, 호스트 기동과 Jenkins에서 사용하는 영속 런타임 환경값의 입력원 및 우선순위를 확인합니다. 두 경로에 동일한 승인값을 공급합니다. Compose의 프로젝트 디렉터리는 runtime이지만 실제 환경 파일 경로·셸 변수 override·권한은 서버에서 대조합니다. 사용자 PC의 일회성 export 또는 Jenkins Job의 일회성 값만으로 지속된다고 가정하지 않습니다.
2. [BE #149 운영 게이트](https://github.com/won-payday/backend/blob/develop/docs/api/SIGNUP_IMPLEMENTATION.md), [BE #70 DB 보존](https://github.com/won-payday/backend/issues/70), [BE #161 인수](https://github.com/won-payday/backend/issues/161)를 확인합니다. 원천 승인, pack 포함 최신 digest, DB 공통 마스터/스키마·권한, Gateway 접근/직접 WAS 우회 방지 및 요청 제한, AI 비용 상한·중단 절차 검증과 정원/한도 승인이 먼저입니다. 승인 플래그 자체는 Gateway나 비용 통제를 구현하지 않습니다.
3. 승인된 DEV 런타임 값에만 세 flag를 true 및 승인된 세 한도 값을 주입합니다. AI 공급자, 키, DB, JWT 등 기존 환경값 및 configtree는 유지합니다. 기존 정상 설정과 이미지 digest를 보존하고 Jenkins/호스트의 기존 배포 락 및 순서를 사용합니다. `runtime/deploy.sh was <승인된 전체 이미지 digest>`는 기존 가동 환경의 digest 배포 경로입니다. 최초 기동은 기존 호스트 기동 경로를 따릅니다. 설정 변경은 WAS 재생성 후 반영되며 단순 restart로 반영되었다고 가정하지 않습니다.
4. 실제 Compose 조합의 WAS 환경변수 여섯 항목만 미설정/승인값 케이스로 확인합니다. 전체 `docker compose config`, inspect, env, 시크릿, 인증 정보를 로그/메시지에 남기지 않습니다. WAS health, FE 신규 가입·자동 로그인·분석·모의 실행, 429/503 및 기존 로그인, Jenkins 재배포/호스트 재기동 후 설정 유지 확인. 전체 DB 복원 또는 기존 가입자 삭제는 하지 않습니다.
5. 승인 철회, 시연 종료 또는 장애 시 가입 flag와 접근 승인 flag를 false, 한도를 0으로 복구하고 이전 호환 환경값/정상 이미지로 WAS만 재생성합니다. 기존 이미지 롤백이 환경값을 자동으로 되돌리는 것은 아닙니다. 기존 고객·발표 계정 로그인 및 DB/실행 이력 보존 확인. PRD에는 이 DEV override를 적용하지 않습니다.

이 설정은 환경변수 전달 계약만 제공합니다. 실제 접근·비용 승인, 서버 설정/배포 및 시연 통합 검증은 별도이며 이 PR에서 실제 활성화하지 않습니다.

## DEV 신규 약관 환경변수 (#28 / BE #139)

[백엔드 약관 계약](https://github.com/won-payday/backend/blob/develop/docs/api/TERMS_CONTRACT.md)과 [FE 연동 PR #105](https://github.com/won-payday/frontend/pull/105), [FE 회귀 PR #106](https://github.com/won-payday/frontend/pull/106)이 포함된 호환 이미지에서 사용합니다. 기존 상시 가입과 동일한 마지막 WAS override의 호스트 런타임 전달 방식이며 가입 flag와 별개입니다.

| 환경변수 | 기존 demo-v1 유지 예시 | 신규 계약 ON 예시 |
| --- | --- | --- |
| `APP_MYDATA_MOCK_ENABLED` | true | true |
| `APP_MYDATA_TERMS_CONTRACT_ENABLED` | false | true |
| `APP_MYDATA_MOCK_TERMS_VERSION` | demo-v1 | demo-v2 |
| `APP_MYDATA_MOCK_CONSENT_VALIDITY_SECONDS` | 기존 정상 운영값 | 승인된 양수 초 |

**네 변수 모두 `${VAR:?Set VAR}`로 필수 입력**합니다. 하나라도 미설정/빈 값이면 Compose 치환이 실패합니다. 기존 가입 6개만 기본 OFF/0을 유지합니다. 필수 입력은 약관 ON을 강제하는 것이 아니므로 기존 계약 유지 시 flag를 명시적으로 false로 설정합니다. 기존 모의 조회가 동작하는 환경에서 false/빈 값/0으로 조용히 덮어쓰면 MockMydataPolicy가 503을 반환할 수 있습니다.

신규 계약 ON은 모의 조회 ON, demo-v2, 승인된 양수 유효기간(최대 31536000초)을 함께 요구합니다. 86400은 24시간의 CI 예시이지 이 PR에서 확정한 운영값이 아닙니다. 기존 demo-v1은 신규 flag=false 및 기존 정상 유효기간을 유지합니다. 필수 치환은 값의 존재만 검사하므로 잘못된 조합이나 0/범위 초과를 별도로 검사합니다. 사용자 결정은 현재 구현 방향을 유지하는 것이며 기관 명칭·문안 사용 승인, 보유/파기 및 문의·철회 경로, 유효기간과 운영 승인은 별도로 확인합니다.

### 적용 및 되돌리기

1. 실제 DEV의 마지막 WAS override와 Jenkins/호스트 공통 영속 입력원·우선순위를 확인합니다. Compose 치환은 셸 환경과 Compose의 .env/명시적 환경 파일 등에서 값을 찾으며 서비스의 env_file이나 컨테이너 안의 값 자체를 치환 입력으로 사용하지 않습니다. environment 매핑이 기존 env_file/이미지/프로필 설정을 덮어쓸 수 있으므로 **현재 정상 모의 조회 설정을 확인하여 네 값을 먼저 이관**합니다. 신규 약관 flag가 기존 환경에서 없고 실제 계약이 OFF이면 명시적으로 false를 공급합니다. AI 설정도 실제 운영본을 보존하며 이 PR의 AI 설정으로 실제 운영값을 덮어쓰지 않습니다. 실제 서버 설정 파일과 비밀값은 레포에 커밋하지 않습니다.
2. 기존 정상 이미지 digest와 런타임 설정을 보존합니다. 아래 사전 검사를 **Jenkins 배포 및 호스트 기동 양쪽의 실제 입력 환경에서, 기존 정상 컨테이너를 변경하기 전** 수행합니다. 신규 계약 OFF로 기존 로그인·기관 연결을 먼저 검증하고, 활성화는 네 문안 및 유효기간·운영 정책 승인, FE 호환, GPT 안내와 승인된 OpenAI 공급자/모델/전송 정책 일치 확인 후 네 값을 함께 변경합니다. AI 설정·등록표는 이 변경에서 다루지 않습니다. 승인 전 AI OFF 격리 약관 검증만 가능하며 GPT 문안으로 동의받은 환경에서 Gemini를 호출하지 않습니다.
3. 사전 검사 성공 후에만 기존 Jenkins/digest 배포 및 락 경로로 WAS만 재생성합니다. 단순 restart로 환경변수가 반영되지 않습니다. 실제 적용 전 진행 중 분석·실행을 정리하고 구·신 WAS 계약을 혼용하지 않습니다. PostgreSQL·WEB·가입자·영구 계획/거래 기록·볼륨은 유지합니다. 약관만을 위한 DB 초기화 또는 변경 SQL은 필요하지 않습니다.
4. WAS health와 네 비기밀 설정의 실제 반영을 확인합니다. 신규 ON 상태에서는 인증 후 `GET /api/v1/consents/documents`의 enforced=true와 네 문서의 버전, 서비스 우선 접수 및 세 기관 현재 상태 ACTIVE/ready, 금융정보 연결·최초 설정을 검증합니다. 기존 demo-v1 계정의 재동의 및 문서 변경 시 명시적 재동의, 기존 이력 보존, Jenkins 재배포 후 동일 설정 유지도 검증합니다. 철회는 BE API 검증과 FE 철회 UI 제공 여부를 구분합니다.
5. 장애·승인 철회 시 이전에 보존한 **네 값 전체와 호환 이미지·Compose 설정**을 복구합니다. 기존 v1/v2 증빙 효력이 다르므로 승인된 복구/재동의 절차를 따르고 증빙을 삭제하지 않습니다. 모의 조회를 사용하던 환경에서 단순히 모든 값을 false/0으로 바꾸지 않습니다. 이미지 롤백만으로 환경값이 자동 복구되지는 않습니다. PRD에는 적용하지 않습니다.

### 배포 전 사전 검사 (운영 담당자 수행)

- 실제 배포에 사용하는 동일 프로젝트명/디렉터리/Compose 파일 순서(위 공통 6개와 마지막 WAS override, 추가 운영 override가 있으면 그 파일도 포함), 승인된 `WLP_WAS_IMAGE` 및 기존 비밀 참조·영속 입력원으로 `docker compose ... config --quiet`를 실행합니다. 호스트 전체 기동은 WEB override와 실제 WEB 이미지도 포함한 동일 조합으로 검사합니다. `...`는 위의 실제 Compose 옵션 전체를 의미하며 그대로 실행하는 명령이 아닙니다. 검사 실패 시 배포/기동을 실행하지 않습니다.
- 최종 렌더링된 WAS environment에서 위 네 항목만 비교합니다. 기존 DEV 모의 조회는 true, 신규 flag는 명시적 true/false, flag=false이면 demo-v1 유지, true이면 demo-v2, 유효기간은 승인된 1~31536000 범위의 정수여야 합니다. 기존 정상 운영값 또는 승인된 신규 값과 모두 일치하는지 확인합니다. 셸 입력만 확인해서는 최종 override 결과를 보장하지 않습니다. 전체 `docker compose config`/inspect/env/비밀값은 로그나 메시지에 출력하지 않습니다.
- 격리된 동일 Compose 조합에서 네 변수 각각의 미설정 및 빈 값, 기존 demo-v1, 신규 demo-v2, 잘못된 flag/버전/기간 조합을 검증합니다. 필수 치환은 미설정/빈 값만 차단하므로 잘못된 비어 있지 않은 조합은 위 운영 검사에서 차단합니다. 실제 운영 환경의 값을 지우거나 바꿔 테스트하지 않습니다.
- `deploy.sh`는 후보 배포 전에 pending을 기록하며 자동 복구도 동일한 WAS override를 사용합니다. 치환 오류가 컨테이너 교체를 막더라도 pending이 남거나 복구가 실패할 수 있으므로, **deploy.sh 또는 호스트 기동 호출 전에 사전 검사**를 수행해야 합니다. 오류 후에는 이전 호환 Compose와 입력값을 먼저 복원하고 기존 락/복구 절차를 사용합니다. 상태 파일을 수동 삭제/초기화하지 않습니다. 이 PR은 배포 스크립트와 자동화 구조를 변경하지 않으며, 사전 검사 자동화나 실제 롤백 보장은 별도 검증 범위입니다.
- #29는 촬영 전 Draft를 유지합니다. 선행 #22를 먼저 develop에 병합한 뒤 #29를 최신 develop 대상으로 전환하고 diff가 의도한 두 파일만 포함하는지 확인합니다. squash 병합으로 조상이 달라진 경우 기존 팀원 브랜치에 병합하거나 강제 push하지 않고 안전한 새 작업 브랜치/PR 방식으로 조율합니다. 실제 DEV 입력 경로 확인과 리뷰·CI 성공 전 병합/적용하지 않습니다.

[BE #139](https://github.com/won-payday/backend/issues/139) · [#120](https://github.com/won-payday/backend/issues/120) · [#70](https://github.com/won-payday/backend/issues/70) · [#161](https://github.com/won-payday/backend/issues/161). 실제 DEV 값 변경, 활성화, 서버 재생성 및 통합 테스트는 이 PR에서 수행하지 않습니다.

## 12/09 관리자 SSE 적용 (#32)

사용자가 적용에 필요한 승인을 받았다고 전달했습니다. 승인 원문/승인자, 실제 배포 대상과 실부하 결과는 별도 기록합니다. 기존 운영 환경 변경은 호스트 담당자가 수행합니다. 이 작업은 DEV용이며 PRD는 변경하지 않습니다. 기준은 #22의 LXC 단일 WAS 구성 및 #29의 WAS override이며 실제 가동 호스트와 일치하는지는 적용 전 확인합니다. PRD의 두 WAS/ALB는 별도 검증 대상입니다.

### 변경 및 사전 조건

- BE [#221](https://github.com/won-payday/backend/pull/221)의 `/api/v1/internal/admin/events`, APP_ADMIN_SSE_ENABLED/APP_ADMIN_SSE_APPROVED(둘 다 기본 false) 전달. 기존 호스트의 관리자 승인·인증·행사 및 비밀 주입 경로를 유지합니다. 별도 Redis/DB 테이블/포트 없음. PostgreSQL 전용 연결 1개/WAS, 유휴 5초 keepalive, 5분/행사 상한, 4 스트림/WAS 후보. DB primary/연결 예산 확인 필요.
- DEV Gateway의 정확한 events 경로에 HTTP/1.1, Connection 빈 헤더, buffering/cache/gzip OFF, 40초 read timeout, 30초 send timeout, upstream 재시도 OFF만 적용. Host/forwarded headers와 기존 API/WEB/Jenkins 라우팅 유지. 현재 TLS 종료 지점/신뢰 프록시를 실제 확인해야 합니다. `$scheme`을 무조건 https로 바꾸거나 외부 X-Forwarded-Proto를 신뢰하도록 우회하지 않습니다. 승인된 HTTPS 출처 및 관리자 인증이 기존에 정상이어야 합니다. 별도 외부 프록시/터널이 있으면 그 구간의 버퍼링/idle timeout도 확인합니다.
- FE [#295](https://github.com/won-payday/frontend/pull/295): DEV Jenkins 지속 환경에 `WLP_DEV_ADMIN_CONSOLE_ENABLED`, `WLP_DEV_ADMIN_SSE_ENABLED`를 전달하는 build arg. 기존 관리 콘솔=true와 SSE=false의 polling 경로를 먼저 확인; SSE 승인 환경에서만 둘 다 true. WEB 런타임 환경변수만 변경해도 Vite 정적 파일은 바뀌지 않습니다. 실제 Jenkins Job 입력원이 무엇인지는 인프라 담당자가 확인합니다.

### 승인된 DEV 호스트에서 적용 순서 (실행 전 점검)

1. #22 → #29 → #32 인프라 diff 및 최신 BE/FE 기능 PR 검토·CI·승인 후 작성자 병합. #32는 #29 의존 PR이므로 선행 병합 및 최신 develop 전환 후 diff 재확인. 자동 배포 트리거·현재 이미지/호환 운영 설정 및 외부 HTTPS 라우팅을 확인합니다. 현재 운영 변경/실제 DB/계정 접근 없음.
2. 격리/승인된 DEV에서 **기존** WAS/WEB 이미지 digest 및 운영 설정을 보존합니다. 호스트/Jenkins가 실제 사용하는 Compose 입력원에 두 BE flag만 우선 false로 등록합니다. 실제 공통 6개 + 마지막 WAS override 조합 및 추가 운영 override를 포함한 `docker compose ... config --quiet` 실행(위 기존 DEV 문서의 실제 파일 목록 사용). 렌더링된 SSE 두 flag만 확인하고 전체 env/config/inspect를 출력하지 않습니다. 호스트의 기존 관리자 flag/secret/AI/DB/약관 값 보존을 확인합니다. Compose 파일에 없는 기존 운영 환경을 덮어쓰지 않습니다.
3. Gateway 후보 파일을 현재 가동 컨테이너의 동일 mount 경로에 안전하게 준비하고 승인된 담당자가 `docker exec wlp-dev-nginx-1 nginx -t`로 검사합니다. 실패하면 기존 정상 파일 복구 후 중단. 성공 시 `docker exec wlp-dev-nginx-1 nginx -s reload`로 반영하고 기존 웹·/api/health·인증 회귀 확인. 실행 컨테이너 이름이 다르면 확인 후 실제 이름 사용. nginx -t가 실행 중 mount의 후보를 검사하는지 확인하고 전체 구성 덤프 금지.
4. 두 기능 PR 포함 호환 이미지의 배포는 기존 Jenkins/락/health/digest 경로로 진행합니다. 승인된 격리/DEV 검증 구간에서 BE의 두 runtime flag=true를 영속 입력원에 등록하고 기존 `deploy.sh was <승인된 전체 이미지 digest>` 경로를 이용(호환 이미지 Pull 및 상태 점검 선행). WEB은 Jenkins의 지속 두 빌드 flag=true로 새 이미지 빌드 후 기존 WEB digest 배포. 실제 환경 변경은 담당자만 수행. 사용자 승인과 별개로 300명 부하·운영 보안 검증 완료 전 공개 행사 전체 활성화 금지.
5. 승인된 HTTPS /admin에서 자격을 기존 UI에 직접 입력(토큰을 채팅/CLI URL에 넣지 않음). 브라우저 Network에서 GET events 200 text/event-stream, ready/keepalive 및 변경 invalidate가 프록시 버퍼 없이 전달되고 목록이 갱신되는지 확인합니다. 인증 누락/만료, 탭 전환/확인창/연결 종료, 409/429/503, 재배포 및 fallback 확인. 실제 원장/AI 호출 없이 합성 가입자·모의 데이터만 사용. DEV 단일 WAS 결과와 두 WAS 격리/PRD 결과를 구분하고 300명·6페이지 이상·관리자 1~2명 10분 비교 부하/승인 증빙을 #32에 기록합니다. 동시 변화에서 최소 9초 갱신 제한 후보는 p95 2초 보장이 아닙니다.

### 복구

운영 이상 시 기존 관리자 콘솔을 끄거나 인증을 완화하지 않습니다. 승인된 BE 입력원에서 SSE enabled/approved=false로 되돌리고 호환 WAS 재생성(단순 restart로 환경 갱신되지 않음). 기존 FE의 polling fallback 확인 후 지속 Job SSE=false 및 console=true로 새 WEB 빌드. 필요 시 기존 검증 이미지 digest·Gateway 정상 설정 복구 및 nginx -t/reload. 변경 전에 보존한 값과 기존 Jenkins/배포 락/롤백 경로 사용, DB 초기화/상태 파일 삭제 금지. 실제 호스트에서 적용·검증·복구한 기록은 현재 없습니다.

### #221 리뷰 후속: 전용 PostgreSQL 연결 및 429/슬롯 반환 사전 확인

DriverManager 전용 세션은 Spring의 최종 `spring.datasource.url` 및 username/password 참조와 URL의 JDBC 옵션을 사용합니다. Hikari 전용 data-source-properties, SSL 설정, 별도 인증 방식 및 pool의 init SQL을 자동 상속하지 않습니다. 저장소 #33의 DEV override는 내부 PostgreSQL 서비스의 고정 JDBC URL(추가 SSL query 옵션 없음)을 지정하지만, 실제 추가 override/configtree/외부 환경까지는 확인하지 못했습니다. 승인된 호스트 담당자는 **비밀값과 전체 JDBC URL/전체 env/inspect/config를 출력·공유하지 않고** 아래 확인 결과만 기록해야 합니다.

| 확인 항목 | 통과 기준 | 현재 상태 |
|---|---|---|
| 최종 JDBC 옵션·인증 | 실제 Hikari 경로와 LISTEN 연결의 DB/primary·SSL mode/인증·서버 인증서 검증 정책 동일 또는 팀이 명시 승인한 동등 보안. 필요한 Hikari 전용 옵션이 있다면 BE에 별도 안전한 전달 계약을 보완하고 재검증. SSL을 낮추거나 인증 경계를 우회하지 않음 | 미확인 |
| 연결 예산 | 실제 max_connections, reserved connections, 역할 연결 한도, 모든 WAS Hikari pool 상한·현재/피크, 관리/백업/복제/여타 연결과 안전 여유 합산. SSE 활성 WAS마다 전용 1개 추가, DEV 단일 WAS +1, 두 WAS +2. 피크에도 연결 부족/업무 지연 없이 승인된 여유 확보 | 미확인 |
| 연결 대상/자원 | 승인된 primary에서 전용 연결의 LISTEN/NOTIFY, SSL/인증 및 connectTimeout/socketTimeout(코드 기본 3/5초, JDBC URL 덮어쓰기 여부 포함) 확인. 종료·장애·failover·재배포 시 회수/재연결. 운영 DB 데이터 변경 금지 | 미확인 |
| 스트림 슬롯 | 유휴 keepalive 5초, 최대 4 스트림/WAS. 합성 클라이언트 4개 연결→5번째 명시 코드 ADMIN_SSE_STREAM_LIMIT 429→탭 종료/새로고침 후 슬롯 회수 실측 및 정상 연결 복구. 15~30초 FE backoff 동안 polling 유지. 실제 TCP/프록시 종료는 5초 반환 보장 아님 | 미확인 |
| 공통 GET 한도 | 인증된 GET 120/min/WAS(스트림·세션·목록 포함), Gateway 전역 한도 유지. ADMIN_RATE_LIMIT 또는 미확인 429는 FE 자동 중지, 슬롯 전용 429만 fallback. 300명/6페이지 SSE 및 장애 복구의 9초 하한, 1~2 관리자·최초/수동 조회·재연결 포함 10분 비교 부하. 전체 요청 수/429·실제 지연 및 원장 불변 확인 | 미확인 |

읽기 전용 DB 상태 측정은 담당자가 승인된 접속 환경에서 수행하고, 집계값만 남깁니다. 예: `SHOW max_connections;`, `SHOW superuser_reserved_connections;`, `SHOW reserved_connections;`(지원 버전 확인), `SELECT count(*) FROM pg_stat_activity;`. 승인된 앱 역할의 연결 한도와 pool 실제 상한도 별도로 확인합니다. 연결별 사용자/주소/쿼리·DB 자격은 수집·공유하지 않습니다. SSL을 요구하는 환경은 전용 연결의 실제 SSL 상태 및 인증서 검증 설정을 담당자가 확인합니다(연결별 민감정보를 보고하지 않음). 단순 현재 연결 수만으로 피크 안전 여유를 확정하지 않습니다.

운영 활성화 조건: 위 표의 결과와 승인자/일시, 테스트 시점/대상(DEV·PRD 구분), 부하 증빙을 #32/#33에 기록. 하나라도 미확인 또는 불일치라면 두 SSE flag는 false 유지하고 기존 polling 사용. #33에서는 Hikari/SSL 설정 변경·DB 재기동·비밀 조회·실제 호스트 실행을 하지 않습니다.

## 관리자 최초 인증 설정 등록 (#32, SSE와 별개)

SSE 플래그만으로는 관리자 인증이 활성화되지 않습니다. BE의 `AdminAccess`는 승인·HTTPS origin·서로 다른 canonical 32바이트 base64url 43자 키·최대 24시간 UTC 행사 기간을 모두 검증합니다. 기존 실제 관리자 설정이 있으면 새 파일/키를 생성하지 않고 운영 담당자와 기존 입력원을 확인합니다. 이 절은 기존 인증이 아직 설정되지 않았을 때의 선택 경로입니다.

1. 실제 운영 중인 호스트 및 Jenkins의 배포 경로가 이 PR의 runtime.sh와 일치하는지 확인합니다. #22/#29 선행 및 기존 정상 DB/AI/JWT/약관/가입·Gateway 설정을 보존합니다. DEV 서버의 승인된 SSH 터미널에서 기존 시크릿 디렉터리 소유자로 실행(기본 0700 경로 `/srv/project/.wlp-dev-secrets`, 실제 override 확인). 사용자 PC가 아니라 호스트에서 등록합니다.
   ```bash
   # 실제 승인된 UTC 시작/종료로 바꿉니다. 최대 24시간, 현재 시각 포함.
   cd /srv/project/infra
   python3 dev/runtime/register-admin.py \\
       --origin https://wonpayday.site \\
       --starts-at '<YYYY-MM-DDTHH:MM:SSZ>' \\
       --ends-at '<YYYY-MM-DDTHH:MM:SSZ>'
   ```
   이미 생성한 DEV 전용 두 키를 숨김 입력 프롬프트에서 각각 붙여 넣습니다. 키를 명령 인자, GitHub, Jenkins 환경변수, 콘솔 로그, 채팅에 넣지 않습니다. 파일은 기존 0700 시크릿 경로의 `admin.properties`(0444, 실제 WAS 비루트 사용자 읽기 전용 bind)로 원자적 신규 등록됩니다. 기존 파일은 덮어쓰지 않습니다. helper는 키/기간 형식만 검사하며 팀 승인·기존 다른 자격과의 중복·실제 TLS/보안은 별도입니다. 최초 등록은 고정 지급 대상 비움·학생 지급 OFF(기존 승인된 대상/학생 지급 설정은 삭제하지 않고 별도 이관). 서버는 기존 금융/소유자 검사를 유지합니다.
2. 승인된 호스트 수동 기동과 **BE Jenkins 배포 프로세스의 지속 셸 환경**에 동일하게 `WLP_DEV_ADMIN_PROPERTIES_FILE=/srv/project/.wlp-dev-secrets/admin.properties`(실제 시크릿 경로 사용)를 등록합니다. 비밀값이 아닌 파일 경로입니다. 단순 Compose .env 입력만으로는 runtime.sh 분기를 활성화하지 않습니다. 별도 파일이 명시되면 기존 WAS override 뒤에 compose.admin.yml만 추가하며, 미설정이면 기존 배포와 동일합니다. DB configtree를 그대로 유지합니다. 실제 파일을 Docker 데몬이 볼 수 있는지, 마운트 후 후보 이미지의 비루트 사용자가 읽을 수 있는지 확인(값 출력 금지). 동일 app.admin.* 또는 APP_ADMIN_* 환경값이 이미 있다면 충돌/우선순위를 확인 후 기존 승인값을 보존합니다. 원래의 SSE 두 flag는 별도 호스트 설정을 그대로 사용합니다.
3. 실제 전체 Compose 조합 + 관리자 overlay의 `config --quiet` 및 파일 읽기 가능 여부(승인된 후보 digest에서 네트워크 없는 읽기 검사)를 **교체 전에** 확인합니다. 기존 배포 락/상태·승인 digest를 사용하여 WAS만 재생성합니다. 기존 runtime/deploy.sh는 후보/롤백 모두 동일 입력을 쓰므로 잘못된 경로/설정이면 복구도 실패할 수 있습니다. 입력 검증/정상 설정 보존 후 적용합니다. 이미 승인된 FE Jenkins 플래그가 반영된 HTTPS /admin에서 APP_ADMIN_TOKEN으로 직접 인증합니다. 행사 기간 경과 시 인증은 자동 중지됩니다. 먼저 인증/조회 및 기존 고객 기능을 확인하고, 이후 승인된 SSE 설정과 실부하를 검증합니다.
4. 운영 중단/복구 시 BE Jenkins 및 호스트 양쪽에서 WLP_DEV_ADMIN_PROPERTIES_FILE을 해제하고 기존 인증 입력도 OFF 확인 후 WAS만 정상 설정으로 재생성합니다. 파일·DB·상태 파일을 삭제하지 않습니다. 승인된 기간 변경이나 키 교체는 기존 파일 보존·양쪽 입력 정합·승인 후 별도 안전한 교체 절차가 필요합니다. WEB은 기존 설정과 빌드 유지 또는 운영 콘솔 OFF 재빌드. 실제 서버에는 적용하지 않았습니다.
