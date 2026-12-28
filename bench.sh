#!/bin/bash
# Usage: bash bench.sh /path/to/Freefall
# Offline. Requires git, Python 3.9+ and Rust with cached Cargo dependencies (1.98.1 recommended).
# Reads the pinned commit and the actual working files, including uncommitted edits.
set -euo pipefail
if [[ $# -ne 1 ]]; then echo "Expected one argument: Freefall worktree root" >&2; exit 2; fi
export GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1
export CARGO_NET_OFFLINE=true RUSTUP_AUTO_INSTALL=0
exec python3 -I -B -u - "$1" <<'PY'
import hashlib
import os
from pathlib import Path
import platform
import re
import signal
import subprocess
import sys
import tempfile

BASE = '9c899c04a16f013cac4e5ec325580dcf4c4253e4'
ROUNDS = 40
root = Path(sys.argv[1]).resolve()

def fail(msg):
    raise SystemExit(msg)

def run(*cmd, cwd=None, data=None, env=None):
    result = subprocess.run(cmd, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            cwd=cwd, env=env)
    if result.returncode:
        err = result.stderr.decode('utf-8', 'replace')
        # Print a short diagnostic without compiler paths, home directories or backtraces.
        lines = [s for s in err.splitlines() if 'error:' in s or 'error[' in s or 'panicked' in s]
        if lines:
            msg = re.sub(r'(?:/|[A-Za-z]:\\)\S+', '<path>', lines[0])
            print(msg[:260], file=sys.stderr)
        fail(f'{Path(cmd[0]).name} exited {result.returncode}. Check the sources and local toolchain.')
    return result.stdout

def git(*args):
    return run('git', '-C', str(root), *args)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def validate_repo():
    if not (root / '.git').exists():
        fail('Pass the root of a Freefall worktree.')
    if git('rev-parse', '--verify', BASE + '^{commit}').decode().strip() != BASE:
        fail('The pinned upstream snapshot must be available locally.')
    print('Freefall PR #2095 | client microbenchmark | local worktree comparison')
    print('A  upstream main snapshot', BASE)
    print('B  files on disk, including uncommitted edits | checkout HEAD', git('rev-parse', 'HEAD').decode().strip())
    if platform.system() == 'Darwin':
        chip = run('sysctl', '-n', 'machdep.cpu.brand_string').decode().strip()
        print('macOS', platform.mac_ver()[0], '|', platform.machine(), '|', chip)
    else:
        print(platform.system(), platform.release(), '|', platform.machine())


CASES = ('shuffled_150', 'shuffled_2999', 'ordered_2999')
UNIT = 'table'
METHOD = 'Each process warms up with 10 tables per workload, then times 100 tables each.'
CHECK = 'Serialized rows and truncation flag match for all three fixtures. Numbering, coordinates and dialog checked.'
DRIVER = r'''use freefall_client_core::privacy::{element_table, AxNode, TargetBinding};
use std::{hint::black_box, time::Instant};

fn main() {
    let verify = std::env::args().nth(1).unwrap() == "verify";
    let app = TargetBinding { pid: 42, start_time: 1 };
    for (name, size, ordered) in [
        ("shuffled_150", 150_i64, false),
        ("shuffled_2999", 2999_i64, false),
        ("ordered_2999", 2999_i64, true),
    ] {
        let title = "A".repeat(132);
        let mut root = AxNode {
            role: "group".into(), dialog: true, title: Some(title.clone()),
            owner: Some(app), rect: [0, 0, 800, 600], ..Default::default()
        };
        for i in 0..size {
            let slot = if ordered { i } else { (i * 1723) % size };
            root.children.push(AxNode {
                role: "button".into(), title: Some(i.to_string()),
                enabled: true, owner: Some(app), rect: [slot % 100 * 6, slot / 100 * 12, 4, 8],
                ..Default::default()
            });
        }
        let roots = [root];
        let run = || element_table(black_box(&roots), app, [800, 600]);
        if verify {
            let (table, cut) = run();
            assert_eq!((table.len(), cut), (150, size > 150));
            for (i, row) in table.iter().enumerate() {
                assert_eq!(row.n, Some(i as u32 + 1));
                assert_eq!(row.dialog.as_deref(), Some(title.as_str()));
                assert_eq!((row.x, row.y), (i as i64 % 100 * 6, i as i64 / 100 * 12));
            }
            println!("{}", serde_json::to_string(&(name, table, cut)).unwrap());
        } else {
            for _ in 0..10 { black_box(run()); }
            let start = Instant::now();
            for _ in 0..100 { black_box(run()); }
            let us = start.elapsed().as_secs_f64() * 1e6 / 100.0;
            println!("{name} {us:.9}");
        }
    }
}
'''

def build(side, d):
    if side == 'A':
        print(run('rustc', '--version', cwd=d).decode().strip())
        print(run('cargo', '--version', cwd=d).decode().strip())
        print('cargo build --locked --offline --release -j 2, separate targets per side')
        print('Timed scope: element_table on prebuilt trees with a 132-byte dialog title.')
        print('No OS accessibility reads, serialization or transport in the timed section.')
    # Only copy tracked source inputs. Keep build outputs and local settings out of the snapshot.
    snapshot = git('archive', '--format=tar', BASE, 'clients')
    run('tar', '-xf', '-', cwd=d, data=snapshot)
    if side == 'B':
        for target in (d / 'clients').rglob('*'):
            if target.is_symlink():
                fail('Unexpected symlink in clients.')
            if target.is_file():
                source = root / target.relative_to(d)
                if not source.is_file() or source.is_symlink():
                    fail('Expected tracked client sources to exist as regular files.')
                target.write_bytes(source.read_bytes())
    code = (d / 'clients/core/src/privacy.rs').read_bytes()
    print(side, 'privacy.rs SHA-256', digest(code))
    if side == 'B' and code == (d.parent / 'A/clients/core/src/privacy.rs').read_bytes():
        fail('The worktree privacy.rs matches the pinned snapshot. Apply the local change first.')
    examples = d / 'clients/core/examples'
    examples.mkdir(exist_ok=True)
    (examples / 'ff_table_measure.rs').write_bytes(DRIVER.encode())
    env = dict(os.environ, CARGO_TARGET_DIR=str(d / 'target'), CARGO_PROFILE_RELEASE_STRIP='none')
    run('cargo', 'build', '--offline', '--locked', '--release', '-j', '2', '--quiet',
        '--manifest-path', 'clients/Cargo.toml', '-p', 'freefall-client-core',
        '--example', 'ff_table_measure', env=env, cwd=d)
    return d / 'target/release/examples/ff_table_measure'


def bench(tmp):
    os.environ['TMPDIR'] = str(tmp)
    validate_repo()
    bins = {}
    for side in 'AB':
        d = tmp / side
        d.mkdir()
        bins[side] = build(side, d)
    proof = [run(str(bins[s]), 'verify', cwd=tmp) for s in 'AB']
    if not proof[0] or proof[0] != proof[1]:
        fail('Output mismatch. Timing skipped.')
    print('PASS', CHECK)
    print('Identical fixture output, SHA-256', digest(proof[0]))
    print(f'{ROUNDS} paired rounds, alternating AB and BA. {METHOD}')
    print('Each value is a batch mean in microseconds per ' + UNIT + '.')
    print('Nearest-rank p50/p95 across batch means, ranks 20 and 38 of 40.')
    print('Process startup, fixture construction and validation are outside the timer.')
    print('These timings exclude end-to-end step latency.')
    values = {s: {k: [] for k in CASES} for s in 'AB'}
    for i in range(ROUNDS):
        for side in ('AB' if i % 2 == 0 else 'BA'):
            raw = run(str(bins[side]), 'measure', cwd=tmp).decode().splitlines()
            batch = dict(line.split() for line in raw)
            if set(batch) != set(CASES) or len(raw) != len(CASES):
                fail('Unexpected workload names or count.')
            for key in CASES:
                value = float(batch[key])
                if not 0 < value < float('inf'):
                    fail('Invalid time sample.')
                values[side][key].append(value)
    print('\nRaw batch means (us/' + UNIT + ')')
    for key in CASES:
        for side in 'AB':
            print(key, side, ' '.join(f'{t:.3f}' for t in values[side][key]))
    print('\nSummary (us/' + UNIT + ')')
    print('workload                   A_p50     A_p95     B_p50     B_p95')
    for key in CASES:
        a, b = (sorted(values[s][key]) for s in 'AB')
        print(f'{key:<22} {a[19]:9.3f} {a[37]:9.3f} {b[19]:9.3f} {b[37]:9.3f}')

def stop(signum, frame):
    raise SystemExit(128 + signum)

for sig in (signal.SIGTERM, signal.SIGHUP):
    signal.signal(sig, stop)
try:
    with tempfile.TemporaryDirectory(prefix='ff-2095-') as name:
        bench(Path(name).resolve())
except KeyboardInterrupt:
    fail('Interrupted.')
except OSError as e:
    fail('Local input or tool unavailable: ' + str(e.strerror))
PY

