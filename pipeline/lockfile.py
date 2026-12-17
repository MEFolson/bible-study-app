"""Pinned commits and file hashes in pipeline/sources.lock.json.

fetch.py checks every download against this file. A file whose bytes changed upstream
is a failure, not a silent new text.
"""
import hashlib, json, subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCK_PATH = Path(__file__).resolve().parent / "sources.lock.json"

def load():
    return json.loads(LOCK_PATH.read_text(encoding="utf-8"))

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()

def sha256_dir(path):
    """Hash of the file names and bytes, in path order. Ignores .git."""
    h = hashlib.sha256()
    root = Path(path)
    files = [p for p in root.rglob("*") if p.is_file() and ".git" not in p.parts]
    for p in sorted(files, key=lambda item: item.relative_to(root).as_posix()):
        h.update(p.relative_to(root).as_posix().encode())
        h.update(b"\0")
        h.update(p.read_bytes())
        h.update(b"\0")
    return h.hexdigest()

def checksum_for(key, lock=None):
    """Checksum stored on a source row. None if this lock has no entry for key."""
    lock = lock or load()
    files = lock.get("files", {})
    if key in files:
        return "sha256:" + files[key]["sha256"]
    dirs = lock.get("directories", {})
    if key in dirs:
        return "sha256:" + dirs[key]["sha256"]
    commits = lock.get("commits", {})
    if key in commits:
        return "git:" + commits[key]["commit"]
    return None

def _head(path):
    proc = subprocess.run(["git", "-C", str(path), "rev-parse", "HEAD"], capture_output=True, text=True)
    if proc.returncode != 0:
        return None
    return proc.stdout.strip()

def verify(lock=None):
    """Raise SystemExit if a pinned file, directory or commit does not match."""
    lock = lock or load()
    bad = []
    for rel, info in lock.get("files", {}).items():
        path = ROOT / rel
        if not path.is_file():
            bad.append(f"missing {rel}")
            continue
        got = sha256_file(path)
        if got != info["sha256"]:
            bad.append(f"{rel} sha256 {got} != {info['sha256']}")
    for rel, info in lock.get("directories", {}).items():
        path = ROOT / rel
        if not path.is_dir():
            bad.append(f"missing directory {rel}")
            continue
        got = sha256_dir(path)
        if got != info["sha256"]:
            bad.append(f"{rel} sha256 {got} != {info['sha256']}")
    for name, info in lock.get("commits", {}).items():
        path = ROOT / "src" / "dl" / name
        if not path.exists():
            bad.append(f"missing checkout {name}")
            continue
        got = _head(path)
        if got != info["commit"]:
            bad.append(f"{name} commit {got} != {info['commit']}")
    if bad:
        raise SystemExit("source lock mismatch:\n" + "\n".join(bad))
