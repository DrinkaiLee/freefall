# Encoding a typed Mac event

Results for [Freefall #2086](https://github.com/walidboulanouar/freefall/pull/2086) on Apple M5, arm64, macOS 27.3 with Apple Swift 6.4.4 and Python 3.12.13.

[Terminal recording](demo.mp4) · [Transcript](terminal.txt) · [Replay script](replay.sh)

## Reproduce from a full Freefall clone

Run these commands from the repository root. The script reads the Git objects, merges the pinned commits in a disposable clone and checks the resulting tree before running a test. The fetched code and the scripts are separate. Inspect the scripts before running them.

```bash
kit=$(mktemp -d)
git clone -q --depth 1 --single-branch --branch evidence/pr-2086-9c899c04 https://github.com/DrinkaiLee/freefall.git "$kit"
git fetch --no-tags https://github.com/walidboulanouar/freefall.git main refs/pull/2086/head
bash "$kit/replay.sh" "$PWD" bench
bash "$kit/replay.sh" "$PWD" check
bash "$kit/replay.sh" "$PWD" test
bash "$kit/replay.sh" "$PWD" suite
```

| Revision | Git object |
| --- | --- |
| Upstream main | `9c899c04a16f013cac4e5ec325580dcf4c4253e4` |
| PR head | `9115768204ccc16a4756536372543f2c972abdf7` |
| Verified merge tree | `49b9e51401f0caf479e91d5bb6d29ed3c9948e26` |

The PR commit has `13a28e30` as its parent. All comparisons use the main revision above and the result of merging the PR into it. The merge tree matched GitHub’s test merge. Use `verify` to check just the tree.

## Encoding and correctness

The same [DirectPayloadTests](after.txt) test on [main](before.txt) observed a root encoding path `[[]]`. The PR produced `[["data"]]` and tapped exactly one event without connecting a socket. The [wire-format test](wire.txt) also passed.

[bench.sh](bench.sh) compiles the two encoders with `swiftc -swift-version 5 -O -whole-module-optimization -j 2`. All 151 sizes from 0 to 150 rows matched byte for byte. A separate [check](check.txt) covers `app`, `covered` and two `drive.reply` payloads. The timed section runs from a typed payload to envelope text. It excludes ID creation, AX reads and networking.

| AX rows | Main p50 / p95 (µs per event) | PR p50 / p95 |
| ---: | ---: | ---: |
| 30 | 523.255 / 625.510 | 70.924 / 87.542 |
| 150 | 2437.312 / 3073.422 | 320.755 / 396.568 |

The [focused run](focused.txt) used the following command in the merged checkout.

```bash
app/scripts/test.sh -j 3 --filter 'DirectPayloadTests|ProtocolTests|ProtocolSpecTests|BrainProofTests|ElementTableTests|SecureFieldMaskTests|PlanningTakeoverTests|CompanionClientTests|NoVoiceOutputTests|OnDeviceSpeechTests'
```

## Full Swift run

[Swift summary and skips](swift-suite.txt) records 1,141 passes and six skips across the three products. The run used an isolated home, a dedicated test Keychain service and disabled live AX, Keychain and input tests. The `suite` mode installs the Python dev environment, runs the Swift lint check and builds and runs the tests. The recorded suite used `--skip-build` after the test targets were built.

## Timing method and scope

[Raw measurements](bench.txt) include 40 paired rounds in alternating AB and BA order. The p50 and p95 are nearest ranks 20 and 38 across the 40 batch means for each side. Compare relative changes on the same machine. My proposed tolerance is ±10 percentage points on the median reduction for the large input. I chose this as a replication target. It has no statistical confidence interpretation. No minimum gain is claimed on the simulator.

[Second run](repeat.txt) used the same `bench` command on a fresh merge. Host load varied during testing. Headers show the local checkout HEAD at run time. The first used a local integration commit, the replay used main plus the merge in the working tree. The source hashes for the timed files match across runs.

## Repository benchmarks

The simulator uses Python and a stub model. It does not call the native code changed here. I shared one measurement of main across comparisons. All latency runs completed 60/60 tasks. Step p50 / p95 were 866.8 / 1065.1 ms on main and 858.4 / 1040.2 ms on the PR. The comparison reported PASS. The 100-case stub suite scored 4/100 on both sides and returned 1 on each. These results establish no end-to-end speed or accuracy improvement.

[Main latency](latency-main.txt) · [PR latency](latency-pr.txt) · [Main step summary](step-main.json) · [PR step summary](step-pr.json) · [Main cases](e2e-main.txt) · [PR cases](e2e-pr.txt)

```bash
bash "$kit/replay.sh" "$PWD" simulator
```

This mode calls `make venv`, `.venv/bin/python scripts/latency_bench.py --baseline main` and `.venv/bin/python scripts/latency_bench.py --compare main` with local main pinned to `9c899c04`. It runs `.venv/bin/python scripts/e2e_suite.py --backend sim --agent stub --cases 100 --check` on both trees and returns a nonzero status if either suite fails. Local paths in output are redacted.
