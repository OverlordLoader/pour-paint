import CoreGraphics

// MARK: - V2 spec §4.4: the pour stream is a dynamic tapered Bézier,
// never a static ribbon asset in gameplay.
//
// Cubic Bézier from the real nozzle marker (P0) to the actual moving
// liquid surface (P3), sampled 24–32 segments, width
// w(u) = 28(1−u) + 12u + 2.5·sin(2π(2u − 3t)), clamped 12–28 DU.
// All geometry here is in the caller's coordinate space; the scene
// computes it in scene coords (y-up) with the spec formulas mirrored.

enum PourStreamGeometry {
    /// P1 = P0 + nozzleDirection × 30 DU; P2 pulls the curve toward the
    /// surface while keeping it gravity-directed and monotonic.
    /// `unit` is DU per point (the layout scale), so control lengths
    /// stay in DU.
    static func controlPoints(from p0: CGPoint, nozzleDirection: CGVector,
                              to p3: CGPoint, unit: CGFloat) -> (CGPoint, CGPoint) {
        let length = max(hypot(nozzleDirection.dx, nozzleDirection.dy), 0.001)
        let dir = CGVector(dx: nozzleDirection.dx / length, dy: nozzleDirection.dy / length)
        let p1 = CGPoint(x: p0.x + dir.dx * 30 * unit, y: p0.y + dir.dy * 30 * unit)
        // Scene coords are y-up: the design formula's
        // max(P0.y + 18, P3.y − 36) (y-down) mirrors to min here.
        let p2 = CGPoint(x: p3.x + 8 * unit,
                         y: min(p0.y - 18 * unit, p3.y + 36 * unit))
        return (p1, p2)
    }

    static func point(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, at u: CGFloat) -> CGPoint {
        let v = 1 - u
        return CGPoint(
            x: v * v * v * p0.x + 3 * v * v * u * p1.x + 3 * v * u * u * p2.x + u * u * u * p3.x,
            y: v * v * v * p0.y + 3 * v * v * u * p1.y + 3 * v * u * u * p2.y + u * u * u * p3.y)
    }

    static func derivative(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, at u: CGFloat) -> CGVector {
        let v = 1 - u
        return CGVector(
            dx: 3 * v * v * (p1.x - p0.x) + 6 * v * u * (p2.x - p1.x) + 3 * u * u * (p3.x - p2.x),
            dy: 3 * v * v * (p1.y - p0.y) + 6 * v * u * (p2.y - p1.y) + 3 * u * u * (p3.y - p2.y))
    }

    /// Stream FULL-width function in DU (spec §4.4), clamped 10–34.
    /// The concept (Henry's locked target) shows a THICK glossy stream
    /// that narrows HARD as it falls: ~34 DU at the mouth thinning to
    /// ~10 DU at the landing, a 71% reduction. The old linear 34→15 DU
    /// held ~77% of the mouth width at mid-fall (measured ~43 px
    /// saturated core through y180–260) and read as a uniform column;
    /// the concept's core is ~69% of the mouth at 1/4 fall, ~50% at
    /// mid-fall, ~38% near the landing (hue-core, scaled). So the base
    /// profile is a power curve, 10 + 24·(1−u)^1.4: 34 → 26.0 → 19.1 →
    /// 13.4 → 10 DU at u = 0 / .25 / .5 / .75 / 1, i.e. fractions
    /// .76 / .56 / .39 of the mouth at the quarter points — inside the
    /// concept's measured band. The wobble amplitude now scales with
    /// the local width (0.09× base: ~3.1 DU at the mouth, ~0.9 DU at
    /// the landing) instead of a flat ±3.0 DU, so the thin landing
    /// stays steady instead of lumping ±30% frame to frame; the mouth
    /// keeps the same ±3 DU texture it had. (An earlier comment called
    /// this a half-width; it is not: outlinePath halves it — `let half
    /// = sample.width / 2` — and highlightPath treats it as the full
    /// width too. The rendering was always self-consistent; only the
    /// doc was wrong.)
    static func width(at u: CGFloat, time: CGFloat) -> CGFloat {
        let base = 10 + 24 * pow(1 - u, 1.4)
        let wobble = 0.09 * base * sin(2 * .pi * (2 * u - 3 * time))
        return min(max(base + wobble, 10), 34)
    }

    /// Sampled centerline + width (in DU, scaled by `unit`) from uTail
    /// to uHead: the visible interval [uTail, uHead] clips the stream
    /// for the travel/tail phases instead of scaling a full ribbon.
    /// A3.4 — the head tapers: near u ≈ head the width is multiplied
    /// by min(1, (head − u) / 0.12), so the advancing tip narrows to a
    /// point instead of ending in a flat cut.
    static func sample(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint,
                       head: CGFloat, tail: CGFloat, time: CGFloat,
                       unit: CGFloat, segments: Int = 28) -> [(point: CGPoint, width: CGFloat)] {
        guard head > tail else { return [] }
        let count = max(2, segments)
        var out: [(CGPoint, CGFloat)] = []
        for k in 0...count {
            let u = tail + (head - tail) * CGFloat(k) / CGFloat(count)
            let taper = min(1, (head - u) / 0.12)
            out.append((point(p0: p0, p1: p1, p2: p2, p3: p3, at: u),
                        width(at: u, time: time) * taper * unit))
        }
        return out
    }

    /// Closed outline path through the sampled cross-sections: left edge
    /// forward, right edge back. Falls back to the previous normal when
    /// the derivative vanishes (endpoints too close).
    static func outlinePath(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint,
                            head: CGFloat, tail: CGFloat, time: CGFloat,
                            unit: CGFloat, segments: Int = 28) -> CGPath? {
        let samples = sample(p0: p0, p1: p1, p2: p2, p3: p3,
                             head: head, tail: tail, time: time, unit: unit, segments: segments)
        guard samples.count >= 2 else { return nil }
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        var normal = CGVector(dx: 0, dy: 1)
        for (index, sample) in samples.enumerated() {
            let u = tail + (head - tail) * CGFloat(index) / CGFloat(max(samples.count - 1, 1))
            let d = derivative(p0: p0, p1: p1, p2: p2, p3: p3, at: u)
            let len = hypot(d.dx, d.dy)
            if len > 0.001 {
                normal = CGVector(dx: -d.dy / len, dy: d.dx / len)
            }
            let half = sample.width / 2
            left.append(CGPoint(x: sample.point.x + normal.dx * half,
                                y: sample.point.y + normal.dy * half))
            right.append(CGPoint(x: sample.point.x - normal.dx * half,
                                 y: sample.point.y - normal.dy * half))
        }
        let path = CGMutablePath()
        path.move(to: left[0])
        for point in left.dropFirst() { path.addLine(to: point) }
        for point in right.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }

    /// The x where the centerline crosses a horizontal plane at `y`
    /// (scene coords, y-up), by sampling. Nil when it never crosses.
    static func crossingX(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint,
                          atY y: CGFloat, segments: Int = 64) -> CGFloat? {
        var previous = point(p0: p0, p1: p1, p2: p2, p3: p3, at: 0)
        for k in 1...segments {
            let u = CGFloat(k) / CGFloat(segments)
            let current = point(p0: p0, p1: p1, p2: p2, p3: p3, at: u)
            if (previous.y - y) * (current.y - y) <= 0, current.y != previous.y {
                let t = (y - previous.y) / (current.y - previous.y)
                return previous.x + t * (current.x - previous.x)
            }
            previous = current
        }
        return nil
    }
}
