#!/usr/bin/env bash
set -euo pipefail

# 애플리케이션 계정과 pgvector를 새 데이터 디렉터리에서만 초기화합니다.
export WLP_APP_PASSWORD
WLP_APP_PASSWORD=$(cat /run/secrets/wlp_app_password)
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\getenv app_password WLP_APP_PASSWORD
CREATE EXTENSION IF NOT EXISTS vector;
CREATE ROLE wlp_app LOGIN PASSWORD :'app_password';
GRANT CONNECT ON DATABASE wlp TO wlp_app;
GRANT USAGE, CREATE ON SCHEMA public TO wlp_app;
SQL

if [[ -r /run/secrets/wlp_replication_password ]]; then
    export WLP_REPLICATION_PASSWORD
    WLP_REPLICATION_PASSWORD=$(cat /run/secrets/wlp_replication_password)
    psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\getenv replica_password WLP_REPLICATION_PASSWORD
CREATE ROLE wlp_replica LOGIN REPLICATION PASSWORD :'replica_password';
SQL
fi
