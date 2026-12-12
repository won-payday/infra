#!/usr/bin/env bash
set -euo pipefail
destination=${1:?packages directory}
mkdir -p "$destination"
(
    cd "$destination"
    base=https://deb.debian.org/debian/pool/main/p/pg-auto-failover
    for file in pg-auto-failover-cli_2.2-2_amd64.deb postgresql-17-auto-failover_2.2-2_amd64.deb; do
        curl -fsS --retry 2 "$base/$file" -o "$file"
    done
    curl -fsS --retry 2 "https://deb.debian.org/debian/pool/main/n/ncurses/libncurses6_6.5+20250216-2_amd64.deb" -o "libncurses6_6.5+20250216-2_amd64.deb"
    sha256sum -c <<'SHA'
e00cbcc8c0826993f881f492c05f33ba8d79b5375dc5a2ab59c82e0c7b9179a9  libncurses6_6.5+20250216-2_amd64.deb
af42905f604a4f89809a28b9866bfc971f5cac3397c8e157e7438a7903c68812  pg-auto-failover-cli_2.2-2_amd64.deb
b0b4e24a8ad8073f51cfd522c120265ae209fb546846ce984290d93783494fb3  postgresql-17-auto-failover_2.2-2_amd64.deb
SHA
)
