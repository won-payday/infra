# Infrastructure Case Studies · 장애 대응과 복구 기록

[기술 설계](README.md) · [인프라 README](../../README.md)

> 기존 운영 담당자 기록(#18)과 운영 코드 작업본(#22)을 공개 포트폴리오용으로 정리했다. 당시 재현·조치와 검증 범위만 기록하며 현재 실제 환경을 변경하거나 재시험하지 않았다. 아래 기록은 운영 서버에서 바로 실행하는 절차가 아니다.

| ID | 문제 | 대응 | 근거 범위 |
| --- | --- | --- | --- |
| INF-01 | LXC 내부 PostgreSQL/Nginx 시그널 제한 | 격리 재현, 서비스 한정 조치 | DEV 담당자 기록 |
| INF-02 | Windows Git Bash와 CLI 경로/인코딩 | CLI 경계별 경로 처리 | 작업본 및 운영자 기록 |
| INF-03 | HTTP 200인데 bootstrap 실패 | HTTP 상태와 curl 종료 코드 분리 | Windows 담당자 기록 |
| INF-04 | Jenkins/앱 이미지 배포 실패 | 상태 보존·digest·롤백 | DEV 검증 기록 |
| INF-05 | WEB/WAS 단일 노드 장애 | 이중화 및 재라우팅 | 12/01 Placeholder |
| INF-06 | Primary 장애 및 데이터 복구 | 자동 승격·재합류·S3 복원 | 12/01 Placeholder DB |
| INF-07 | 운영 설정·브랜치 불일치 | 변경 범위·의존 PR·적용 증빙 구분 | #22/#29/#33 미병합 |

## INF-01. LXC 내부 시그널 제한

**증상.** PostgreSQL의 pg_ctl stop signal 권한 오류, checkpoint 실패와 unhealthy; Nginx reload의 Permission denied가 발생했다. 단순히 Health 대기 시간을 늘려도 PostgreSQL 문제는 해결되지 않았다.

**원인 확인.** 동일 사용자·이미지의 격리 컨테이너에서 AppArmor 적용 여부를 바꿔 시그널 오류를 비교 재현했다. 정확히 어떤 AppArmor 규칙에 의해 차단됐는지는 미확정이다. Nginx도 LXC 시그널 제약에서 reload에 실패했다.

**조치와 검증.** PostgreSQL에 한정된 LXC override를 적용해 기존 볼륨·pgvector·앱 접속을 확인했다. Nginx는 배포 락 아래 Gateway만 재생성했고 Health와 Swagger HTTP 200이 기록됐다. 전체 서비스/볼륨을 삭제하거나 PRD에 같은 예외를 적용하지 않았다.

**교훈.** 애플리케이션 문제와 호스트 보안 제약을 분리한다. 예외는 해당 DEV 서비스로 제한하고 동일 이미지/사용자/호스트 조건을 기록한다.

근거: [원본 트러블슈팅](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/troubleshooting.md) · [DEV 설계](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/on-prem-dev.md).

## INF-02. Windows Git Bash와 AWS CLI의 경로·인코딩

**증상.** Windows AWS CLI가 Git Bash의 POSIX 임시 JSON 경로를 읽지 못했고, Windows Python 기본 인코딩과 UTF-8 입력 사이의 문제가 보고됐다.

**원인.** 셸이 파일을 여는 경우와 Windows 프로그램이 인자를 통해 파일을 여는 경우가 다르다. 기존 OSTYPE 분기만으로 cygwin/UCRT64 조건을 포괄하지 못했다. 일부 원본 오류 로그는 미확보 상태다.

**조치와 검증.** 도구 존재 기준 cygpath 변환, UTF-8 및 LF 명시, 로컬 S3 업로드 경로까지 변환 대상을 검토했다. 패치는 Bash 표준 입력으로 전달하도록 분리했다. 운영자 로컬 prepare·plan 및 변경 세트 성공이 기록됐다.

**교훈.** 경로를 해석하는 실행 주체를 먼저 확인한다. 파이프·파일·CLI 경계의 인코딩과 줄바꿈을 구분하고 문법 통과와 실제 명령 성공을 따로 기록한다.

근거: [원본 트러블슈팅](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/troubleshooting.md) · [운영 코드 PR #22](https://github.com/won-payday/infra/pull/22).

## INF-03. HTTP 200인데 public_check가 실패한 문제

**증상.** 12/01 Windows Git Bash에서 개별 요청 HTTP 200에도 curl 종료 코드 23 및 통합 bootstrap 종료 코드 1이 관측됐다.

**원인 분석.** 처음에는 grep의 조기 파이프 종료를 의심했지만 수정 뒤에도 재현됐다. 출력 파일 미지정에서는 200/종료 0, Windows curl의 /dev/null 지정에서는 200/종료 23을 비교 확인했다. HTTP 서버 장애와 클라이언트 출력 실패를 구분했다.

**조치와 검증.** 운영자 로컬 검증 스크립트의 출력 대상을 Windows에서는 NUL, 그 외에서는 /dev/null로 구분했다. 전체 종료·재시작 후 bootstrap EXIT_CODE=0을 기록했다. 해당 로컬 변경의 저장소 코드 동기화는 별도다.

**교훈.** HTTP 상태, 명령 종료 코드, 응답 확인 조건을 함께 검증한다. 정상 응답을 실제 서버 장애로 오판하거나 검사 조건을 무조건 제거하지 않는다.

근거: [원본 트러블슈팅](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/troubleshooting.md) · [검증 기록](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-results.md).

## INF-04. Jenkins와 앱 배포 실패의 분리

**증상.** Jenkins 플러그인 다운로드·연쇄 의존성 오류가 관측됐고 별도 WAS 이미지 배포 과정에서 Health 실패가 발생했다. 플러그인 문제의 단일 원인은 미확정이다.

**조치.** Jenkins Home을 보존하고 고정 LTS digest 컨테이너의 로그인 응답을 확인했다. 앱 배포는 Git SHA·이미지 digest, 동시 배포 락, 이전 정상 이미지와 배포 상태를 보존하고 Health 실패 시 복구하는 흐름으로 분리했다.

**검증.** #18 기록의 DEV BE 무인 배포 및 실패 이미지 자동 롤백 확인. FE 실제 무인 배포 및 PRD 최종 앱 순차 교체·롤백 성공은 별도 검증이다. #22는 Compose 6조합, Nginx 3개, 셸 16개, promtool, cfn-lint 등의 격리/정적 검사 통과 기록이다.

**교훈.** Jenkins 로그인 성공, 이미지 빌드, Registry Push, 대상 digest 적용, 애플리케이션 Health 및 업무 API 성공은 서로 다른 단계다.

근거: [수행 경험](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/experience.md) · [상태 기록](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/status.md) · [#22](https://github.com/won-payday/infra/pull/22).

## INF-05. WEB/WAS 장애 시 이중화의 실제 범위

**검증 조건.** 2026-12-01 초기 HTTP, WEB/WAS Placeholder, 단일 EC2 장애 시험.

| 관측 | 결과 |
| --- | --- |
| WEB A 중지 | 첫 WEB HTTP 504, 이후 WEB/API 각 10/10 성공 |
| WAS A 중지 | Placeholder API 10/10 성공, 2초 이상 지연 4건 |
| 복구 | 두 WEB 타깃 healthy, WAS 재시작 뒤 bootstrap 통과 |

**해석.** 남은 노드가 요청을 처리할 수 있음을 확인했지만 최초 WEB 실패가 있었고 WAS 지연이 있었다. 지연은 장애 upstream 연결 시도 가능성이 있으나 원인 로그 대조 전 확정하지 않는다. 실제 서비스의 무중단·전체 부하 수치가 아니다.

**교훈과 후속.** ALB의 WEB Health와 WAS/DB 업무 Health를 분리해 관측하고, 실제 앱의 장애 전후 오류율·지연·처리 용량을 측정한다. 단일 NAT 및 Monitor 장애 영역은 별도 고려한다.

근거: [실제 검증 결과](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-results.md) · [네트워크 설계](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/aws-network.md).

## INF-06. DB 자동 승격·재합류 및 S3 독립 복원

**검증 조건.** 12/01 Primary EC2 중지, pg_auto_failover 기반 DB 역할 전환.

**확인 결과.** DB B가 쓰기 가능한 Primary로 승격되고 기존 DB A는 Secondary로 재합류했다. 장애 명령부터 승격 확인 후 기록까지 87초가 관측됐다. 새 Primary에서 S3 논리 백업을 만들고 별도 DB에 복원하여 pgvector 조회를 확인했다. 전체 종료·재기동 뒤 역할 유지와 bootstrap 성공도 기록됐다.

**해석.** 87초는 관측 구간이지 실제 서비스 RTO가 아니다. 업무 데이터 RPO·승인 거래 표본 정합성·기존 JDBC 세션 및 HikariCP/API 회복은 미측정이다.

**교훈.** 단일 writer를 확인하고 복제·승격·업무 재연결·독립 복원을 각각 검증한다. Monitor 장애 또는 미확정 역할에서 임의 승격/자동 failback을 수행하지 않는다. S3 복원은 원본 DB를 보존한 별도 승인 환경에서 확인한다.

근거: [DB HA 설계](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/architecture/database-ha.md) · [실제 검증 결과](https://github.com/won-payday/infra/blob/e5cbe6a4294860888ca6344ed8759a628640e0c6/docs/validation-results.md).

## INF-07. 운영 설정 및 GitHub 코드의 차이

**문제.** 가동 환경에는 운영 구성과 관리자 설정이 존재할 수 있지만 기본 develop에는 해당 운영 번들이 아직 없었다. 코드와 승인/배포 상태를 혼동하면 환경변수가 배포 시 누락되거나 기존 동작이 덮어써질 수 있다.

**조치.** #22에 실제 운영 작업본을 분리하고 #29의 DEV 런타임 전달, #33의 SSE 연결을 의존 PR로 구성했다. 기존 기본 OFF 및 승인 절차, 호스트 입력원·이미지·Gateway·DB 연결 확인을 유지한다.

**검증과 한계.** #29는 정적 YAML 검사 통과 기록이 있으나 Actions 실패의 정확한 사유를 확인하지 못했다. #33은 파일/설정 경계의 정적 대조와 BE/FE 이전 CI를 확인했으며 실제 통합·부하·운영 설정 적용은 별도다. #18/#22/#29/#33 미병합 상태를 현재 기본 브랜치 구현으로 기록하지 않는다.

**교훈.** 운영 현장 파일, 배포 SHA/digest, 설정 전달 경로, 코드 병합, 승인 및 적용 증빙을 별도 관리한다. 운영 적용 전에 담당자와 선행 PR 및 변경 범위를 검토한다.

근거: [#22](https://github.com/won-payday/infra/pull/22) · [#29](https://github.com/won-payday/infra/pull/29) · [#33](https://github.com/won-payday/infra/pull/33).

---

기존 상세 원본은 [운영 문서 PR #18](https://github.com/won-payday/infra/pull/18)에서 유지한다. 실제 서버 주소, 계정·인증 정보, 로그 원본 및 운영 명령 실행은 이 문서 범위 밖이다.
