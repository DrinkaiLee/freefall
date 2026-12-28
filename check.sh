#!/bin/bash
# Usage: bash check.sh /path/to/Freefall
# Offline. Requires git, Python 3.9+ and Swift (Apple Swift 6.4.4 recommended).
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
    print('Freefall PR #2086 | protocol equivalence | local worktree comparison')
    print('A  upstream main snapshot', BASE)
    print('B  files on disk, including uncommitted edits | checkout HEAD', git('rev-parse', 'HEAD').decode().strip())
    if platform.system() == 'Darwin':
        chip = run('sysctl', '-n', 'machdep.cpu.brand_string').decode().strip()
        print('macOS', platform.mac_ver()[0], '|', platform.machine(), '|', chip)
    else:
        print(platform.system(), platform.release(), '|', platform.machine())


CASES = ('ax_30', 'ax_150')
UNIT = 'event'
METHOD = 'Each process warms up with 5 encodes per size, then times 24 encodes at 30 rows and 8 at 150.'
CHECK = 'Identical UTF-8 for all 151 sizes, 0 to 150 rows. Fixed evt_1, session s and timestamp 1.25.'
DRIVER = r'''import Foundation

func payload(_ count: Int) -> AXElements {
    let rows = (0..<count).map { i in
        AXElementInfo(role: "AXButton", title: "打开 / Open \(i)",
                      x: i * 4, y: 8, w: 4, h: 12, n: i + 1)
    }
    return AXElements(table: "e1", frameSeq: 42, frame: [800, 600], elements: rows, truncated: true)
}

@inline(never) func encode(_ value: AXElements) throws -> String {
#if TYPED
    return try EventEnvelope(type: EventType.axElements, id: "evt_1", session: "s", ts: 1.25,
                             data: value).encoded()
#else
    return try Envelope(type: EventType.axElements, id: "evt_1", session: "s", ts: 1.25,
                        data: JSONValue.from(value)).encoded()
#endif
}

func check<T: Codable & Equatable>(_ type: String,_ value:T) throws {
#if TYPED
    let text = try EventEnvelope(type: type, id: "evt_1", session: "s", ts: 1.25, data: value).encoded()
#else
    let text = try Envelope(type: type, id: "evt_1", session: "s", ts: 1.25, data: JSONValue.from(value)).encoded()
#endif
    let decoded = try Envelope.decode(text)
    let restored = try decoded.payload(T.self)
    precondition(value == restored)
    print(text)
}
for size in 0...150 {
    var p = payload(size)
    p.app = "Example 中 / demo"
    p.covered = size == 0 ? [] : [size]
    try check(EventType.axElements, p)
}
for answer in [true,false] {
    try check(EventType.driveReply, DriveReply(requestID:"req_1",approved:answer))
}
'''

def build(side, d):
    os.environ['CLANG_MODULE_CACHE_PATH'] = str(d.parent / 'module-cache')
    if side == 'A':
        print(run('swiftc', '--version', cwd=d).decode().splitlines()[0])
        print('swiftc -swift-version 5 -O -whole-module-optimization -j 2')
        print('Untimed check of new protocol fields. No network, AX reads or ID creation.')
    def read(path):
        path = 'app/Sources/' + path
        return (git('show', BASE + ':' + path) if side == 'A' else (root / path).read_bytes())

    # Keep only the real envelope and AX wire declarations and their JSON implementation.
    wire = read('FreefallCore/Protocol.swift').decode()
    json_value = read('FreefallCore/JSONValue.swift')
    session = read('FreefallClient/ClientSession.swift').decode()
    sender = re.search(r'(?ms)^    func send<T: Encodable>\(.*?^    }', session)
    needle = 'JSONValue.from(payload)' if side == 'A' else 'connection.sendEvent(EventEnvelope('
    if not sender or needle not in sender.group():
        fail('The send path differs from the benchmark assumptions for ' + side)
    if '// MARK: - Typed payloads (client' not in wire:
        fail('Cannot find the envelope definitions.')
    source = wire.split('// MARK: - Typed payloads (client', 1)[0]
    for struct in ('AXElementInfo', 'AXElements', 'DriveReply'):
        match = re.search(r'(?ms)^public struct ' + struct + r':.*?^}', wire)
        if not match:
            fail('Missing declaration ' + struct)
        source += '\n' + match.group() + '\n'
    print(side, 'Protocol.swift SHA-256', digest(wire.encode()))
    print(side, 'JSONValue.swift SHA-256', digest(json_value))
    (d / 'Protocol.swift').write_bytes(source.encode())
    (d / 'JSONValue.swift').write_bytes(json_value)
    (d / 'main.swift').write_bytes(DRIVER.encode())
    flags = ['-D', 'TYPED'] if side == 'B' else []
    run('swiftc', '-swift-version', '5', '-O', '-whole-module-optimization', '-j', '2',
        *flags, 'Protocol.swift', 'JSONValue.swift', 'main.swift', '-o', 'measure', cwd=d)
    return d / 'measure'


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
    print("PASS: app + covered (151 AX tables, 0 to 150 rows) and two drive.reply cases matched across encoders and round-tripped.")
    print("Identical fixture output, SHA-256",digest(proof[0]))
def stop(signum, frame):
    raise SystemExit(128 + signum)

for sig in (signal.SIGTERM, signal.SIGHUP):
    signal.signal(sig, stop)
try:
    with tempfile.TemporaryDirectory(prefix='ff-2086-') as name:
        bench(Path(name).resolve())
except KeyboardInterrupt:
    fail('Interrupted.')
except OSError as e:
    fail('Local input or tool unavailable: ' + str(e.strerror))
PY

