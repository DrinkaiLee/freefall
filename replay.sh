#!/usr/bin/env bash
# Pass a local clone with both commits and a mode listed in README.md.
# The input checkout is read only. All operations run in a temporary clone.
set -euo pipefail
umask 077
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
head=1f267d677187948214fcf1b85d13e9673fa86391
expected=d6cd0e7d8682fd06b30369eff36c0436430b1acc
kit=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "${1:?Pass a Freefall clone}" && git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
git clone -q --shared --no-checkout "$repo" "$tmp/src"
cd "$tmp/src"
git checkout -q --detach "$base"
git -c user.name=Replay -c user.email=replay@example.invalid -c core.hooksPath=/dev/null merge -q --no-commit --no-ff "$head"
test "$(git write-tree)" = "$expected"
echo "Verified PR #1888 merged tree $expected"
case "${2:-verify}" in
  verify) exit 0 ;;
  test) bash "$kit/repro.sh" ;;
  suite)
    sh -n docs/install.sh
    shellcheck -s sh docs/install.sh
    git diff --cached --check "$base" -- docs/install.sh tests/test_install_script.py
    ruff check tests/test_install_script.py
    ruff format --check tests/test_install_script.py
    PYTHONPATH=src PYTEST_DISABLE_PLUGIN_AUTOLOAD=1 python -m pytest -o addopts= -q -p no:cacheprovider tests/test_install_script.py -rs --tb=short
    ;;
  *) echo "See README.md for supported modes" >&2; exit 2 ;;
esac
