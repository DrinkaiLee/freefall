#!/usr/bin/env bash
# Run with the PR checked out. Requires Git, tar, Python 3, Rust and cached Cargo dependencies.
set -euo pipefail
repo=$(cd "${1:-.}" && git rev-parse --show-toplevel)
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
src=clients/core/src/privacy.rs
name=privacy::tests::candidates_in_one_dialog_share_text_before_the_cutoff
tmp=$(mktemp -d "${TMPDIR:-/tmp}/dialog-test.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
git -C "$repo" archive "$base" | tar -xf - -C "$tmp"
printf 'Upstream %s\nPatched privacy.rs blob %s\n' "$base" "$(git -C "$repo" hash-object "$src")"
cd "$tmp"
python3 - "$repo/$src" "$src" <<'PY'
from pathlib import Path
import sys
patched, base = [Path(arg) for arg in sys.argv[1:]]
text = patched.read_text()
start = text.index("    #[test]\n    fn candidates_in_one_dialog_share_text_before_the_cutoff()")
end = text.index("\n    }\n", start) + len("\n    }\n")
snippet = text[start:end]
main = base.read_text()
anchor = "    #[test]\n    fn elements_in_a_dialog_carry_its_title_and_text()"
assert main.count(anchor) == 1 and snippet not in main
base.write_text(main.replace(anchor, snippet + "\n" + anchor))
PY
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$tmp/target}"
export CARGO_NET_OFFLINE=true RUSTUP_AUTO_INSTALL=0
test_cmd=(cargo test --locked --offline -j 2 --manifest-path clients/Cargo.toml -p freefall-client-core --lib "$name" -- --exact)
printf 'Command: %s\n' "${test_cmd[*]}"
echo '[main + the single identical test]'
status=0
"${test_cmd[@]}" >before.log 2>&1 || status=$?
cat before.log
echo "Main exit $status"
test "$status" -eq 101
grep -Fq "test $name ... FAILED" before.log
grep -Fq 'assertion failed: std::ptr::eq(' before.log
echo '[same checkout with the PR privacy.rs]'
cp "$repo/$src" "$src"
"${test_cmd[@]}" 2>&1 | tee after.log
grep -Fq "test $name ... ok" after.log
echo 'Patched exit 0'
