import Foundation
import CoreGraphics

/// A shape you can draw with one finger in the middle of the trackpad.
enum ShapeKind: String, CaseIterable, Codable, CodingKeyRepresentable {
    case swipeUp, swipeDown, swipeLeft, swipeRight
    case circle, tick, zed, roof

    var title: String {
        switch self {
        case .swipeUp: return "Swipe Up"
        case .swipeDown: return "Swipe Down"
        case .swipeLeft: return "Swipe Left"
        case .swipeRight: return "Swipe Right"
        case .circle: return "Circle"
        case .tick: return "Tick ✓"
        case .zed: return "Z"
        case .roof: return "Roof ∧"
        }
    }

    var hint: String {
        switch self {
        case .swipeUp, .swipeDown, .swipeLeft, .swipeRight: return "A straight line"
        case .circle: return "Any loop, either direction"
        case .tick: return "Short stroke down, long stroke up"
        case .zed: return "Start at the top left"
        case .roof: return "Up and back down"
        }
    }

    /// The shape as points in a unit square (y = 1 is the top), the way people usually draw it.
    var drawing: [CGPoint] {
        switch self {
        case .swipeUp: return [CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)]
        case .swipeDown: return [CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0)]
        case .swipeLeft: return [CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5)]
        case .swipeRight: return [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)]
        case .circle: return ShapeRecognizer.circle(start: .pi / 2, clockwise: false)
        case .tick: return [CGPoint(x: 0, y: 0.55), CGPoint(x: 0.33, y: 0), CGPoint(x: 1, y: 1)]
        case .zed: return [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0)]
        case .roof: return [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 1, y: 0)]
        }
    }

    var isSwipe: Bool { [.swipeUp, .swipeDown, .swipeLeft, .swipeRight].contains(self) }
}

/// Recognizes a one-finger stroke. Straight lines are checked directly; other shapes are compared
/// with reference drawings after resizing both to the same box (the "$1 recognizer" method).
enum ShapeRecognizer {
    /// The trackpad is about 1.6 times wider than tall; coordinates come in as 0...1 on both axes.
    static let aspect: CGFloat = 1.6

    private static let samples = 48
    private static let minimumScore: CGFloat = 0.80

    /// The shape drawn, or nil if it was too small or didn't look like any of them.
    /// `points` are trackpad coordinates (0...1, y = 1 at the top).
    static func recognize(_ points: [CGPoint], among allowed: Set<ShapeKind>) -> ShapeKind? {
        let path = points.map { CGPoint(x: $0.x * aspect, y: $0.y) }
        guard path.count >= 3 else { return nil }
        let length = pathLength(path)
        guard length > 0.18 else { return nil }   // a tap or a wobble, not a shape

        // Straight lines: nothing strays far from the line between the two ends.
        let first = path[0], last = path[path.count - 1]
        let span = distance(first, last)
        if span > 0.15, maxDeviation(path, from: first, to: last) < span * 0.16 {
            let dx = last.x - first.x, dy = last.y - first.y
            let swipe: ShapeKind = abs(dx) > abs(dy) ? (dx > 0 ? .swipeRight : .swipeLeft)
                                                      : (dy > 0 ? .swipeUp : .swipeDown)
            return allowed.contains(swipe) ? swipe : nil
        }

        // Circles: ends close together, and the stroke turns all the way round one way.
        if allowed.contains(.circle), span < length * 0.3 {
            // Fewer points smooths out finger wobble; real corners stay sharp.
            let (turn, sharpest) = turning(resample(path, count: 24))
            // No sharp corners, so a triangle or a square doesn't count as a circle.
            if abs(turn) > 1.6 * .pi, abs(turn) < 2.6 * .pi, sharpest < 1.05 { return .circle }
        }

        let candidate = normalize(path)
        var best: (ShapeKind, CGFloat)?
        for (kind, references) in references where allowed.contains(kind) {
            for reference in references {
                let score = 1 - averageDistance(candidate, reference) / (0.5 * 2.squareRoot())
                if score > (best?.1 ?? 0) { best = (kind, score) }
            }
        }
        guard let best, best.1 >= minimumScore else { return nil }
        return best.0
    }

    // MARK: Reference drawings

    private static let references: [(ShapeKind, [[CGPoint]])] = {
        var circles: [[CGPoint]] = []
        for i in 0..<8 {
            let start = CGFloat(i) * .pi / 4
            circles.append(circle(start: start, clockwise: true))
            circles.append(circle(start: start, clockwise: false))
        }
        let roof = ShapeKind.roof.drawing
        return [
            (.circle, circles.map(normalize)),
            (.tick, [normalize(ShapeKind.tick.drawing)]),
            (.zed, [normalize(ShapeKind.zed.drawing)]),
            (.roof, [normalize(roof), normalize(roof.reversed())]),
        ]
    }()

    static func circle(start: CGFloat, clockwise: Bool) -> [CGPoint] {
        (0...32).map { i in
            let angle = start + (clockwise ? -1 : 1) * CGFloat(i) / 32 * 2 * .pi
            return CGPoint(x: 0.5 + 0.5 * cos(angle), y: 0.5 + 0.5 * sin(angle))
        }
    }

    // MARK: Geometry

    /// Same number of evenly spaced points, stretched to a unit box, centred on the origin.
    private static func normalize(_ points: [CGPoint]) -> [CGPoint] {
        var p = resample(points, count: samples)
        let xs = p.map(\.x), ys = p.map(\.y)
        let w = xs.max()! - xs.min()!, h = ys.max()! - ys.min()!
        // A very thin shape keeps its proportions instead of being blown up along its short side.
        let size = max(w, h)
        let sx = w < size * 0.3 ? size : w
        let sy = h < size * 0.3 ? size : h
        p = p.map { CGPoint(x: $0.x / max(sx, 0.0001), y: $0.y / max(sy, 0.0001)) }
        let cx = p.map(\.x).reduce(0, +) / CGFloat(p.count)
        let cy = p.map(\.y).reduce(0, +) / CGFloat(p.count)
        return p.map { CGPoint(x: $0.x - cx, y: $0.y - cy) }
    }

    private static func resample(_ points: [CGPoint], count: Int) -> [CGPoint] {
        let step = pathLength(points) / CGFloat(count - 1)
        guard step > 0 else { return Array(repeating: points[0], count: count) }
        var result = [points[0]]
        var travelled: CGFloat = 0
        var pts = points
        var i = 1
        while i < pts.count {
            let d = distance(pts[i - 1], pts[i])
            if travelled + d >= step, d > 0 {
                let t = (step - travelled) / d
                let q = CGPoint(x: pts[i - 1].x + t * (pts[i].x - pts[i - 1].x),
                                y: pts[i - 1].y + t * (pts[i].y - pts[i - 1].y))
                result.append(q)
                pts.insert(q, at: i)
                travelled = 0
            } else {
                travelled += d
            }
            i += 1
        }
        while result.count < count { result.append(points[points.count - 1]) }
        return Array(result.prefix(count))
    }

    private static func maxDeviation(_ points: [CGPoint], from a: CGPoint, to b: CGPoint) -> CGFloat {
        let len = distance(a, b)
        guard len > 0 else { return .infinity }
        return points.map { abs((b.x - a.x) * (a.y - $0.y) - (a.x - $0.x) * (b.y - a.y)) / len }.max() ?? 0
    }

    /// The sum of the angles the stroke turns through, in radians (about ±2π for one loop),
    /// and the sharpest single turn.
    private static func turning(_ points: [CGPoint]) -> (total: CGFloat, sharpest: CGFloat) {
        var total: CGFloat = 0
        var sharpest: CGFloat = 0
        for i in 2..<points.count {
            let a1 = atan2(points[i - 1].y - points[i - 2].y, points[i - 1].x - points[i - 2].x)
            let a2 = atan2(points[i].y - points[i - 1].y, points[i].x - points[i - 1].x)
            var d = a2 - a1
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            total += d
            sharpest = max(sharpest, abs(d))
        }
        return (total, sharpest)
    }

    private static func pathLength(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    private static func averageDistance(_ a: [CGPoint], _ b: [CGPoint]) -> CGFloat {
        zip(a, b).reduce(0) { $0 + distance($1.0, $1.1) } / CGFloat(min(a.count, b.count))
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
