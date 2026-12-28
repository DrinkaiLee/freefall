#!/usr/bin/env bash
# Run from a Freefall checkout containing the proposed Memory.swift.
set -euo pipefail
umask 077
repo=$(cd "${1:-.}" && pwd -P)
base=9c899c04a16f013cac4e5ec325580dcf4c4253e4
src=app/Sources/FreefallCore
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0
git -C "$repo" archive "$base" "$src" | tar -xf - -C "$tmp"
cd "$tmp"
mkdir home
export HOME="$PWD/home" CFFIXED_USER_HOME="$PWD/home"
cat >main.swift <<'SWIFT'
import Foundation

let fm = FileManager.default
let now = Date(timeIntervalSince1970: 1_800_000_000)
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
func fixture(_ bytes: Data) throws -> MemoryStore {
    let dir = root.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false,
                           attributes: [.posixPermissions: 0o700])
    try bytes.write(to: dir.appendingPathComponent("memory.json"))
    return MemoryStore(directory: dir)
}

func check(_ name: String, _ json: String) throws -> Bool {
    let original = Data(json.utf8)
    let a = try fixture(original)
    a.record(task: "Open Calendar", at: now)
    let recorded = try Data(contentsOf: a.url)
    let recordOK = recorded == original
    let empty = a.context().isEmpty
    let b = try fixture(original)  // Test direct save on a fresh copy.
    var refused = false
    do { try b.save() } catch { refused = true }
    let saveOK = try Data(contentsOf: b.url) == original
    let pass = recordOK && empty && refused && saveOK
    print("\(pass ? "PASS" : "FAIL")  \(name)")
    print("  record preserved bytes = \(recordOK), context empty = \(empty)")
    print("  save refused = \(refused), save preserved bytes = \(saveOK)")
    if json.contains("newField") {
        let file = try JSONSerialization.jsonObject(with: recorded) as? [String: Any]
        print("  newField retained = \(file?["newField"] as? Bool == true)")
    }
    try b.clear()
    let removed = !fm.fileExists(atPath: b.url.path)
    b.record(task: "Fresh start", at: now)
    let fresh = MemoryStore(directory: b.directory).contents
    let resetOK = removed && fresh.version == 1 && fresh.tasks.map(\.text) == ["Fresh start"]
    print("  explicit clear and fresh write = \(resetOK)")
    if !resetOK { exit(2) }
    return pass
}

let old = #"{"text":"old task","at":"2026-01-01T00:00:00Z"}"#
let truncated = try check("Truncated JSON", #"{"version":1,"tasks":["#)
let future = try check("Version 2 with an unknown field",
                       #"{"version":2,"tasks":[\#(old)],"preferences":[],"newField":true}"#)
let v1 = try fixture(Data(#"{"version":1,"tasks":[\#(old)],"preferences":[]}"#.utf8))
v1.record(task: "Open Calendar", at: now)
let saved = MemoryStore(directory: v1.directory).contents
guard saved.version == 1, saved.tasks.map(\.text) == ["Open Calendar", "old task"] else { exit(2) }
print("PASS  Version 1 saved the new task and retained the previous task")
if truncated != future { exit(2) }
exit(truncated ? 0 : 1)
SWIFT

build() {
    swiftc -j 2 -suppress-warnings -whole-module-optimization -module-name FreefallCore \
        "$src"/*.swift main.swift -o probe
}
echo "Temporary, synthetic files only. No default memory store."
echo "Main $base"
build
rc=0
./probe || rc=$?
test "$rc" -eq 1
echo
echo "Same sources and probe with the proposed Memory.swift"
cp "$repo/$src/Memory.swift" "$src/Memory.swift"
build
./probe
