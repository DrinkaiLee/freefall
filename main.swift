import Foundation

typealias Point = (Int, Int)
let cases: [(Int, Int, [Point])] = [
    (100, 128, [(1, 0)]),
    (320, 180, [(3, 5)]),
    (1, 1, [(0, 0)]),
    (320, 180, [(319, 179)]),
    (100, 128, [(1, 0), (98, 126)]),
]

for (w, h, points) in cases {
    let stride = w * 4 + 16
    func grid(_ pixels: [Point]) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: h * stride)
        for (x, y) in pixels { data[y * stride + x * 4 + 1] = 255 }
        return data.withUnsafeBytes {
            FrameGate.grid(bytes: $0.baseAddress!, width: w, height: h, bytesPerRow: stride)
        }
    }
    func contains(_ r: [Int], _ p: Point) -> Bool {
        r.count == 4 && r[0] >= 0 && r[1] >= 0
            && r[0] <= p.0 && p.0 < r[0] + r[2] && r[0] + r[2] <= w
            && r[1] <= p.1 && p.1 < r[1] + r[3] && r[1] + r[3] <= h
    }
    var gate = FrameGate()
    _ = gate.feed(grid([]), width: w, height: h)
    let changed = grid(points)
    let box = gate.feed(changed, width: w, height: h) ?? []
    let runs = gate.changedRects ?? []
    let ok = points.allSatisfy { p in contains(box, p) && runs.contains { contains($0, p) } }
        && runs.count == points.count && gate.feed(changed, width: w, height: h) == nil
        && gate.changedRects == []
    print("\(ok ? "PASS" : "FAIL")  \(w)x\(h)  \(points)  box \(box)  runs \(runs)")
}
