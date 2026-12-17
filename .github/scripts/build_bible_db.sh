#!/usr/bin/env bash
# Build data/build/bible.sqlite from the pinned sources in pipeline/sources.lock.json.
# The database timestamp is fixed. The file bytes also depend on the SQLite library:
# they match pipeline/expected/bible.sha256 when the library is Ubuntu 26.04's
# libsqlite3-0 3.46.1-9ubuntu0.5, which is what GitHub's ubuntu-latest provides.
# A different SQLite build (for example Ubuntu 24.04's 3.45.1) is replaced for this
# script by that package. Does not publish a release.
set -euo pipefail
cd "$(dirname "$0")/../.."
if command -v python3.12 >/dev/null 2>&1; then PY=python3.12
elif command -v python3 >/dev/null 2>&1; then PY=python3
else PY=python
fi

SQLITE_VERSION="3.46.1-9ubuntu0.5"
SQLITE_DEB_SHA256="05cc6338ca5a99ade2db5318ec8f49fe806013ae3aad5ef1584bbeca0019bca1"
installed=""
if command -v dpkg-query >/dev/null 2>&1; then
  installed="$(dpkg-query -W -f '${Version}' libsqlite3-0 2>/dev/null || true)"
fi
if [ "$installed" != "$SQLITE_VERSION" ]; then
  cache="src/dl/sqlite-${SQLITE_VERSION}"
  deb="$cache/libsqlite3-0_${SQLITE_VERSION}_amd64.deb"
  mkdir -p "$cache"
  if [ ! -f "$deb" ] || ! echo "$SQLITE_DEB_SHA256  $deb" | sha256sum -c -; then
    rm -f "$deb"
    ok=0
    for url in \
      "https://archive.ubuntu.com/ubuntu/pool/main/s/sqlite3/libsqlite3-0_${SQLITE_VERSION}_amd64.deb" \
      "https://mirror.vtti.vt.edu/ubuntu/pool/main/s/sqlite3/libsqlite3-0_${SQLITE_VERSION}_amd64.deb"
    do
      if curl -fsSL -A "ZagrosBibleStudy/1.0.3" -o "$deb" "$url"; then
        ok=1
        break
      fi
    done
    [ "$ok" = 1 ]
    echo "$SQLITE_DEB_SHA256  $deb" | sha256sum -c -
  fi
  dpkg-deb -x "$deb" "$cache/root"
  export LD_PRELOAD="$cache/root/usr/lib/x86_64-linux-gnu/libsqlite3.so.0.8.6${LD_PRELOAD:+:$LD_PRELOAD}"
  echo "using $LD_PRELOAD"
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
