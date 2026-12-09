#!/usr/bin/env bash
set -euo pipefail
umask 077

# 발급 CLI의 QR= 행만 로컬에서 변환한다. 실제 URL/코드는 출력하지 않는다.
# 기존 산출물은 덮어쓰지 않고, 신규 출력 디렉터리만 사용한다.
if [[ $# -ne 2 ]]; then
  echo 'Usage: render-judge-qr.sh <issued-file> <new-output-directory>' >&2
  exit 2
fi
input=$1
output=$2
fail() { echo 'QR_RENDER_FAILED: check private input, format and output path' >&2; exit 1; }
[[ -f "$input" && ! -L "$input" && -O "$input" ]] || fail
[[ $(stat -c '%a' -- "$input") == 600 ]] || fail
[[ $(stat -c '%a' -- "$(dirname -- "$input")") == 700 ]] || fail
[[ $(stat -c '%s' -- "$input") -le 1024 ]] || fail
command -v qrencode >/dev/null || { echo 'QR_RENDER_FAILED: qrencode required' >&2; exit 1; }
qr=''
pc=''
while IFS= read -r line || [[ -n "$line" ]]; do
  case "$line" in
    QR=*) [[ -z "$qr" ]] || fail; qr=${line#QR=} ;;
    PC_CODE=*) [[ -z "$pc" ]] || fail; pc=${line#PC_CODE=} ;;
    *) fail ;;
  esac
done < "$input"
[[ "$qr" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?/judge/?\#invite=[A-Za-z0-9_-]{43}$ ]] || fail
[[ "$pc" =~ ^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$ ]] || fail
parent=$(dirname -- "$output")
[[ -d "$parent" && ! -L "$parent" && -O "$parent" ]] || fail
[[ $(stat -c '%a' -- "$parent") == 700 ]] || fail
mkdir -m 700 -- "$output" || fail
# URL은 stdin 전달: 명령행 인자 및 로그에 노출하지 않는다.
printf '%s' "$qr" | qrencode -l M -s 10 -m 4 -o "$output/judge-qr.png"
printf '%s\n' "$pc" > "$output/pc-code.txt"
chmod 600 -- "$output/judge-qr.png" "$output/pc-code.txt"
echo 'QR_RENDER_COMPLETE'
