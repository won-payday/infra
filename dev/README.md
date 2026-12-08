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

| 환경변수 | 미설정/빈 값 | 신규 계약 ON 예시 |
| --- | --- | --- |
| `APP_MYDATA_MOCK_ENABLED` | false | true |
| `APP_MYDATA_TERMS_CONTRACT_ENABLED` | false | true |
| `APP_MYDATA_MOCK_TERMS_VERSION` | 빈 문자열 | demo-v2 |
| `APP_MYDATA_MOCK_CONSENT_VALIDITY_SECONDS` | 0 | 86400 (24시간, 승인된 경우만) |

신규 계약 ON은 모의 조회 ON, demo-v2, 승인된 양수 유효기간(최대 31536000초)을 함께 요구합니다. 86400은 CI 예시이지 이 PR에서 확정한 운영값이 아닙니다. 사용자 결정은 현재 구현 방향을 유지하는 것이며 기관 명칭·문안 사용 승인, 보유/파기 및 문의·철회 경로, 유효기간과 운영 승인은 별도로 확인합니다.

### 적용 및 되돌리기

1. 실제 DEV의 마지막 WAS override와 Jenkins/호스트 공통 영속 입력원·우선순위를 확인합니다. 특히 새 environment 매핑이 기존 env_file/프로필/운영 override 값보다 우선할 수 있으므로 **현재 정상 모의 조회 설정 4개를 확인하고 동일한 값으로 먼저 이관**합니다. 이미 demo-v1을 사용하는 환경에서 무설정 기본값으로 덮어쓰거나 모의 조회까지 끄지 않습니다. 실제 서버 설정 파일과 비밀값은 레포에 커밋하지 않습니다.
2. 기존 정상 이미지 digest와 런타임 설정을 보존하고, 먼저 신규 계약 OFF 상태에서 기존 로그인·기관 연결이 유지되는지 확인합니다. 신규 계약 활성화는 네 문안 및 유효기간·운영 정책 승인, FE 호환, GPT 안내와 승인된 OpenAI 공급자/모델/전송 정책 일치 확인 후 4개 값을 함께 변경합니다. AI 설정·등록표는 이 변경에서 다루지 않습니다. 승인 전 AI OFF 격리 약관 검증만 가능하며 GPT 문안으로 동의받은 환경에서 Gemini를 호출하지 않습니다.
3. 기존 Jenkins/digest 배포 및 락 경로로 WAS만 재생성합니다. 단순 restart로 환경변수가 반영되지 않습니다. 실제 적용 전 진행 중 분석·실행을 정리하고 구·신 WAS 계약을 혼용하지 않습니다. PostgreSQL·WEB·가입자·영구 계획/거래 기록·볼륨은 유지합니다. 약관만을 위한 DB 초기화 또는 변경 SQL은 필요하지 않습니다.
4. 최종 환경값은 4개 비기밀 항목만 확인하고 전체 env/config를 노출하지 않습니다. WAS health, 인증 후 `GET /api/v1/consents/documents`의 enforced=true와 네 문서의 버전, 서비스 우선 접수 및 세 기관 현재 상태 ACTIVE/ready, 금융정보 연결·최초 설정을 확인합니다. 기존 demo-v1 계정의 재동의 및 문서 변경 시 명시적 재동의, 기존 이력 보존, Jenkins 재배포 후 동일 설정 유지도 검증합니다. 철회는 BE API 검증과 FE 철회 UI 제공 여부를 구분합니다.
5. 장애·승인 철회 시 이전에 보존한 **4개 값 전체와 호환 이미지**를 복구하고 WAS만 재생성합니다. 기존 v1/v2 증빙 효력이 다르므로 승인된 복구/재동의 절차를 따르고 증빙을 삭제하지 않습니다. 모의 조회를 사용하던 환경에서 단순히 모든 값을 false/0으로 바꾸지 않습니다. 이미지 롤백만으로 환경값이 자동 복구되지는 않습니다. PRD에는 적용하지 않습니다.

[BE #139](https://github.com/won-payday/backend/issues/139) · [#120](https://github.com/won-payday/backend/issues/120) · [#70](https://github.com/won-payday/backend/issues/70) · [#161](https://github.com/won-payday/backend/issues/161). 실제 DEV 값 변경, 활성화, 서버 재생성 및 통합 테스트는 이 PR에서 수행하지 않습니다.
