#!/usr/bin/env bash
set -euo pipefail
umask 077
role=$1 region=$2 prefix=$3 vpc=$4 volume=$5 bucket=$6
stack_name=${7:-wlp-prd-ha}
monitor_enabled=${8:-no}
primary="$vpc.31.10"
config=/var/lib/wlp
data=/var/lib/wlp-db
nginx=nginx:1.30.8-alpine@sha256:8eb04fe3b385090e9aa02961f77398ad09b6bf33ab07f6669a5bb7acce22c0d3
postgres=pgvector/pgvector:0.8.7-pg17@sha256:b513c48566e4777cd3370451400000c78eda6a08131d68f4c31d4a76f27bd8fd
install -d -m 0700 "$config"
printf '%s\n' "$role" > "$config/role"
printf '%s\n' "$role" "$region" "$prefix" "$vpc" "$volume" "$bucket" "$stack_name" > "$config/node"
if [[ $role == primary || $role == replica ]]; then
    disk="/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${volume//-/}"
    for _ in $(seq 1 90); do
        [[ -b $disk ]] && break
        sleep 5
    done
    [[ -b $disk ]] || { printf '전용 DB 볼륨 연결 실패\n' >&2; exit 1; }
    command -v mkfs.xfs >/dev/null || dnf install -y xfsprogs
    install -d -m 0700 "$data"
    if ! blkid -s TYPE -o value "$disk" >/dev/null; then
        # 전용 볼륨에 기존 파일시스템이나 파티션 흔적이 있으면 포맷하지 않습니다.
        [[ $(lsblk -nr -o TYPE "$disk") == disk && -z $(wipefs -n --noheadings "$disk") ]] ||
            { printf 'DB 볼륨에 기존 데이터 서명이 있습니다\n' >&2; exit 1; }
        mkfs.xfs "$disk"
    fi
    [[ $(blkid -s TYPE -o value "$disk") == xfs ]]
    uuid=$(blkid -s UUID -o value "$disk")
    expected="UUID=$uuid $data xfs defaults,nofail 0 2"
    current=$(awk -v p="$data" '$2==p' /etc/fstab)
    if [[ -z $current ]]; then
        printf '%s\n' "$expected" >> /etc/fstab
    else
        [[ $current == "$expected" ]]
    fi
    systemctl daemon-reload
    mountpoint -q "$data" || mount "$data"
    [[ $(findmnt -n -o UUID --mountpoint "$data") == "$uuid" ]]
    install -d -m 0755 /etc/systemd/system/docker.service.d
    printf '[Unit]\nRequiresMountsFor=%s\n' "$data" > /etc/systemd/system/docker.service.d/wlp-db.conf
fi
if ! rpm -q docker >/dev/null; then
    # AL2023 AMI의 버전 고정 저장소에서 Docker의 정확한 패키지 버전을 조회합니다.
    docker_rpm=$(dnf -q repoquery --latest-limit 1 --arch x86_64 --qf '%{name}-%{version}-%{release}.%{arch}' docker)
    [[ $docker_rpm =~ ^docker-[0-9][a-zA-Z0-9._-]+\.x86_64$ ]]
    dnf install -y "$docker_rpm"
fi
systemctl daemon-reload
systemctl enable --now docker

secret() {
    local name=$1 target=$2 value
    value=$(aws ssm get-parameter --with-decryption --region "$region" \
        --name "$prefix/$name" --query Parameter.Value --output text)
    [[ $value =~ ^[a-f0-9]{64}$ ]] || { printf 'SSM 파라미터 형식 오류: %s\n' "$name" >&2; return 1; }
    if [[ ! -e $target ]]; then
        (set -o noclobber; printf '%s\n' "$value" > "$target")
        chmod 0444 "$target"
    fi
    [[ $(cat "$target") == "$value" ]] || { printf '기존 비밀번호 회전은 별도 절차가 필요합니다\n' >&2; return 1; }
}

start_or_create() {
    local name=$1
    shift
    if docker container inspect "$name" >/dev/null 2>&1; then
        [[ $(docker inspect -f '{{.State.Running}}' "$name") == true ]] || docker start "$name"
    else
        docker run -d --restart unless-stopped --log-driver local --log-opt max-size=10m --log-opt max-file=3 --name "$name" "$@"
    fi
}

start_ha() {
    local mode=$1 mount_dir=$2 container=$3 mem=$4
    local image=wlp-prd-ha:pg17-v2.2 root=/opt/wlp/prd/ha
    install -d -m 0700 "$mount_dir"
    install -d -m 0711 "$config/ha-secrets"
    secret ha-monitor "$config/ha-secrets/ha-monitor"
    if [[ $mode != monitor ]]; then
        secret replication "$config/ha-secrets/replication"
        if [[ $mode == db-a ]]; then secret app "$config/ha-secrets/app"; fi
    fi
    if ! docker image inspect "$image" >/dev/null 2>&1; then
        docker build --network none --pull=false -t "$image" "$root"
    fi
    start_or_create "$container" --network host --memory "$mem" --stop-timeout 90 \
        -e "WLP_HA_MONITOR=$vpc.12.10" -e "WLP_HA_DB_A=$vpc.31.10" -e "WLP_HA_DB_B=$vpc.32.10" \
        -e "WLP_HA_APP_IPS=$vpc.21.10 $vpc.22.10" \
        --mount "type=bind,src=$mount_dir,dst=/state" \
        --mount "type=bind,src=$config/ha-secrets,dst=/run/wlp-ha,readonly" "$image" "$mode"
}

case "$role" in
    web)
        cat > "$config/gateway.conf" <<CONF
upstream app_was {
    zone app_was 64k;
    server $vpc.21.10:8080 max_fails=2 fail_timeout=5s;
    server $vpc.22.10:8080 max_fails=2 fail_timeout=5s;
}
server {
    listen 80;
    location = /healthz { proxy_pass http://127.0.0.1:18082/; }
    location /api/ {
        proxy_connect_timeout 2s;
        proxy_read_timeout 120s;
        proxy_http_version 1.1;
        proxy_set_header Connection "";
        proxy_buffering off;
        proxy_next_upstream_tries 2;
        proxy_next_upstream error timeout http_502 http_503 http_504;
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$http_x_forwarded_proto;
        proxy_pass http://app_was;
    }
    location / { proxy_pass http://127.0.0.1:18082; }
}
CONF
        start_or_create wlp-web -p 127.0.0.1:18082:80 \
            -v /opt/wlp/prd/stub-web.conf:/etc/nginx/conf.d/default.conf:ro "$nginx"
        start_or_create wlp-gateway --network host \
            -v "$config/gateway.conf:/etc/nginx/conf.d/default.conf:ro" "$nginx"
        if [[ $monitor_enabled == yes ]]; then
            start_ha monitor "$config/ha-monitor" wlp-db-monitor 384m
        fi
        ;;
    was)
        # WAS별 비밀값 없는 설정을 루트 EBS에 저장합니다. API 키는 배포 시에만 조회합니다.
        ai_provider=${9:-none} ai_model=${10:-gpt-5-mini}
        [[ $ai_provider == none || $ai_provider == openai ]]
        [[ $ai_model =~ ^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}$ ]]
        if [[ ! -e $config/ai-runtime ]]; then
            (set -o noclobber; printf '%s\n' "$ai_provider" "$ai_model" > "$config/ai-runtime")
        fi
        secret app "$config/app"
        secret jwt "$config/jwt-secret"
        start_or_create wlp-was -p 8080:8080 \
            -v /opt/wlp/prd/stub-was.conf:/etc/nginx/conf.d/default.conf:ro "$nginx"
        if [[ ! -f $config/primary ]]; then printf '%s\n' "$primary" > "$config/primary"; fi
        ;;
    primary|replica)
        if [[ $role == primary ]]; then ha_role=db-a; else ha_role=db-b; fi
        start_ha "$ha_role" "$data" wlp-postgres 1400m
        ;;
    *) printf '지원하지 않는 노드 역할\n' >&2; exit 2 ;;
esac

if [[ $role == primary || $role == replica ]]; then
        printf '%s\n' "$region" "$bucket" > "$config/backup-target"
        cat > /etc/systemd/system/wlp-pg-backup.service <<'SERVICE'
[Unit]
Description=Upload WLP PostgreSQL logical backup to S3
After=docker.service network-online.target
Requires=docker.service
RequiresMountsFor=/var/lib/wlp-db
StartLimitIntervalSec=20min
StartLimitBurst=4
[Service]
Type=oneshot
Restart=on-failure
RestartSec=2min
ExecStart=/bin/bash /opt/wlp/prd/pg-backup.sh scheduled
SERVICE
        cat > /etc/systemd/system/wlp-pg-backup.timer <<'TIMER'
[Unit]
Description=Daily WLP PostgreSQL backup
[Timer]
OnCalendar=*-*-* 20:30:00 Asia/Seoul
OnBootSec=10min
Persistent=true
[Install]
WantedBy=timers.target
TIMER
        systemctl daemon-reload
        systemctl enable --now wlp-pg-backup.timer
fi
