#!/usr/bin/env bash
# Pass a local clone with both commits and a mode listed in README.md.
# The input checkout is read only. All operations run in a temporary clone.
set -euo pipefail
umask 077
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
head=0b1524eac9a930f0f694409f19c494344afec21b
expected=9ae8edd4551d968669e83d15ec369d86674bf811
kit=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "${1:?Pass a Freefall clone}" && git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
git clone -q --shared --no-checkout "$repo" "$tmp/src"
cd "$tmp/src"
git checkout -q --detach "$base"
git -c user.name=Replay -c user.email=replay@example.invalid -c core.hooksPath=/dev/null merge -q --no-commit --no-ff "$head"
test "$(git write-tree)" = "$expected"
echo "Verified PR #2095 merged tree $expected"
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
  test) bash "$kit/reproduce-sharing.sh" "$PWD" ;;
  *) echo "See README.md for supported modes" >&2; exit 2 ;;
esac
