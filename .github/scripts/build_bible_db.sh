#!/usr/bin/env bash
# Build data/build/bible.sqlite from the pinned sources in pipeline/sources.lock.json.
# The database timestamp is fixed, so a repeat build has the same sha256.
# Does not publish a release.
set -euo pipefail
cd "$(dirname "$0")/../.."
if command -v python3.12 >/dev/null 2>&1; then PY=python3.12
elif command -v python3 >/dev/null 2>&1; then PY=python3
else PY=python
fi
"$PY" -c 'import sys,sqlite3; print("python", sys.version.split()[0], "sqlite", sqlite3.sqlite_version)'
if ! "$PY" -c 'import lxml' >/dev/null 2>&1; then
  "$PY" -m pip install --user --disable-pip-version-check lxml \
    || "$PY" -m pip install --user --disable-pip-version-check --break-system-packages lxml
fi
# A user install is not visible to a process that started before the folder existed.
USER_SITE="$("$PY" -c 'import site; print(site.getusersitepackages())')"
export PYTHONPATH="${USER_SITE}${PYTHONPATH:+:$PYTHONPATH}"
"$PY" -c 'import lxml; print("lxml", lxml.__file__)'
"$PY" pipeline/fetch.py
"$PY" pipeline/build.py
"$PY" - <<'PY'
import hashlib
from pathlib import Path
p = Path("data/build/bible.sqlite")
h = hashlib.sha256()
with p.open("rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
print(f"bible.sqlite bytes={p.stat().st_size} sha256={h.hexdigest()}")
PY
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum -c pipeline/expected/bible.sha256
else
  shasum -a 256 -c pipeline/expected/bible.sha256
fi
