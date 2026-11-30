# AWS IaC · CloudFormation으로 설계부터 검증까지

**먼저 볼 것** · CloudFormation은 원하는 AWS 리소스와 관계를 선언합니다. Bash는 같은 입력을 준비하고, User Data는 생성된 EC2의 내부 설정을 담당합니다. AWS 생성과 운영자 검증을 분리했고, 새로 적용하거나 전환할 때 먼저 Change Set을 확인했습니다.

```mermaid
flowchart LR
  D["설계 요구 · 예산 · 장애 범위"] --> T["stack.yml<br/>Parameters / Conditions / Resources / Outputs"]
  D --> S["node.sh · HA 코드<br/>호스트 실행 절차"]
  S --> A["S3 아티팩트<br/>SHA-256 고정"]
  T --> P["CloudFormation Change Set"]
  A --> P
  P --> Q{"운영자 검토"}
  Q -->|승인한 ARN 실행| C["스택 리소스 생성"]
  C --> U["EC2 User Data<br/>다운로드 · 체크섬 · 역할별 초기화"]
  U --> V["SSM · HTTP · 앱 Health · DB 복제 확인"]
```

## 1. 템플릿을 어떤 순서로 작성했나

1. **입력과 분기 정의** · 운영 스크립트는 서울 리전을 사용합니다. AZ, VPC 주소 계획, 이미지·볼륨·아티팩트, 시크릿 경로 등 재사용할 설정은 템플릿 파라미터로 분리했습니다. `DomainName`과 `CertificateArn`이 비어도 초기 HTTP 스택을 만들 수 있고, 인증서 입력 시 HTTPS 리소스가 나타나도록 조건을 둡니다.
2. **연결부터 선언** · VPC → 서브넷 → 경로 연결 → IGW/NAT/S3 Endpoint → 보안 그룹·IAM → EC2·EBS → ALB 리스너와 타깃 그룹 순으로 관계를 설계했습니다. `Ref`와 `Fn::GetAtt`는 리소스 값을 참조합니다. `DependsOn`은 참조만으로 표현되지 않는 초기화 순서를 보완합니다.
3. **상태 리소스를 분리** · DB 전용 EBS 및 백업 버킷은 삭제·교체 시 보존 정책이 적용됩니다. 앱 노드의 루트 디스크나 WEB B의 Monitor 데이터를 동일하게 보존한다고 가정하지 않습니다.
4. **출력 설계** · `ServiceUrl`, WEB/WAS/DB 스택 출력, Target Group과 백업 버킷 등 검증 명령에 필요한 참조를 제공합니다. 운영자가 여러 계정의 리소스 ID를 하드코딩할 필요가 없습니다. DB 출력 이름은 고정된 서버 이름이고 현재 Primary의 역할은 Monitor로 확인합니다.

## 2. Shell Script와 User Data를 왜 따로 뒀나

| 부분 | 실제 역할 |
|---|---|
| `prd/deploy.sh prepare` / `registry` | 전용 S3 버킷·공개 차단 확인, SSM SecureString과 Registry Pull 자격 준비 |
| `prd/deploy.sh plan` | 역할별 스크립트와 고정된 HA 패키지를 아카이브에 연결하고 SHA-256을 계산합니다. S3 키에 해시를 사용하고 스택 입력으로 전달한 뒤 Change Set을 만듭니다. 이 단계에서 AWS 아티팩트와 변경 세트가 생성됩니다. |
| `stack.yml`의 User Data | EC2가 정해진 S3 객체를 받아 체크섬을 검증한 뒤 `node.sh`에 노드 역할을 전달합니다. |
| `prd/node.sh` | Docker, 역할별 초기 컨테이너와 런타임 파일을 준비합니다. DB 쪽은 기존 파일시스템을 확인한 뒤 전용 EBS를 연결하고, 새 데이터 디렉터리에서 HA 초기화를 수행합니다. |
| `rollout.sh`, `replace-app.sh` | 앱 이미지 교체는 스택 재생성 없이 Digest 단위로 수행합니다. 배포 잠금, 순차 교체, Health Check와 롤백이 이 단계에 있습니다. |
| `verify.sh`, `db-ops.sh` | HTTP·ALB·노드·DB 복제를 확인하고 현재 쓰기 노드를 찾습니다. 별도 승인 후 장애·복원 시험에서 재사용합니다. |

CloudFormation은 리소스 구성을, User Data는 첫 부팅 시 노드 조립을, Jenkins·SSM은 앱 버전 교체를 담당합니다. User Data를 수정한 스택 업데이트만으로 이미 실행 중인 인스턴스의 설정이 자동 적용된다고 가정하지 않습니다.

## 3. 실제 구축 단계와 검증 순서

1. 교육센터 Windows Git Bash에서 인증·CLI를 준비하고 로컬 경로와 UTF-8 호환성 문제를 보완했습니다.
2. `prepare`와 Registry 등록을 끝낸 뒤 `plan`으로 변경 세트를 만들었습니다. 예상 리소스를 검토하고 확인한 ARN을 직접 실행했습니다.
3. `CREATE_COMPLETE`와 EC2·SSM을 확인하고, 개별 HTTP와 DB 복제 결과를 수집했습니다. 스택 생성 성공과 Guest OS·컨테이너·앱 준비는 별도 결과입니다.
4. HTTPS 전환은 같은 스택의 `https-plan`/ `https-apply`를 사용합니다. 인증서·443·리다이렉트·선택적 DNS만 바뀌는지 확인하고, 교체 가능성이나 EC2·EBS 등 다른 리소스가 포함되면 중단합니다.

실행 명령과 선행 조건은 [AWS 실행 가이드](../aws.md), Windows 이슈는 [트러블슈팅](../troubleshooting.md), 실제 비교 결과는 [증빙과 확인 경계](evidence.md)에 있습니다.
