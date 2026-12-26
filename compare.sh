#!/bin/bash
# Run with the PR checkout as the sole argument. Swift Command Line Tools required.
set -euo pipefail
umask 077
test "$#" = 1
repo=$(cd "$1" && pwd -P)
here=$(cd "$(dirname "$0")" && pwd -P)
base=855d3eeb535fd69f07bb223c2dac695e5e71addf
src=app/Sources/FreefallClient/FrameGate.swift
tmp=$(mktemp -d "${TMPDIR:-/tmp}/crop-bounds.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
git -C "$repo" show "$base:$src" > "$tmp/FrameGate.swift"
for side in main patch; do
  if [ "$side" = patch ]; then cp "$repo/$src" "$tmp/FrameGate.swift"; fi
  echo "[$side]"
  swiftc -swift-version 5 "$tmp/FrameGate.swift" "$here/main.swift" -o "$tmp/check"
  "$tmp/check"
done
