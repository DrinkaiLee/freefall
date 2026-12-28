#!/usr/bin/env bash
# Pass a local clone with both commits and a mode listed in README.md.
# The input checkout is read only. All operations run in a temporary clone.
set -euo pipefail
umask 077
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
head=9115768204ccc16a4756536372543f2c972abdf7
expected=49b9e51401f0caf479e91d5bb6d29ed3c9948e26
kit=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "${1:?Pass a Freefall clone}" && git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
git clone -q --shared --no-checkout "$repo" "$tmp/src"
cd "$tmp/src"
git checkout -q --detach "$base"
git -c user.name=Replay -c user.email=replay@example.invalid -c core.hooksPath=/dev/null merge -q --no-commit --no-ff "$head"
test "$(git write-tree)" = "$expected"
echo "Verified PR #2086 merged tree $expected"
case "${2:-verify}" in
  verify) exit 0 ;;
  simulator)
    # Local main and all benchmark files here belong to the throwaway clone.
    git branch -f main "$base"
    mkdir "$tmp/main"
    git archive "$base" | tar -xf - -C "$tmp/main"
    make venv
    .venv/bin/python scripts/latency_bench.py --baseline main
    .venv/bin/python scripts/latency_bench.py --compare main
    rc1=0
    rc2=0
    (cd "$tmp/main" && make venv && .venv/bin/python scripts/e2e_suite.py --backend sim --agent stub --cases 100 --check) || rc1=$?
    .venv/bin/python scripts/e2e_suite.py --backend sim --agent stub --cases 100 --check || rc2=$?
    echo "100-case status on main $rc1 and on PR $rc2"
    test "$rc1" = 0 && test "$rc2" = 0
    ;;
  bench) bash "$kit/bench.sh" "$PWD" ;;
  check) bash "$kit/check.sh" "$PWD" ;;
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
    path=app/Tests/FreefallClientTests/DirectPayloadTests.swift
    cp "$path" "$tmp/main/$path"
    focus=DirectPayloadTests
    symptom='probe.paths → [[]]'
    rc=0
    (cd "$tmp/main" && app/scripts/test.sh -j 3 --filter "$focus") >"$tmp/before.log" 2>&1 || rc=$?
    cat "$tmp/before.log"
    test "$rc" -ne 0
    grep -Fq "$symptom" "$tmp/before.log"
    app/scripts/test.sh -j 3 --filter "$focus"
    app/scripts/test.sh -j 3 --skip-build --filter typedEventsMatchTheDynamicWireFormat
    ;;
  *) echo "See README.md for supported modes" >&2; exit 2 ;;
esac
