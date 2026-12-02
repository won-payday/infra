# AWS PRD 구축과 HTTPS 전환

**대상** · 승인받은 AWS 운영자. 명령은 기존 승인 HTTP HA 번들에서 실행합니다. 이 문서 PR은 배포 번들을 가져오지 않습니다. 작업 전 사용 중인 번들·패치와 현재 스택을 확인하고, 실제 가동 스택에서는 기초 생성 명령을 반복하지 않습니다.

## 초기 HTTP 구축

1. 운영 PC의 Git Bash 또는 Linux에서 AWS CLI, Python, GNU tar, curl을 확인하고 승인된 프로필로 로그인합니다. 교육센터 IAM 사용자 프로필은 기존 CLI 인증을 사용합니다. Windows의 경로·인코딩은 [호환성 기록](troubleshooting.md)을 참조합니다.
2. 서울 리전 권한과 할당량, 전용 Artifact 버킷, Docker Hub 읽기 Credential을 확인합니다. 초기 검증은 HTTP로 구성합니다. `AI_CHAT_PROVIDER=none`으로 두고 로그인·실제 데이터를 HTTP로 전송하지 않습니다.
3. 새 스택에 한해 `bash prd/deploy.sh prepare`, `registry <사용자명>`, `plan` 순으로 실행합니다. `plan`은 아티팩트를 올리고 CloudFormation Change Set을 만듭니다. EC2 6대, 2개 AZ, NAT 1개, IAM·EBS·ALB 범위를 검토한 후 같은 ARN을 실행합니다.

```bash
aws sts get-caller-identity
# 검토와 승인 후 기존에 생성한 Change Set ARN 지정
aws --region ap-northeast-2 cloudformation execute-change-set --change-set-name '<검토한 ARN>'
bash prd/deploy.sh status
bash prd/db-ops.sh status
bash prd/verify.sh bootstrap
```

스택 완료 후 SSM Online, ALB 두 대상, ServiceUrl의 `/healthz`·`/`·`/api/health`, Monitor와 양쪽 WAL 상태를 확인합니다. 운영자 로컬에서 Windows curl 출력 경로를 수정한 뒤 최종 `bootstrap` 종료 코드 0을 확인했습니다. [진단 기록](troubleshooting.md) · [실제 검증 결과](validation-results.md)

## 동일 스택 HTTPS 전환

`wonpayday.site`는 2026년 12월 2일 구매를 완료했습니다. ACM 발급과 ALB HTTPS 설정은 다음 작업이며, 최종 운영 코드와 실제 검증 결과는 적용 이후 기록합니다.

1. 서울 ACM에서 구매한 도메인의 인증서를 `ISSUED` 상태로 준비합니다. 공개 Route 53 Zone은 선택 입력이며 외부 DNS를 사용할 때에는 ALB에 연결할 레코드를 별도로 준비합니다.
2. 같은 스택과 프로필에서 환경 변수를 설정하고 HTTPS 변경 세트를 생성합니다. 443 인바운드/리스너 추가, HTTP 리다이렉트 변경, 필요 시 DNS 추가만 검토합니다. EC2·DB·EBS·ALB·Target Group 변경과 `True`·`Conditional` 교체가 있으면 중단합니다. AMI 조회 값 변경은 별개로 검토합니다.

```bash
export WLP_DOMAIN='<도메인>' WLP_CERTIFICATE_ARN='<서울 ACM ARN>'
export WLP_HOSTED_ZONE_ID='' # Route 53 자동 등록이면 공개 Zone ID
change_set=$(bash prd/deploy.sh https-plan)
aws --region ap-northeast-2 cloudformation describe-change-set --change-set-name "$change_set" \
  --query 'Changes[].ResourceChange.[LogicalResourceId,Action,Replacement]' --output table
# 승인 후
bash prd/deploy.sh https-apply "$change_set"
bash prd/verify.sh bootstrap
```

실제 WEB·WAS Digest 배포 후에는 `verify.sh ready`로 확인합니다. PRD 관리용 Swagger·Actuator는 공개하지 않습니다.

## 전체 종료와 재시작

운영자가 쓰기와 배포를 중단하고 현재 writer를 기록한 뒤 백업합니다.

```bash
bash prd/verify.sh writer > .prd-last-writer
bash prd/verify.sh backup
```

| 단계 | 순서와 확인 기준 |
|---|---|
| 종료 | WEB B를 제외한 앱 → 현재 Standby → 현재 Primary → WEB B/Monitor. 단계별 `aws ec2 stop-instances`와 `wait instance-stopped`로 확인 |
| 재시작 | WEB B/Monitor → 기록한 Primary → Standby → 나머지 앱. 단계별 `aws ec2 start-instances`와 `wait instance-status-ok`, Monitor·DB 역할을 확인 |
| 최종 확인 | ALB 정상 타깃 2개, `verify.sh bootstrap`와 `db-ops.sh status`. 실제 Digest 배포 이후에는 `verify.sh ready` 사용 |

이 순서를 DB B가 writer인 상태에서 실제 검증했습니다. `Replica`라는 스택 출력 이름은 서버 식별자이며 현재 쓰기 역할을 뜻하지 않습니다. [실제 검증 결과](validation-results.md)

## 배포·운영 종료

- [스키마 승인 및 복구](db-schema-change.md) → [Jenkins 자동 배포](education-center.md) → [HA·백업·복원 검증](validation-guide.md) → [모니터링](monitoring.md) 순으로 연결합니다.
- EC2를 중지해도 NAT·ALB·EBS 요금이 남습니다. 최종 삭제 시 승인된 백업의 복원 확인 뒤 `bash prd/deploy.sh delete '<스택명>'`을 사용합니다. 보존 대상 EBS·백업 버킷·스냅샷·외부 DNS는 별도로 확인합니다. $150 기준과 Billing 접근 상태는 [현황](status.md)을 봅니다.
