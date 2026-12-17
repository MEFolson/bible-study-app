#!/usr/bin/env bash
# Build data/build/bible.sqlite from the sources of this branch.
# Replaces the published v1.0.0 database. Does not publish a release.
set -euo pipefail
cd "$(dirname "$0")/../.."
if ! python3 -c 'import lxml' >/dev/null 2>&1; then
  python3 -m pip install --user --disable-pip-version-check lxml \
    || python3 -m pip install --user --disable-pip-version-check --break-system-packages lxml
fi
# A user install is not visible to a process that started before the folder existed.
USER_SITE="$(python3 -c 'import site; print(site.getusersitepackages())')"
export PYTHONPATH="${USER_SITE}${PYTHONPATH:+:$PYTHONPATH}"
python3 -c 'import lxml; print("lxml", lxml.__file__)'
python3 pipeline/fetch.py
python3 pipeline/build.py
python3 - <<'PY'
import hashlib
from pathlib import Path
p = Path("data/build/bible.sqlite")
h = hashlib.sha256()
with p.open("rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
print(f"bible.sqlite bytes={p.stat().st_size} sha256={h.hexdigest()}")
PY
