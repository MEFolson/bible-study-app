#!/usr/bin/env bash
# Pack the database CI built for this commit. Checks its sha256.
# Does not download the upstream texts and does not use the v1.0.0 release file.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
mkdir -p data/build
if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
  export GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  if [ -z "$GH_TOKEN" ]; then
    echo "GH_TOKEN is required to download the database CI built"
    exit 1
  fi
  run_id=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yml --commit "$GITHUB_SHA" --status success --json databaseId --jq '.[0].databaseId')
  if [ -z "$run_id" ] || [ "$run_id" = "null" ]; then
    echo "No successful CI run for $GITHUB_SHA. Run CI first. This job uses the database that run built, checked by sha256."
    exit 1
  fi
  rm -rf "${RUNNER_TEMP:-/tmp}/reviewed-db"
  mkdir -p "${RUNNER_TEMP:-/tmp}/reviewed-db"
  gh run download "$run_id" --repo "$GITHUB_REPOSITORY" --name bible-sqlite-1.0.3 --dir "${RUNNER_TEMP:-/tmp}/reviewed-db"
  if command -v python3 >/dev/null 2>&1; then PY=python3; else PY=python; fi
  "$PY" -c 'import gzip,shutil,sys; shutil.copyfileobj(gzip.open(sys.argv[1],"rb"), open(sys.argv[2],"wb"))' \
    "${RUNNER_TEMP:-/tmp}/reviewed-db/bible-1.0.3.sqlite.gz" data/build/bible.sqlite
fi
if [ ! -f data/build/bible.sqlite ]; then
  echo "data/build/bible.sqlite is missing. On a runner this script downloads the CI artifact. Locally, run .github/scripts/build_bible_db.sh first."
  exit 1
fi
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum -c pipeline/expected/bible.sha256
else
  shasum -a 256 -c pipeline/expected/bible.sha256
fi
cd app
flutter pub get
if command -v python3 >/dev/null 2>&1; then python3 tool/pack_db.py; else python tool/pack_db.py; fi
