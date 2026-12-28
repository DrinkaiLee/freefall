# Building a Rust accessibility table

Results for [Freefall #2095](https://github.com/walidboulanouar/freefall/pull/2095) on Apple M5, arm64, macOS 27.3 with Rust 1.98.1 and Python 3.12.13.

[Terminal recording](demo.mp4) · [Transcript](terminal.txt) · [Replay script](replay.sh)

## Reproduce from a full Freefall clone

Run these commands from the repository root. The script reads the Git objects, merges the pinned commits in a disposable clone and checks the resulting tree before running a test. The fetched code and the scripts are separate. Inspect the scripts before running them.

Use Rust 1.98.1 with the locked dependencies cached. If needed, run `cargo fetch --locked --manifest-path clients/Cargo.toml` from a checkout of the pinned main first. The test and benchmark builds use offline mode.

```bash
kit=$(mktemp -d)
git clone -q --depth 1 --single-branch --branch evidence/pr-2095-9c899c04 https://github.com/DrinkaiLee/freefall.git "$kit"
git fetch --no-tags https://github.com/walidboulanouar/freefall.git main refs/pull/2095/head
bash "$kit/replay.sh" "$PWD" bench
bash "$kit/replay.sh" "$PWD" check
bash "$kit/replay.sh" "$PWD" test
```

| Revision | Git object |
| --- | --- |
| Upstream main | `9c899c04a16f013cac4e5ec325580dcf4c4253e4` |
| PR head | `0b1524eac9a930f0f694409f19c494344afec21b` |
| Verified merge tree | `9ae8edd4551d968669e83d15ec369d86674bf811` |

The PR commit has `13a28e30` as its parent. All comparisons use the main revision above and the result of merging the PR into it. The merge tree matched GitHub’s test merge. Use `verify` to check just the tree.

## What the native benchmark measures

[bench.sh](bench.sh) times `element_table` on prebuilt button trees with a 132-byte dialog title, using a locked release build. It excludes OS accessibility reads, serialization and transport.

| Input | Main p50 / p95 (µs per table) | PR p50 / p95 |
| --- | ---: | ---: |
| 150 shuffled | 12.709 / 13.904 | 12.684 / 14.169 |
| 2,999 shuffled | 154.109 / 166.273 | 39.557 / 43.274 |
| 2,999 ordered | 75.945 / 83.033 | 31.364 / 33.950 |

There is no clear gain at 150. The p95 rose slightly there. [check.sh](check.sh) also compared the numbered rows, truncation flags and gate rows for 270 synthetic trees. [The outputs](check.txt) were identical. Requests for 132 bytes dropped from 3,002 to 153 at 2,999 candidates. The counter includes every allocation of that size, so this is a proxy for copies of the title.

## Storage and regression tests

The new unit test builds one dialog with 151 buttons. It checks the number of candidates before truncation, verifies that the first string is nonempty and checks that every candidate shares its storage. On upstream with just this test inserted, the pointer equality assertion failed and Cargo exited 101. On the patched source, the identical test passed and Cargo exited 0. This checks string sharing directly. The separate allocation and timing measurements quantify the effect.

From a checkout of the PR, run the following command with the script from this folder. Git must have the base commit and Cargo must have the locked dependencies cached. The script creates a temporary archive of upstream, adds the single test verbatim and then replaces only `privacy.rs` with the PR file. It checks the specific expected failure and the successful rerun, then removes the temporary checkout.

```bash
bash /path/to/reproduce-sharing.sh .
```

See [the captured output](11-sharing.txt) and [the script](reproduce-sharing.sh).

## Coverage

- **23 privacy tests passed** including all four tests added by this patch. They cover stable reading order at 149, 150, 151 and 600 controls, shared dialog storage, returning from a nested dialog at the cutoff, and applying the gate's own cap before removing visible matches.
- **161 core tests passed** with Python integrations enabled. This total includes the 23 privacy tests. The core tests used synthetic OS backends and a loopback brain.
- **523 workspace tests passed**, including those in core. The debug build ignored three gate timing tests that require release mode. A separate release run passed all four backtracking tests, including those three, using the PR workload.
- Formatting, native Clippy and Windows cross-target Clippy passed. The Linux client and core passed cross-target type checks including tests. The Windows and Linux checks did not run clients on those operating systems.

The original PR predated the current gate and password rules. The patch keeps upstream ownership and frame checks, strips password details, skips secure subtrees and filters visible and first-read rows independently. Both tables use the 150-row cutoff. Equal sort keys retain traversal order.

## Reproduce the checks

Use the repository's Python development environment with its declared dependencies and the pinned Rust toolchain, including Clippy, rustfmt, and the two cross targets below. Set `FREEFALL_PYTHON` to the absolute path of that environment's interpreter. The commands assume a populated Cargo cache.

```bash
export CARGO_BUILD_JOBS=2 RUST_TEST_THREADS=2 CARGO_NET_OFFLINE=true
export FREEFALL_PYTHON="$PWD/.venv/bin/python" PYTHONPATH="$PWD/src"
export FREEFALL_BACKTRACKING=pr PYTHONDONTWRITEBYTECODE=1
git diff --check 9c899c04a16f013cac4e5ec325580dcf4c4253e4 -- clients/core/src/privacy.rs
cargo fmt --manifest-path clients/Cargo.toml --all -- --check
cargo test --locked --offline -j 2 --manifest-path clients/Cargo.toml -p freefall-client-core --lib privacy::tests::
cargo test --locked --offline -j 2 --manifest-path clients/Cargo.toml -p freefall-client-core
cargo clippy --locked --offline -j 2 --manifest-path clients/Cargo.toml --workspace --all-targets -- -D warnings
cargo clippy --locked --offline -j 2 --manifest-path clients/Cargo.toml --workspace --all-targets --target x86_64-pc-windows-msvc -- -D warnings
cargo check --locked --offline -j 2 --manifest-path clients/Cargo.toml -p freefall-linux -p freefall-client-core --target x86_64-unknown-linux-gnu --tests
cargo test --locked --offline -j 2 --manifest-path clients/Cargo.toml --workspace
cargo test --locked --offline -j 2 --release --manifest-path clients/Cargo.toml -p freefall-gate --test backtracking
```

The recorded runs used a separate Cargo target directory. On macOS the toolchain's `lib` directory was added to `DYLD_LIBRARY_PATH` for release stripping. The numbered logs contain the exact commands and program output with local paths redacted.

## Timing method and scope

[Raw measurements](bench.txt) include 40 paired rounds in alternating AB and BA order. The p50 and p95 are nearest ranks 20 and 38 across the 40 batch means for each side. Compare relative changes on the same machine. My proposed tolerance is ±10 percentage points on the median reduction for the large input. I chose this as a replication target. It has no statistical confidence interpretation. No minimum gain is claimed on the simulator.

[Second run](repeat.txt) used the same `bench` command on a fresh merge. Host load varied during testing. Headers show the local checkout HEAD at run time. The first used a local integration commit, the replay used main plus the merge in the working tree. The source hashes for the timed files match across runs.

## Repository benchmarks

The simulator uses Python and a stub model. It does not call the native code changed here. I shared one measurement of main across comparisons. All latency runs completed 60/60 tasks. Step p50 / p95 were 866.8 / 1065.1 ms on main and 860.5 / 1039.4 ms on the PR. The comparison reported PASS. The 100-case stub suite scored 4/100 on both sides and returned 1 on each. These results establish no end-to-end speed or accuracy improvement.

[Main latency](latency-main.txt) · [PR latency](latency-pr.txt) · [Main step summary](step-main.json) · [PR step summary](step-pr.json) · [Main cases](e2e-main.txt) · [PR cases](e2e-pr.txt)

```bash
bash "$kit/replay.sh" "$PWD" simulator
```

This mode calls `make venv`, `.venv/bin/python scripts/latency_bench.py --baseline main` and `.venv/bin/python scripts/latency_bench.py --compare main` with local main pinned to `9c899c04`. It runs `.venv/bin/python scripts/e2e_suite.py --backend sim --agent stub --cases 100 --check` on both trees and returns a nonzero status if either suite fails. Local paths in output are redacted.
