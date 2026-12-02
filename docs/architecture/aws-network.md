# AWS PRD · Multi-AZ 네트워크와 요청 흐름

**먼저 볼 것** · 외부 진입을 ALB에 모으고 WEB·WAS·DB는 사설 서브넷에 둡니다. WEB과 WAS는 각각 두 AZ에 한 대씩 둡니다. 공개 경로와 사설 경로를 나눈 뒤, 계층별로 누가 어느 포트에 연결할 수 있는지 지정했습니다.

```mermaid
flowchart TB
  U["사용자"] --> ALB["Public ALB<br/>HTTPS 443 · HTTP 80 → 301"]
  ALB --> WA["2a · Private WEB A"]
  ALB --> WB["2c · Private WEB B"]
  WA --> A["2a · Private WAS A"]
  WA --> B["2c · Private WAS B"]
  WB --> A
  WB --> B
  A --> DB["Private DB A/B 중 현재 Primary"]
  B --> DB
  A --> NAT["Public NAT · 2a"]
  B --> NAT
  NAT --> EXT["외부 HTTPS"]
  DB --> VPCE["S3 Gateway Endpoint"] --> S3["S3"]
```

## 1. VPC에서 연결 경계를 만드는 순서

1. **AZ마다 4개 서브넷**을 배치합니다. Public, WEB, WAS, DB가 한 세트이며 두 AZ에 총 8개입니다. 서브넷은 AZ에 속하지만 라우팅 테이블은 여러 서브넷이 공유할 수 있습니다.
2. **Public 라우팅 테이블**에는 인터넷 기본 경로를 Internet Gateway로 둡니다. Public ALB는 두 Public 서브넷에 연결합니다. NAT Gateway와 Elastic IP는 템플릿상 2a Public에 둡니다.
3. **Private 라우팅 테이블**에는 인터넷 기본 경로를 NAT로, S3 Prefix List 경로를 S3 Gateway Endpoint로 지정합니다. EC2에는 공인 IP를 할당하지 않습니다. 사설 주소끼리의 통신은 VPC의 로컬 경로를 사용하므로 WEB→WAS와 WAS→DB가 NAT를 경유하지 않습니다.
4. 실제 변경 후에는 스택과 서브넷·라우팅 테이블의 ID를 서로 대조합니다. Public은 인터넷 게이트웨이 경로로 판단합니다. Public 서브넷의 `MapPublicIpOnLaunch=false`는 EC2의 공인 IP 자동 할당을 끄는 값입니다.

| 연결 | 템플릿에서 확인한 제어 |
|---|---|
| 인터넷 → ALB | HTTPS 443에서 TLS 종료. HTTP 80 요청은 `https://wonpayday.site`로 301 리다이렉트 |
| ALB → WEB | WEB 보안 그룹이 ALB 보안 그룹의 TCP 80을 허용 |
| WEB → WAS | WAS 보안 그룹이 WEB 보안 그룹의 TCP 8080을 허용 |
| WAS → DB | DB 양쪽에서 WAS 보안 그룹의 TCP 5432를 허용. Standby 승격 후에도 같은 경로 사용 |
| DB 복제·Monitor | DB 간 복제와 Monitor 제어/상태 확인 경로를 별도 규칙으로 관리 |
| 서버 관리 | TCP 22를 공개하지 않고 SSM 사용. 사람·노드·릴리스 IAM 범위를 구분 |

보안 그룹이 포트와 상대 그룹을 제한하고, PostgreSQL은 별도 인증을 수행합니다. 사설 IP와 보안 그룹만으로 DB 권한이 정해지지는 않습니다.

## 2. ALB와 두 대의 Nginx가 맡는 일

- ALB는 WEB 타깃 그룹의 `/healthz`를 확인합니다. 각 WEB에서 Gateway Nginx는 이 요청을 같은 호스트의 WEB 컨테이너로 전달합니다. 따라서 ALB Health가 통과해도 WAS 또는 DB 상태는 별도로 봅니다.
- WEB A나 B가 받은 `/api/` 요청은 각 Nginx의 동일한 WAS upstream A/B로 전달합니다. 브라우저는 같은 출처의 상대 경로를 사용합니다. React 정적 파일·SPA는 WEB이 처리합니다.
- WAS 실패를 Nginx 요청 과정에서 감지하는 passive 방식입니다. 별도 배포 Probe가 각 WAS 상태를 확인합니다. 순간적인 오류나 쓰기 요청의 중복·재시도 안전성은 애플리케이션 동작과 함께 검증합니다.
- 실제 WEB A EC2 장애에서 초기 504 뒤 WEB·API 각각 10/10이 성공했습니다. WAS A 장애에서는 Placeholder API 10/10이 성공했고, 2초 이상 지연이 4건 있었습니다. 남은 노드의 처리 용량과 실제 서비스 회복은 별도 검증 대상입니다. [실제 검증 결과](../validation-results.md)

## 3. 비용과 장애 영역을 어떻게 선택했나

단일 NAT를 택해 고정 비용을 줄였습니다. 2a의 NAT 또는 AZ 장애 시 두 AZ의 외부 API, Docker Hub, 공개 SSM 연결이 영향을 받을 수 있습니다. VPC 내부 경로와 S3 Endpoint는 NAT와 별개입니다. WEB B 호스트의 DB Monitor도 2c와 장애 영역을 공유합니다. 따라서 이 설계의 발표 기준은 **각 계층에서 어떤 단일 장애를 견딜 경로가 있는지**입니다. 모든 AZ 장애에서 전 기능이 유지된다는 보장은 검증되지 않았습니다.

공인 노드를 두고 SSH로 접근하는 방식과 비교할 때, ALB/SSM 구조는 외부 진입점과 접근 권한을 분리하는 장점이 있습니다. NAT 2개와 별도 Monitor는 장애 영역을 줄일 수 있지만, 이번 구현에는 추가 리소스 비용과 운영 규모를 늘리지 않는 조건이 있었습니다.

[DB 이중화와 CAP](database-ha.md) · [CloudFormation 구현](cloudformation.md) · [구성 대조 및 검증 경계](evidence.md)
