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
