#!/usr/bin/env bash
set -euo pipefail
umask 077
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
mkdir -m 700 "$root/issued" "$root/print" "$root/bin"
cat > "$root/bin/qrencode" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
while [[ $# -gt 0 ]]; do
  if [[ $1 == -o ]]; then out=$2; shift 2; else shift; fi
done
cat > "$out"
STUB
chmod 700 "$root/bin/qrencode"
export PATH="$root/bin:$PATH"
token=$(printf '%043d' 0)
printf 'QR=https://example.invalid/judge#invite=%s\nPC_CODE=ABCD-EFGH-JKMN\n' "$token" > "$root/issued/test.txt"
tool=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/render-judge-qr.sh
bash "$tool" "$root/issued/test.txt" "$root/print/test"
[[ $(cat "$root/print/test/judge-qr.png") == "https://example.invalid/judge#invite=$token" ]]
[[ $(cat "$root/print/test/pc-code.txt") == 'ABCD-EFGH-JKMN' ]]
[[ $(stat -c '%a' "$root/print/test/judge-qr.png") == 600 ]]
if bash "$tool" "$root/issued/test.txt" "$root/print/test"; then exit 1; fi
chmod 644 "$root/issued/test.txt"
if bash "$tool" "$root/issued/test.txt" "$root/print/unsafe"; then exit 1; fi
chmod 600 "$root/issued/test.txt"
printf 'QR=https://example.invalid/other#invite=%s\nPC_CODE=ABCD-EFGH-JKMN\n' "$token" > "$root/issued/bad.txt"
if bash "$tool" "$root/issued/bad.txt" "$root/print/bad"; then exit 1; fi
