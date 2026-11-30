---
id: payday-infra-infra-security
paths:
  - "**/*.tf"
  - "**/*.tfvars"
  - "**/*.hcl"
  - "**/*.conf"
  - "**/*.sh"
  - "**/*.yaml"
  - "**/*.yml"
---

# 인프라 보안 및 운영
- 최소 IAM·네트워크 권한, 외부 노출 포트, DEV/PRD 분리, 기존 SSM/SSH 정책을 검토한다.
- 환경변수·인증정보의 하드코딩/로그 노출, DB 볼륨 영속성, 백업·복구·멱등성 및 실패 처리를 확인한다.
- 공유 DB 초기화·볼륨 삭제 및 운영 자원 변경 위험을 우선 검토한다. DB 스키마는 backend 범위이며 Flyway 도입을 강제하지 않는다.
- 기존 Gateway/WEB/WAS 라우팅 및 내부 Actuator/메트릭 노출 경계를 검토한다.
- Bash 오류 처리, 배포 전후 헬스체크 및 기존 서비스 보존을 확인한다.
