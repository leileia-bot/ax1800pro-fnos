#!/usr/bin/env python3
"""Patch fnOS network settings UI to hide AX1800 Pro bridge slave ports.

fnOS stock network settings lists every NetworkManager Ethernet device as an
independent NIC.  On AX1800 Pro all four front ports are bridge slaves of
br-lan1, so stock UI shows them as DHCP ports with no IP while the real DHCP
lease lives on br-lan1.  Filter those slave cards from the normal interface
list so the page shows the actual logical interface (br-lan1) with its IP.
"""
import argparse
import os
import sys
from pathlib import Path

OLD = "JSON.parse(JSON.stringify(e)).sort((e,t)=>e.index-t.index)"
NEW = 'JSON.parse(JSON.stringify(e)).filter(e=>!["lan1","lan2","lan3","wan"].includes(e.name)).sort((e,t)=>e.index-t.index)'
MARKER = '!["lan1","lan2","lan3","wan"].includes(e.name)'


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("root", nargs="?", default="/", help="fnOS rootfs root (default: /)")
    args = ap.parse_args()
    root = Path(args.root)
    files = sorted((root / "usr/trim/www/assets").glob("Setting-*.js"))
    if not files:
        print(f"ERROR: Setting-*.js not found under {root}/usr/trim/www/assets", file=sys.stderr)
        return 1

    changed = 0
    for path in files:
        text = path.read_text(encoding="utf-8")
        if MARKER in text:
            print(f"already patched: {path}")
            continue
        if text.count(OLD) != 1:
            print(f"ERROR: unexpected Setting bundle layout in {path} (matched {text.count(OLD)} replacement anchors)", file=sys.stderr)
            return 1
        patched = text.replace(OLD, NEW, 1)
        backup = path.with_name(path.name + ".orig")
        if not backup.exists():
            backup.write_text(text, encoding="utf-8")
            os.chmod(backup, path.stat().st_mode & 0o777)
        tmp = path.with_name(path.name + ".tmp")
        tmp.write_text(patched, encoding="utf-8")
        os.chmod(tmp, path.stat().st_mode & 0o777)
        os.replace(tmp, path)
        print(f"patched: {path}")
        changed += 1

    print(f"done, patched {changed} file(s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
