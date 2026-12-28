#!/usr/bin/env bash
# Run from the updated PR checkout with the project's Python dev environment active.
set -euo pipefail
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ff1888.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp" PYTHONDONTWRITEBYTECODE=1 PYTEST_DISABLE_PLUGIN_AUTOLOAD=1 PYTHONPATH=src
export HOME="$tmp" COLUMNS=80
mkdir "$tmp/tree"
git archive "$base" src tests docs/install.sh pyproject.toml | tar -x -C "$tmp/tree"
cp tests/test_install_script.py "$tmp/tree/tests/"
echo "Freefall #1888 | Local file mirror | Temporary install directory"
echo "macOS $(sw_vers -productVersion) / $(sysctl -n machdep.cpu.brand_string) / $(python -V)"
curl --version | awk 'NR == 1 {print $1, $2}'
for mode in plain retry; do
  args=()
  if [ "$mode" = retry ]; then args=(--retry 2); fi
  rc=0
  curl -fsSL --proto '=https,file' --proto-redir '=https' ${args[@]+"${args[@]}"} \
    -o "$tmp/$mode" "file://$tmp/missing" 2>"$tmp/err" || rc=$?
  exists=no
  if [ -e "$tmp/$mode" ]; then exists=yes; fi
  echo "Missing file ($mode) | exit $rc | output file $exists | $(head -n 1 "$tmp/err" | cut -d' ' -f1-2)"
done
echo "pytest selector: invalid_checksum or empty_download or missing_release"
for side in main pr; do
  if [ "$side" = pr ]; then cp docs/install.sh "$tmp/tree/docs/"; fi
  echo
  echo "$side | base ${base:0:7} | install.sh blob $(git hash-object "$tmp/tree/docs/install.sh" | cut -c1-12)"
  (
    cd "$tmp/tree"
    python - <<'PY'
import hashlib, os, subprocess, tempfile
from pathlib import Path

with tempfile.TemporaryDirectory() as tmp:
    mirror = Path(tmp)
    name = "Freefall-linux-x86_64.AppImage"
    (mirror / name).write_bytes(b"")
    (mirror / "SHA256SUMS").write_text(f"{hashlib.sha256(b'').hexdigest()}  {name}\n")
    dest = mirror / "bin"
    dest.mkdir()
    installed = dest / "freefall"
    installed.write_bytes(b"previous version")
    env = dict(PATH=os.environ["PATH"], HOME=tmp, TMPDIR=tmp, FREEFALL_NO_OPEN="1",
               FREEFALL_OS="Linux", FREEFALL_ARCH="x86_64",
               FREEFALL_RELEASE_URL=mirror.as_uri(), FREEFALL_INSTALL_DIR=str(dest))
    result = subprocess.run(["sh", "docs/install.sh"], env=env, capture_output=True, text=True)
    print("Empty AppImage with matching digest | installer exit", result.returncode)
    print("Prior installation preserved:", installed.read_bytes() == b"previous version")
PY
    rc=0
    python -m pytest -p no:cacheprovider tests/test_install_script.py \
      -k 'invalid_checksum or empty_download or missing_release' --tb=no -rN --color=no || rc=$?
    if [ "$side" = main ]; then test "$rc" -eq 1; else test "$rc" -eq 0; fi
  )
done
