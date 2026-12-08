#!/usr/bin/env python3
"""Include MIT and provenance notices alongside the app, without altering its signature."""
from pathlib import Path
import sys, zipfile

ROOT = Path(__file__).resolve().parents[1]

def add_notices(package):
    with zipfile.ZipFile(package, 'a', compression=zipfile.ZIP_DEFLATED) as archive:
        if 'Exeunt.app/Contents/MacOS/Exeunt' not in archive.namelist():
            raise ValueError('Not an Exeunt deployment archive')
        for name in ['LICENSE', 'NOTICE']:
            data = (ROOT/name).read_bytes()
            if name in archive.namelist():
                if archive.read(name) != data:
                    raise ValueError('Archive already has a different '+name)
            else:
                archive.writestr(name, data)

if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('Usage: python3 tools/package-notices.py path/to/Exeunt.zip')
    add_notices(Path(sys.argv[1]))
