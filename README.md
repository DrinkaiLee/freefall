# Keeping existing memory files intact

Results for [Freefall #2087](https://github.com/walidboulanouar/freefall/pull/2087) on Apple M5, arm64, macOS 27.3 with Apple Swift 6.4.4 and Python 3.12.13.

[Terminal recording](demo.mp4) · [Transcript](terminal.txt) · [Replay script](replay.sh)

## Reproduce from a full Freefall clone

Run these commands from the repository root. The script reads the Git objects, merges the pinned commits in a disposable clone and checks the resulting tree before running a test. The fetched code and the scripts are separate. Inspect the scripts before running them.

```bash
kit=$(mktemp -d)
git clone -q --depth 1 --single-branch --branch evidence/pr-2087-9c899c04 https://github.com/DrinkaiLee/freefall.git "$kit"
git fetch --no-tags https://github.com/walidboulanouar/freefall.git main refs/pull/2087/head
bash "$kit/replay.sh" "$PWD" check
bash "$kit/replay.sh" "$PWD" test
bash "$kit/replay.sh" "$PWD" suite
```

| Revision | Git object |
| --- | --- |
| Upstream main | `9c899c04a16f013cac4e5ec325580dcf4c4253e4` |
| PR head | `63c9f6bb5b31e8ad8758b845a33559dced35528d` |
| Verified merge tree | `dd7016b0c37de377bea491010283caa89595a784` |

The PR commit has `13a28e30` as its parent. All comparisons use the main revision above and the result of merging the PR into it. The merge tree matched GitHub’s test merge. Use `verify` to check just the tree.

## Storage behavior

The same Swift probe ran against Freefall main at `9c899c04a16f013cac4e5ec325580dcf4c4253e4` and a copy with only the proposed `Memory.swift` substituted. Each operation used a new temporary directory with synthetic data and an explicit `MemoryStore(directory:)`. No personal memory file was involved.

| Startup file | Main | Proposed change |
| --- | --- | --- |
| Truncated JSON | Recording a task rewrote the file. Direct save also rewrote a fresh copy. | Recording left the bytes intact. Direct save threw and kept the original bytes. |
| Version 2 with a valid task and an extra field | Both writes changed the bytes. Recording dropped `newField`. | Both copies remained byte-for-byte intact, including `newField`. |
| Valid version 1 | Both the existing and new tasks survived a reload. | Same result. |

When startup loading fails, the proposed store keeps the planner context empty. The Settings warning directs the user to back up the file, repair it or move it aside, then reopen the app. The Clear button is disabled while paused. The separate API test confirms that an explicit `clear()` removes the fixture and permits a fresh version 1 write. These checks concern startup loading and local persistence. They do not test external edits after launch or exercise the Settings UI.

[compare.sh](compare.sh) builds the same standalone Swift probe against each version using temporary files. Its [output](compare.txt) covers both bad files, direct save, explicit clear and the valid control.

The `test` command extracts the PR’s parameterized test and runs it against main, omitting only the assertions referring to `loadFailed` and `MemoryError.unreadable`, which main lacks. The byte comparison failed on both inputs. The full test passed on the patch. See [before](before.txt), [after](after.txt) and [17 Companion tests](swift-tests.txt).

## Full Swift run

[Swift summary and skips](swift-suite.txt) records 1,141 passes and six skips across the three products. The run used an isolated home, a dedicated test Keychain service and disabled live AX, Keychain and input tests. The `suite` mode installs the Python dev environment, runs the Swift lint check and builds and runs the tests. The recorded suite used `--skip-build` after the test targets were built.
