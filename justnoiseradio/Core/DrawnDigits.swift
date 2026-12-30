import CoreGraphics
import Foundation

/// On-device neural recognition with a shape fallback for one or two digits. Never uses the expected answer.
enum DrawnDigits {
    typealias Stroke = [CGPoint]

    static func read(_ strokes: [Stroke]) -> String? {
        guard strokes.count <= 8 else { return nil }
        let strokes = strokes.filter { stroke in
            let box = bounds(stroke)
            return max(box.width, box.height) > 3
        }
        guard !strokes.isEmpty else { return nil }
        var groups: [[Stroke]] = []
        var right = -CGFloat.infinity
        for stroke in strokes.sorted(by: { bounds($0).minX < bounds($1).minX }) {
            let box = bounds(stroke)
            if box.minX > right {
                groups.append([])
            }
            groups[groups.count - 1].append(stroke)
            right = max(right, box.maxX)
        }
        guard groups.count <= 2 else { return nil }
        // A slanted 1 and the foot of a 2 can overlap horizontally even with a pen lift.
        if groups.count == 1, strokes.count > 1 {
            let ordered = strokes.sorted { bounds($0).midX < bounds($1).midX }
            let height = bounds(strokes.flatMap { $0 }).height
            for split in 1..<ordered.count {
                let left = Array(ordered.prefix(split))
                let right = Array(ordered.dropFirst(split))
                let a = bounds(left.flatMap { $0 })
                let b = bounds(right.flatMap { $0 })
                guard min(a.height, b.height) >= 0.72 * height,
                      a.maxX - b.minX <= 0.18 * height,
                      b.midX - a.midX >= 0.26 * height else { continue }
                if let pair = recognize([left, right]) { return pair }
            }
        }
        return recognize(groups)
    }

    private static func recognize(_ groups: [[Stroke]]) -> String? {
        var result = ""
        for group in groups {
            let box = bounds(group.flatMap { $0 })
            guard box.height >= 20, box.width < 1.4 * box.height else { return nil }
            if group.count == 1, isAngledOne(group[0], in: box) {
                result += "1"
                continue
            }
            if let digit = classify(group) {
                result += digit
                continue
            }
            let ink = samples(group)
            let scores = templates.map { (digit, shape) in
                (digit, distance(ink, shape) + distance(shape, ink))
            }.sorted { $0.1 < $1.1 }
            guard let best = scores.first, best.1 < 0.19,
                  !scores.contains(where: { $0.0 != best.0 && $0.1 < best.1 + 0.009 }) else { return nil }
            result += best.0
        }
        return result
    }

    // A long diagonal lead-in can look like a 4 once rasterized. Check the
    // pen path for a direct climb and a nearly vertical stem without a crossbar.
    private static func isAngledOne(_ stroke: Stroke, in box: CGRect) -> Bool {
        guard box.width <= 0.8 * box.height,
              let peak = stroke.indices.min(by: { stroke[$0].y < stroke[$1].y }),
              peak > 0, peak < stroke.count - 1 else { return false }
        let tip = stroke[peak]
        let h = box.height
        func matches(_ lead: ArraySlice<CGPoint>, _ stem: ArraySlice<CGPoint>) -> Bool {
            let start = lead.first!, end = stem.last!
            guard tip.x - start.x >= 0.2 * h, start.y - tip.y >= 0.35 * h,
                  end.y - tip.y >= 0.88 * h,
                  stem.allSatisfy({ abs($0.x - tip.x) <= 0.17 * h }) else { return false }
            func length(_ points: ArraySlice<CGPoint>) -> CGFloat {
                zip(points, points.dropFirst()).reduce(0) { sum, pair in
                    sum + hypot(pair.0.x - pair.1.x, pair.0.y - pair.1.y)
                }
            }
            return length(lead) <= 1.12 * hypot(tip.x - start.x, tip.y - start.y)
                && length(stem) <= 1.16 * h
        }
        return matches(stroke[...peak], stroke[peak...])
            || matches(ArraySlice(stroke[peak...].reversed()), ArraySlice(stroke[...peak].reversed()))
    }

    private static func bounds(_ points: Stroke) -> CGRect {
        points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    // Sample by path length so writing speed and direction don't affect the score.
    private static func samples(_ strokes: [Stroke]) -> Stroke {
        let box = bounds(strokes.flatMap { $0 })
        let width = max(box.width, box.height * 0.32)
        var points: Stroke = []
        for stroke in strokes {
            let normalized = stroke.map {
                CGPoint(x: ($0.x - box.midX) / width * 0.6, y: ($0.y - box.minY) / box.height)
            }
            for (p, q) in zip(normalized, normalized.dropFirst()) {
                let dx = q.x - p.x, dy = q.y - p.y
                let steps = max(1, Int(hypot(dx, dy) * 40))
                for i in 0...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let point = CGPoint(x: p.x + t * dx, y: p.y + t * dy)
                    if let last = points.last, hypot(last.x - point.x, last.y - point.y) < 0.022 { continue }
                    points.append(point)
                }
            }
        }
        return points
    }

    private static func distance(_ a: Stroke, _ b: Stroke) -> CGFloat {
        var total: CGFloat = 0
        for p in a {
            var nearest = CGFloat.infinity
            for q in b {
                let dx = p.x - q.x, dy = p.y - q.y
                nearest = min(nearest, dx * dx + dy * dy)
            }
            total += sqrt(nearest)
        }
        return total / CGFloat(a.count)
    }

    // Each pair is an x/y coordinate on a 0...9 grid. Spaces separate pen lifts.
    private static let patterns: [String: [String]] = [
        "0": ["4012030718497886827040"],
        "1": ["4049", "035059", "037029", "034049 0989", "5019"],
        "2": ["0212407082840979", "022060828438095979", "0220507274380917387988"],
        "3": ["002060838445748778491908", "00803464868859491908"],
        "4": ["500686 6269", "000585 6069", "600686 7069"],
        "5": ["800004447486784909", "80000434738587491908"],
        "6": ["6013030718497886542406", "7021030718497886642406"],
        "7": ["008029", "008029 1464", "018049"],
        "8": ["4413022040708374441607184978877644", "44340310407083744416073968877444"],
        "9": ["8470401002042545848229", "8280703001031545748289", "70200103245473818039", "804010032554848229"]
    ]

    private static let templates: [(String, Stroke)] = {
        var result: [(String, Stroke)] = []
        for (digit, variants) in patterns {
            for variant in variants {
                var strokes: [Stroke] = []
                for part in variant.split(separator: " ") {
                    let values = part.compactMap { $0.wholeNumberValue }
                    var points: Stroke = []
                    for i in stride(from: 0, to: values.count, by: 2) {
                        points.append(CGPoint(x: values[i], y: values[i + 1]))
                    }
                    strokes.append(points)
                }
                result.append((digit, samples(strokes)))
            }
        }
        return result
    }()
}

extension DrawnDigits {
    // scripts/train-emergency-digits.py exports two dense layers, output-major.
    private static let weights: [Float] = {
        guard let url = Bundle.main.url(forResource: "EmergencyDigits", withExtension: "bin"),
              let data = try? Data(contentsOf: url), data.count == 19882 * 4 else { return [] }
        return data.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: 4).map {
                bytes.loadUnaligned(fromByteOffset: $0, as: Float.self)
            }
        }
    }()

    static func classify(_ strokes: [Stroke]) -> String? {
        let box = bounds(strokes.flatMap { $0 })
        guard !weights.isEmpty, box.height >= 20, box.width < 1.4 * box.height else { return nil }
        // Match MNIST's centered ink and approximately 20-pixel glyph in a 28px square.
        let scale = 17 / max(box.width, box.height)
        var center = CGPoint.zero
        var length: CGFloat = 0
        for line in strokes {
            for (p, q) in zip(line, line.dropFirst()) {
                let d = hypot(p.x - q.x, p.y - q.y)
                center.x += d * (p.x + q.x) / 2
                center.y += d * (p.y + q.y) / 2
                length += d
            }
        }
        guard length > 0, length * scale < 110,
              let ctx = CGContext(data: nil, width: 28, height: 28, bitsPerComponent: 8,
                                  bytesPerRow: 28, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 28, height: 28))
        ctx.setStrokeColor(gray: 1, alpha: 1)
        ctx.setLineWidth(2.8)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for line in strokes {
            ctx.addLines(between: line.map {
                CGPoint(x: 14 + ($0.x - center.x / length) * scale,
                        y: 14 - ($0.y - center.y / length) * scale)
            })
            ctx.strokePath()
        }
        guard let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var input = [Float](repeating: 0, count: 196)
        for i in 0..<784 {
            input[i / 56 * 14 + i % 28 / 2] += Float(pixels[i]) / 1020
        }
        func dense(_ x: [Float], offset: Int, count: Int) -> [Float] {
            (0..<count).map { row in
                var sum = weights[offset + count * x.count + row]
                for i in x.indices { sum += x[i] * weights[offset + row * x.count + i] }
                return sum
            }
        }
        let hidden = dense(input, offset: 0, count: 96).map { max(0, $0) }
        let logits = dense(hidden, offset: 197 * 96, count: 10)
        guard let best = logits.max(), let digit = logits.firstIndex(of: best) else { return nil }
        let confidence = 1 / logits.reduce(Float.zero) { $0 + exp($1 - best) }
        return confidence >= 0.85 ? String(digit) : nil
    }
}
