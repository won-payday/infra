# WLP PRD 자동 장애 전환 작업본

이 디렉터리는 현재 PRD 자동 장애 전환 스택의 번들입니다. 신규 스택을 구축하는 절차와 가동 스택의 배포·복구 절차를 아래에 기록합니다. 운영 실행과 권한은 AWS 운영자가 관리합니다.

## 구성과 적용 범위

- 서울 2a/2c, WEB·WAS·DB 각 2대, ALB·NAT·SSM·S3 및 기존 DB EBS 매핑을 사용합니다.
- 기존 2c WEB B의 사설 고정 IP `<VpcPrefix>.12.10:5500`에 Monitor를 배치합니다. DB A/B의 Keeper는 각 DB EBS의 `/state/pgdata`, Keeper 설정·상태 디렉터리를 함께 보존합니다. Monitor 데이터는 WEB B의 암호화된 **루트 EBS**에 보존됩니다. EC2 정지에는 유지되며 WEB B 종료·교체 전에는 별도 EBS 스냅샷 및 복구 계획이 필요합니다.
- pg_auto_failover 2.2, PostgreSQL 17.12, pgvector 0.8.7을 사용합니다. Debian Trixie의 호환 패키지를 체크섬으로 고정하고 Docker 이미지에 설치합니다. EBS 장치, SSM 배포, ALB 대상 설정, WAS 다중 호스트 연결은 기존 설계를 재사용합니다.
- Monitor는 ALB나 인터넷에 연결하지 않습니다. Monitor의 5500 포트는 두 DB 보안 그룹에서만 허용하고, DB 5432의 헬스 체크는 Monitor 보안 그룹에서만 허용합니다. Monitor 등록·복제·앱 연결은 TLS와 SCRAM을 사용합니다. 자체서명 인증서와 `sslmode=require`는 전송을 암호화하며 서버 신원까지 검증하려면 사설 CA와 `verify-full`이 추가로 필요합니다. upstream 2.2가 생성하는 헬스 체크 전용 저권한 DB 역할에는 **Monitor의 정확한 /32**에서만 연결하는 HBA trust가 있습니다. 앱과 복제 역할에는 적용되지 않습니다.
- 기존 수동 구성에서 쓰던 PGDATA나 스냅샷을 자동 편입하지 않습니다. 신규 EBS에서 Keeper로 생성하고, 데이터 이전이 필요하면 쓰기를 멈춘 수동 DB의 검증된 논리 백업을 새 HA DB에 복원한 뒤 전환하세요. 수동 스택은 별도 보존합니다.

## 적용 순서

새 스택을 구축할 때 AWS CLI v2, Bash, GNU tar, Python 3, curl이 필요합니다. Windows에서는 Git Bash 또는 WSL을 사용합니다. 관리자 AWS 프로필, 스택 실행 권한, 전용 S3 아티팩트 버킷을 준비합니다. 운영 가이드는 Infra [PR #18](https://github.com/won-payday/infra/pull/18)에서 관리합니다. Monitor WEB B와 DB 두 대는 `ha-monitor`를 읽습니다.

```bash
export AWS_PROFILE='<승인된 AWS CLI 프로필>'
export WLP_STACK_NAME=wlp-prd-ha
export WLP_SECRET_PREFIX=/wlp/prd-ha
export WLP_VPC_PREFIX=10.43
export WLP_ARTIFACT_BUCKET='<서울 리전 전용 버킷>'
unset WLP_DOMAIN WLP_CERTIFICATE_ARN WLP_HOSTED_ZONE_ID
aws sts get-caller-identity
bash prd/deploy.sh prepare
bash prd/deploy.sh registry '<Docker Hub 읽기 토큰의 사용자명>'
bash prd/deploy.sh plan
# Change Set을 검토한 뒤
bash prd/deploy.sh deploy
bash prd/db-ops.sh status
bash prd/verify.sh bootstrap
```

`plan`도 아티팩트 업로드와 Change Set 생성을 수행합니다. 등록 직후 DB 최초 basebackup과 Keeper 상태 전이가 끝날 때까지 기다립니다. 정상 기준은 Monitor에 **Primary/Secondary 1개씩**, PostgreSQL `pg_is_in_recovery()` 결과 **f/t**, WAL receiver `streaming`입니다. 새 WAS는 두 DB 주소와 `sslmode=require&targetServerType=primary`를 사용합니다. 기존 세션이나 진행 중인 트랜잭션은 장애 시 실패할 수 있습니다. 정상 2노드에서는 upstream 동기 복제를 사용하며, Standby가 없어 동기 복제가 해제된 구간에는 무손실을 보장할 수 없습니다.

가동 환경의 WEB·WAS 배포는 Jenkins에 등록된 STEP 104 관리자 공통 Pipeline을 사용합니다. Pipeline은 `main`의 Checkout SHA 확인과 README-only Skip을 수행하고, Jenkins 락 아래 기존 읽기 전용 마운트의 `prd/rollout.sh <web|was> <전체 이미지 Digest>`를 호출합니다. `rollout.sh`는 AWS SSM 락과 순차 교체를 담당합니다. [이전 Jenkinsfile](archive/Jenkinsfile.prd)은 별도 승인 단계가 있던 구성 기록입니다.

구형 스택의 AWS 구성·Jenkins 권한·비용 계획은 기존 수동 번들 가이드를 참조합니다. HA 때문에 추가 EC2, LB, 대시보드, 별도 볼륨을 만들지 않습니다. WEB B의 Monitor에는 Docker 메모리 384 MiB를 할당합니다. 실제 부하와 WEB B의 루트 EBS 여유는 시연 전에 확인하세요.

## 장애, 백업 및 전체 정지

- Monitor와 Keeper가 리더 선출·기존 Primary 보호·타임라인 재편입을 담당합니다. DB 컨테이너는 `pg_autoctl run`을 통해 시작합니다. `postgres`를 별도 서비스로 함께 시작하지 마세요.
- Monitor가 있는 2c를 잃으면 **Standby와 심판 역할이 함께 사라집니다.** 두 AZ 어느 쪽을 잃어도 자동 승격되는 구조처럼 사용할 수 없습니다. 2a NAT 장애 중 외부 API·Docker Hub·공개 SSM 연결도 별도 영향이 있습니다. Monitor 단독 손실 시 기존 DB 역할이 그대로 유지될 수 있어도 새로운 자동 선출은 기대하지 않습니다.
- 자동 S3 백업은 **Monitor가 확인한 단일 쓰기 노드와 로컬 PostgreSQL의 쓰기 역할이 일치할 때만** 업로드합니다. 하루 20:30 KST와 부팅 10분 후에 시도하며, 성공 기록과 락을 사용하고 30일 보존합니다. Monitor 조회 실패 시 업로드 성공으로 기록하지 않습니다. 덤프 직후에도 Monitor 권한을 재확인합니다. 승격 뒤 `bash prd/verify.sh backup`으로 새 Primary에서 백업하고, `bash prd/verify.sh restore 'postgres/<key>.dump' wlp_restore_smoke`로 별도 검증 DB에 복원하세요.
- 전체 종료 전 DB 백업과 안정된 Monitor 상태를 확인하고, 앱 쓰기를 멈춘 뒤 현재 standby → current primary → Monitor가 있는 WEB B 순서로 정지합니다. 재가동은 WEB B/Monitor → **종료 전 Current Primary** → 다른 DB → WAS/WEB 순서입니다. Monitor 준비를 먼저 확인하고 기록한 Primary에서 읽기·쓰기 역할이 복구된 것을 확인한 뒤 다른 DB를 시작합니다. DB 두 대를 동시에 올리면 정상적으로 단일 Primary가 다시 선출되더라도 직전과 다른 호스트가 Primary가 될 수 있습니다. 현재 역할이 원래 EC2 이름과 달라질 수 있으므로 정지 전에 상태를 기록합니다. DB EBS와 Monitor 루트 EBS가 그대로 보존돼야 합니다.

## 수동 복구

**Monitor 작동 중**에는 `bash prd/db-ops.sh status`로 두 데이터 노드와 메트릭을 확인한 뒤, 앱 쓰기를 중지하고 `bash prd/db-ops.sh switchover CONFIRM-DB-SWITCH`를 실행합니다. 이 명령은 upstream 상태 머신으로 전환하고 결과가 불명확하면 SSM 배포 락을 보존합니다. 운영자가 Monitor 상태와 실제 DB 역할을 확인한 뒤에만 락을 해제하세요.

**Monitor가 복구 불가능**하면 애플리케이션 쓰기와 배포를 먼저 멈추고, 기존 Primary 및 Monitor를 AWS에서 정지·격리하세요. 두 DB의 Keeper를 중지하고 재시작 정책을 해제한 뒤 EBS 스냅샷으로 원본을 보존합니다. 가능한 경우 Monitor가 있던 루트 볼륨 스냅샷을 원래 주소의 WEB B에 복구하고 upstream 상태를 확인하세요. 상태를 신뢰할 수 없다면 **이 번들의 두 데이터 노드를 임의로 승격하지 않습니다.** 기존 수동 PRD 번들로 새 클러스터를 만들고 마지막 검증 S3 백업을 복구한 뒤 도메인을 전환하는 경로를 사용합니다. 기존 Keeper와 복구된 수동 DB의 동시 기동 및 자동 failback은 금지합니다.

## 첫 AWS 검증 체크리스트

1. 양쪽 AZ의 Security Group, Monitor 5500 및 5432 헬스 체크 접근, WEB B 루트 EBS와 두 DB EBS 영속화를 확인합니다.
2. Primary EC2를 중지하고 기존 노드가 제거된 상태에서 자동 승격, 새 WAS 연결, S3 백업을 확인합니다.
3. 구 Primary를 다시 시작해 Standby로 재편입되고 새 WAL을 받는지 확인합니다.
4. 비대칭 네트워크 단절과 Monitor 단독 손실을 리허설합니다. `pg_is_in_recovery()=false`와 `transaction_read_only=off`를 함께 확인합니다. 승격 과도기에 새 노드가 recovery 밖이어도 읽기 전용일 수 있습니다. 구 노드와 새 노드가 동시에 쓰기를 수락하면 즉시 DB 노드와 WAS 트래픽을 격리합니다.
5. 전체 정지·재기동, S3 별도 DB 복원, 실제 앱 API 동작까지 검증한 뒤 PRD 사용을 승인합니다.
