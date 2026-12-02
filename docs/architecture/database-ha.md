# DB 이중화 · 읽기·쓰기 역할, 복구와 CAP

**먼저 볼 것** · 앱 쓰기는 한 PostgreSQL Primary에 전달합니다. 다른 AZ의 Standby는 WAL을 받습니다. 복제는 장애 대응, EBS는 노드 재시작 데이터 지속성, S3는 독립된 복구 지점에 사용합니다.

```mermaid
flowchart LR
  W["WAS A/B"] --> J["JDBC Multi-host<br/>현재 Primary로 새 연결"]
  J --> P["현재 Primary · 쓰기"]
  P -->|Streaming WAL| S["현재 Standby"]
  M["WEB B 호스트<br/>pg_auto_failover Monitor"] -.-> P
  M -.-> S
  P --> E1["Primary 쪽 EBS"]
  S --> E2["Standby 쪽 EBS"]
  P -->|논리 백업| B["S3"]
  B --> R["격리 DB에서 복원 검증"]
```

## 1. 구현 순서와 역할

1. DB A/B를 다른 AZ에 배치하고 전용 EBS를 연결합니다. 새 DB에서만 초기화하고, 기존 볼륨의 파일시스템을 확인한 뒤 재사용합니다. PostgreSQL 17 + pgvector를 Docker로 실행합니다.
2. 표준 PostgreSQL Streaming Replication 위에 pg_auto_failover 2.2의 Monitor와 Keeper를 사용합니다. 초기 수동 승격 번들은 보존했습니다. 추가 EC2 없이 WEB B의 별도 컨테이너에 Monitor를 두고 DB 두 노드의 관리·헬스 경로를 분리했습니다.
3. WAS는 두 DB 주소와 `targetServerType=primary`를 사용합니다. 현재 쓰기 노드는 스택 출력의 고정 이름이 아니라 Monitor와 PostgreSQL 상태로 판단합니다. JDBC의 기존 연결에서 실행 중인 트랜잭션은 새 DB로 이동하지 않으므로 각 WAS Pool의 회복을 확인합니다.
4. S3 백업 스크립트는 Monitor에서 단일 writer를 확인하고 로컬 DB가 쓰기 가능한지도 확인합니다. 덤프를 만든 후 writer를 다시 확인하고 S3에 올립니다. 백업의 유효성은 별도 DB에 복원해서 확인합니다.

## 2. 왜 이런 이중화를 선택했나

| 선택 | 효과 | 한계 |
|---|---|---|
| Primary–Standby | 쓰기 충돌을 줄이고, Primary 장애 때 기존 Standby를 사용해 새로 백업을 복원하는 시간을 줄일 수 있습니다. | 승격을 어떻게 판단하고 구 Primary를 안전하게 복귀시키는지가 핵심입니다. |
| Monitor를 WEB B에 공유 | 기존 6대 규모를 유지합니다. WEB 앱 컨테이너 교체를 Monitor와 분리합니다. | WEB B 호스트와 2c 장애는 Monitor에 영향을 줍니다. 두 AZ 중 어느 쪽을 잃어도 자동 승격이 된다고 설명할 수 없습니다. |
| JDBC Multi-host | DB Proxy를 추가하지 않고 쓰기 노드에 새로 접속할 수 있습니다. | 새 연결과 기존 세션, API 복구 시각은 다릅니다. 실측이 필요합니다. |
| EBS와 S3 | 복제는 노드 장애를 겨냥하고 S3는 삭제나 잘못된 변경 이후의 독립 복구 지점을 제공합니다. | EBS는 AZ에 속합니다. 복제도 잘못된 SQL을 전달할 수 있습니다. RPO는 마지막 유효 백업 또는 복제·커밋 조건에 따라 달라집니다. |

## 3. 실제 승격·재합류

12월 1일, 기존 Primary인 DB A EC2를 중지하자 DB B가 자동으로 쓰기 역할을 획득했습니다. `Replica`는 DB B의 스택 출력 이름이며 현재 역할은 Primary입니다. DB A를 재가동하자 별도 역할 강제 변경 없이 Secondary로 재합류했고 양쪽 timeline 2와 일치한 LSN을 확인했습니다.

87초는 **중지 명령에서 승격 확인 뒤 시간 기록까지**의 관측 구간입니다. 실제 서비스 RTO/RPO와 HikariCP 재연결은 미측정입니다. 새 Primary S3 백업과 별도 DB의 pgvector 확인, 전체 재시작 뒤 최종 bootstrap 종료 0은 [실제 검증 결과](../validation-results.md)에 있습니다.

## 4. CAP를 발표에서 어떻게 연결하나

CAP의 질문은 **네트워크 분할이 발생했을 때 일관된 결과와 모든 요청의 응답을 동시에 보장할 수 있는가**입니다. 이 설계의 판단 대상은 DB 쓰기입니다. 두 노드가 동시에 정상 쓰기라고 판단하는 위험을 줄이기 위해 단일 writer와 역할 전이 확인을 사용했습니다. 네트워크가 갈라진 동안에는 안전한 쓰기 노드를 찾을 때까지 요청이 대기·실패할 수 있습니다. WEB·WAS의 이중화는 요청 진입의 가용성을 높이는 별도 설계입니다.

정상 2노드에서는 동기 복제를 사용하도록 설계했지만, Standby가 빠져 동기 보증이 완화된 구간의 무손실을 약속할 수 없습니다. CAP의 일관성은 분산된 복제본의 관찰 결과를 말하며 SQL 제약·트랜잭션만으로 증명되지 않습니다. 프로젝트 전체를 단순히 CP라고 부르기보다 **분할 시 쓰기 정합성을 우선하는 DB 정책과 그 영향**을 설명합니다. 특정 시점 LSN 일치는 그 시점의 복제만 뜻합니다. RTO·RPO는 실제 장애 중 API·JDBC 회복과 승인 커밋 표본으로 별도 측정합니다.

[스키마 변경](../db-schema-change.md) · [장애 검증과 RTO/RPO](../validation-guide.md) · [실제 확인 범위](evidence.md)
