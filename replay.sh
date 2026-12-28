#!/usr/bin/env bash
# Pass a local clone with both commits and a mode listed in README.md.
# The input checkout is read only. All operations run in a temporary clone.
set -euo pipefail
umask 077
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
head=63c9f6bb5b31e8ad8758b845a33559dced35528d
expected=dd7016b0c37de377bea491010283caa89595a784
kit=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "${1:?Pass a Freefall clone}" && git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
git clone -q --shared --no-checkout "$repo" "$tmp/src"
cd "$tmp/src"
git checkout -q --detach "$base"
git -c user.name=Replay -c user.email=replay@example.invalid -c core.hooksPath=/dev/null merge -q --no-commit --no-ff "$head"
test "$(git write-tree)" = "$expected"
echo "Verified PR #2087 merged tree $expected"
case "${2:-verify}" in
  verify) exit 0 ;;
  check) bash "$kit/compare.sh" "$PWD" ;;
  test|suite)
    if [ "$2" = suite ]; then make venv && make ci-swift-lint; fi
    mkdir "$tmp/home"
    export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home"
    export FREEFALL_KEYCHAIN_SERVICE="ai.freefall.tests.replay-$$" FREEFALL_KEYCHAIN_TESTS=0 FREEFALL_LIVE_AX=0
    export FREEFALL_E2E_TRANSIENT=0 FREEFALL_E2E_KEYS=0 FREEFALL_E2E_GUIDE=0 NO_COLOR=1
    if [ "$2" = suite ]; then
      app/scripts/test.sh -j 3
      exit 0
    fi
    mkdir "$tmp/main"
    git archive "$base" | tar -xf - -C "$tmp/main"
    path=app/Tests/FreefallCoreTests/CompanionTests.swift
    python3 - "$path" "$tmp/main/$path" <<'PY'
import sys
from pathlib import Path
src, dst = map(Path, sys.argv[1:])
pr = src.read_text()
start = pr.rindex('    @Test(arguments:', 0, pr.index('func recordingATaskPreservesMemoryThisBuildCannotRead'))
end = pr.index('    @Test func movingUnreadableMemoryAsideAllowsAFreshStart',start)
test = ''.join(line for line in pr[start:end].splitlines(keepends=True) if 'loadFailed' not in line and 'MemoryError.unreadable' not in line)
anchor = '    @Test func memoryIsCappedAndSkipsSecrets'
text = dst.read_text()
assert text.count(anchor)==1
dst.write_text(text.replace(anchor,test+anchor))
PY
    focus=recordingATaskPreservesMemoryThisBuildCannotRead
    symptom='Data(contentsOf: url) == original'
    rc=0
    (cd "$tmp/main" && app/scripts/test.sh -j 3 --filter "$focus") >"$tmp/before.log" 2>&1 || rc=$?
    cat "$tmp/before.log"
    test "$rc" -ne 0
    grep -Fq "$symptom" "$tmp/before.log"
    app/scripts/test.sh -j 3 --filter "$focus"
    app/scripts/test.sh -j 2 --skip-build --filter CompanionTests
    ;;
  *) echo "See README.md for supported modes" >&2; exit 2 ;;
esac
