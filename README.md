# Checking the installer against a local mirror

Results for [Freefall #1888](https://github.com/walidboulanouar/freefall/pull/1888) on Apple M5, arm64, macOS 27.3 with Python 3.12.13, curl 8.14.1 and ShellCheck 0.12.0.

[Terminal recording](demo.mp4) · [Transcript](terminal.txt) · [Replay script](replay.sh)

## Reproduce from a full Freefall clone

Run these commands from the repository root. The script reads the Git objects, merges the pinned commits in a disposable clone and checks the resulting tree before running a test. The fetched code and the scripts are separate. Inspect the scripts before running them.

Use Python 3.12 and put ShellCheck on PATH for the full suite. The mirror and proposed destination are both temporary. No release file is fetched from the network or launched.

```bash
kit=$(mktemp -d)
git clone -q --depth 1 --single-branch --branch evidence/pr-1888-9c899c04 https://github.com/DrinkaiLee/freefall.git "$kit"
git fetch --no-tags https://github.com/walidboulanouar/freefall.git main refs/pull/1888/head
make venv
export PATH="$PWD/.venv/bin:$PATH"
bash "$kit/replay.sh" "$PWD" test
bash "$kit/replay.sh" "$PWD" suite
```

| Revision | Git object |
| --- | --- |
| Upstream main | `9c899c04a16f013cac4e5ec325580dcf4c4253e4` |
| PR head | `1f267d677187948214fcf1b85d13e9673fa86391` |
| Verified merge tree | `d6cd0e7d8682fd06b30369eff36c0436430b1acc` |

The PR commit has `13a28e30` as its parent. All comparisons use the main revision above and the result of merging the PR into it. The merge tree matched GitHub’s test merge. Use `verify` to check just the tree.

## Observations

[Five regression cases](demo.txt) failed on main and passed with the patch. [repro.sh](repro.sh) uses the same PR tests on both sides, changing only `docs/install.sh`. The mirror supplies an empty AppImage with a correct checksum for zero bytes. Main returned 0 and replaced the previous installation. The patch returned 1 and kept it intact. The test selects Linux x86_64 in the installer on a Mac.

A missing local file produced error 37 and no output file with either curl command. With `--retry 2` curl returned 0 here. Without retries it returned 37. This result depends on curl and the transfer type. A different version can already pass the missing-release case.

The manifest tests cover an entry for another filename, a short digest and a non-hex character. Only the manifest was requested after the fix. The correct uppercase digest with a binary marker is still accepted and the downloaded bytes are still checked.

[Installer suite and static checks](checks.txt) show 23 passing tests and one skip for the rendered copy. See `suite` in the replay script for the exact syntax, ShellCheck, Ruff and pytest commands.
