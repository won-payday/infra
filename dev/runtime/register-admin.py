#!/usr/bin/env python3
"""DEV 담당자만 실제 Ubuntu 호스트의 승인된 경로에서 실행. 키를 명령행/환경/로그에 넣지 않는다."""
import argparse
import base64
import datetime as dt
import getpass
import os
from pathlib import Path
import re
import stat
import sys
from urllib.parse import urlsplit

def validate(origin, start, end, token, ticket):
    uri = urlsplit(origin)
    if (uri.scheme != "https" or not uri.hostname or uri.username is not None
            or uri.path or uri.query or uri.fragment or not re.fullmatch(r"https://[A-Za-z0-9.-]+(?::[0-9]{1,5})?", origin)
            or (uri.port is not None and not 1 <= uri.port <= 65535)):
        raise ValueError("origin must be an approved HTTPS origin without path")
    def instant(value):
        if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", value):
            raise ValueError("use UTC ISO 8601 seconds (Z)")
        return dt.datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc)
    a, b = instant(start), instant(end)
    if not 0 < (b - a).total_seconds() <= 86400 or a.timestamp() <= 0:
        raise ValueError("approved window must be positive and at most 24h")
    if b <= dt.datetime.now(dt.timezone.utc):
        raise ValueError("approved window already expired")
    for key in (token, ticket):
        if not re.fullmatch(r"[A-Za-z0-9_-]{43}", key):
            raise ValueError("key format")
        decoded = base64.urlsafe_b64decode(key + "=")
        if (len(decoded) != 32 or not any(decoded)
                or base64.urlsafe_b64encode(decoded).decode().rstrip("=") != key):
            raise ValueError("key encoding")
    if token == ticket:
        raise ValueError("keys must be distinct")

def main():
    parser = argparse.ArgumentParser(description="Register initial approved DEV administrator settings")
    parser.add_argument("--origin", required=True)
    parser.add_argument("--starts-at", required=True)
    parser.add_argument("--ends-at", required=True)
    args = parser.parse_args()
    root = Path(os.environ.get("WLP_DEV_SECRETS_DIR", "/srv/project/.wlp-dev-secrets"))
    if not root.is_absolute() or not root.is_dir() or root.is_symlink():
        raise ValueError("existing approved secret directory required")
    info = root.stat()
    if stat.S_IMODE(info.st_mode) != 0o700 or info.st_uid != os.geteuid():
        raise ValueError("run as the existing secret directory owner (0700)")
    path = root / "admin.properties"
    if path.exists() or path.is_symlink():
        raise ValueError("existing admin file: preserve it; coordinate any rotation separately")
    if not sys.stdin.isatty() or not sys.stderr.isatty():
        raise ValueError("interactive terminal required; no piped keys")
    token = getpass.getpass("APP_ADMIN_TOKEN (hidden): ")
    ticket = getpass.getpass("APP_ADMIN_TICKET_KEY (hidden): ")
    validate(args.origin, args.starts_at, args.ends_at, token, ticket)
    # 고정 승인 대상과 학생 지급은 별도 승인. 최초 등록은 목록/인증 검증부터.
    values = {
        "app.admin.enabled": "true",
        "app.admin.access-controls-approved": "true",
        "app.admin.token": token,
        "app.admin.ticket-key": ticket,
        "app.admin.origin": args.origin,
        "app.admin.starts-at": args.starts_at,
        "app.admin.ends-at": args.ends_at,
        "app.admin.targets": "",
        "app.admin.student-targets-enabled": "false",
    }
    # 동일 디렉터리의 완성된 임시 파일을 hard link로 설치: 기존 파일 덮어쓰기 금지.
    import tempfile
    fd, tmp = tempfile.mkstemp(prefix=".admin.", dir=root)
    try:
        with os.fdopen(fd, "w", encoding="ascii") as out:
            for key, value in values.items():
                out.write(f"{key}={value}\n")
            out.flush()
            os.fsync(out.fileno())
            os.fchmod(out.fileno(), 0o444)
        os.link(tmp, path, follow_symlinks=False)
    finally:
        os.unlink(tmp)
    print("DEV administrator configuration registered (values hidden). Recreate WAS only after review.")
    print("Set WLP_DEV_ADMIN_PROPERTIES_FILE in the approved host AND Jenkins deploy environment.")

if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, EOFError, KeyboardInterrupt):
        # 예외 원문(경로/입력)을 출력하지 않는다.
        print("Administrator registration refused. Check owner/mode, existing file, approved window and key format.", file=sys.stderr)
        sys.exit(1)
