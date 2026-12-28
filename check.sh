#!/bin/bash
# Usage: bash check.sh /path/to/patched/checkout
# Each binary is built in a separate temporary source tree using cached crates.
set -euo pipefail
umask 077
test "$#" = 1
repo=$(cd "$1" && pwd -P)
here=$(cd "$(dirname "$0")" && pwd -P)
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
tmp=$(mktemp -d "${TMPDIR:-/tmp}/check-2095.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
export CARGO_NET_OFFLINE=true RUSTUP_AUTO_INSTALL=0
rustc -V
for side in main patched; do
  echo "[$side]"
  dst="$tmp/$side"
  mkdir -p "$dst"
  git -C "$repo" archive "$base" clients | tar -xf - -C "$dst"
  src=clients/core/src/privacy.rs
  if [ "$side" = patched ]; then cp "$repo/$src" "$dst/$src"; fi
  mkdir -p "$dst/clients/core/examples"
  cp "$here/check_rows.rs" "$here/check_alloc.rs" "$dst/clients/core/examples/"
  export CARGO_TARGET_DIR="$dst/target"
  (cd "$dst" && cargo build -q -j 2 --offline --locked --manifest-path clients/Cargo.toml \
    -p freefall-client-core --example check_rows --example check_alloc)
  "$dst/target/debug/examples/check_rows" > "$dst/rows.jsonl"
  rc=0
  "$dst/target/debug/examples/check_alloc" || rc=$?
  echo "constant-count check exited $rc"
  if [ "$side" = main ]; then test "$rc" = 1; else test "$rc" = 0; fi
done
cmp "$tmp/main/rows.jsonl" "$tmp/patched/rows.jsonl"
echo "PASS: byte-identical numbered rows, truncation flags and gate rows"
python3 -I -c 'import hashlib,sys; print("JSONL SHA-256",hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$tmp/main/rows.jsonl"
