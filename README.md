# FrameGate small-crop bounds

Recorded on macOS 27.3, Apple M5 (arm64), Apple Swift 6.4.4. The two builds use the same regression test and synthetic BGRA frames. No desktop pixels or live input are involved.

- [Terminal recording](framegate.mp4) and [transcript](terminal.txt)
- [Swift Testing output](swift-tests.txt) for both runs and the complete FrameGateDriftTests suite
- [Per-case output](rectangles.txt) from the separate [geometry probe](main.swift)

The main build misses a changed pixel in three of the five cases. The patch passes all five. The seven reported issues on main are assertion failures across those three inputs. Rectangles use [x, y, width, height] with exclusive right and bottom edges.

## Reproduce with a local clone

Run this from a full clone containing upstream `855d3eeb535fd69f07bb223c2dac695e5e71addf` and the [patch commit](https://github.com/DrinkaiLee/freefall/commit/da831f9a027ac06c8ef82aef650539a6767ab735). These commands extract temporary copies. They leave the working tree alone.

```bash
set -eu
base=855d3eeb535fd69f07bb223c2dac695e5e71addf
patch=da831f9a027ac06c8ef82aef650539a6767ab735
tmp=$(mktemp -d)
mkdir "$tmp/before" "$tmp/after"
git archive "$base" app protocol | tar xf - -C "$tmp/before"
git archive "$patch" app protocol | tar xf - -C "$tmp/after"
testfile=app/Tests/FreefallClientTests/FrameGateDriftTests.swift
cp "$tmp/after/$testfile" "$tmp/before/$testfile"
testname=smallCropRectsContainChangedPixels
rc=0
(cd "$tmp/before" && app/scripts/test.sh -j 3 --filter "$testname") || rc=$?
echo "Main exit code (expected 1) $rc"
test "$rc" -eq 1
(cd "$tmp/after" && app/scripts/test.sh -j 3 --filter "$testname")
(cd "$tmp/after" && app/scripts/test.sh -j 3 --skip-build --filter FrameGateDriftTests)
```

Check that main actually reports the containment failures in the log. The recording uses `--skip-build` after the two initial builds.

For the separate geometry probe, place `compare.sh` and `main.swift` together and run `bash compare.sh /path/to/patched/freefall`. It compiles the actual FrameGate.swift files from the pinned upstream commit and the patched checkout. It needs Git and the Swift Command Line Tools.
