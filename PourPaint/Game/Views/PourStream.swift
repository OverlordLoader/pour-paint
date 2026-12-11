import CoreGraphics

// MARK: - V2 spec §4.4: the pour stream is a dynamic tapered Bézier,
// never a static ribbon asset in gameplay.
//
// Cubic Bézier from the real nozzle marker (P0) to the actual moving
// liquid surface (P3), sampled 24–32 segments, width
// w(u) = 20 + 6·(1−u)^1.2 + 0.09·base·sin(2π(2u − 3t)), clamped 18–27 DU.
// All geometry here is in the caller's coordinate space; the scene
// computes it in scene coords (y-up) with the spec formulas mirrored.

enum PourStreamGeometry {
    /// One shared segment count (r5 N5): quad construction, sampling
    /// and texture slicing must agree or slice i silently stops
    /// matching quad i's geometry.
    static let segmentCount = 28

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

    /// Stream FULL-width function in DU (spec §4.4), clamped 18–27.
    /// The concept (Henry's locked target) shows a broad near-parallel
    /// RIBBON, not a cone: re-measured Dec 10 by OUTLINE (luma edge,
    /// perpendicular to the centreline — Tier 1.1), the concept's stream
    /// is ~26 DU at the mouth thinning to ~20 DU at the landing, a ~23%
    /// reduction. The old power curve (10 + 24·(1−u)^1.4, 34 → 10 DU,
    /// 71%) came from a hue-core/saturation filter: the concept's stream
    /// gets glossier and paler toward the bottom, so the filter reported
    /// a narrowing core while the liquid body doesn't narrow, and the
    /// taper pass double-counted that ratio onto the outline. So the
    /// base profile is a shallow ribbon, 20 + 6·(1−u)^1.2: 26 → 24.2 →
    /// 22.6 → 21.1 → 20 DU at u = 0 / .25 / .5 / .75 / 1. The wobble
    /// amplitude scales with the local width (0.09× base) so the
    /// landing stays steady instead of lumping frame to frame.
    /// (This is a full width; outlinePath halves it — `let half =
    /// sample.width / 2` — and the gradient quads treat it as the full
    /// width too. The rendering is self-consistent.)
    static func width(at u: CGFloat, time: CGFloat) -> CGFloat {
        let base = 20 + 6 * pow(1 - u, 1.2)
        let wobble = 0.09 * base * sin(2 * .pi * (2 * u - 3 * time))
        return min(max(base + wobble, 18), 27)
    }

    /// Sampled centerline + width (in DU, scaled by `unit`) from uTail
    /// to uHead: the visible interval [uTail, uHead] clips the stream
    /// for the travel/tail phases instead of scaling a full ribbon.
    /// A3.4 — the head tapers: near u ≈ head the width is multiplied
    /// by min(1, (head − u) / 0.12), so the advancing tip narrows to a
    /// point instead of ending in a flat cut. The taper applies ONLY
    /// at an end that is actually in motion: during feed the stream is
    /// complete (head == 1, tail == 0) and the endpoint under the
    /// surface keeps its FULL width — the old code multiplied the
    /// completed stream's endpoint to ZERO width at u = 1 despite the
    /// stated 10 DU. During tail the receding cut end (u ≈ tail)
    /// tapers instead.
    static func sample(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint,
                       head: CGFloat, tail: CGFloat, time: CGFloat,
                       unit: CGFloat, segments: Int = PourStreamGeometry.segmentCount) -> [(point: CGPoint, width: CGFloat)] {
        guard head > tail else { return [] }
        let count = max(2, segments)
        var out: [(CGPoint, CGFloat)] = []
        for k in 0...count {
            let u = tail + (head - tail) * CGFloat(k) / CGFloat(count)
            let headTaper: CGFloat = head < 1 ? min(1, (head - u) / 0.12) : 1
            let tailTaper: CGFloat = tail > 0 ? min(1, (u - tail) / 0.12) : 1
            out.append((point(p0: p0, p1: p1, p2: p2, p3: p3, at: u),
                        width(at: u, time: time) * headTaper * tailTaper * unit))
        }
        return out
    }

    /// Closed outline path through the sampled cross-sections: left edge
    /// forward, right edge back. Falls back to the previous normal when
    /// the derivative vanishes (endpoints too close).
    static func outlinePath(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint,
                            head: CGFloat, tail: CGFloat, time: CGFloat,
                            unit: CGFloat, segments: Int = PourStreamGeometry.segmentCount) -> CGPath? {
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

    /// Texture slice for stream segment `segment` of `segments`
    /// over the visible interval [tail, head] (Bézier u, 0 at the
    /// bottle, 1 at the splash). The stream texture's image top is
    /// downstream (t=1) and SKTexture rects are bottom-left origin,
    /// so rect y IS the downstream coordinate: segment i covers
    /// u ∈ [tail + (head−tail)·i/segments, …(i+1)/segments] and
    /// its slice is exactly that interval. The previous mapping
    /// (y = 1 − (i+1)/28, full-field slices regardless of the
    /// visible interval) ran the along-length shading backwards
    /// with a jump at every quad boundary and compressed the whole
    /// field into partial streams (r4 Codex P2). Adjacent slices
    /// share an edge by construction; the engine test pins it.
    static func sliceRect(segment: Int, segments: Int,
                          tail: CGFloat, head: CGFloat) -> CGRect {
        let count = max(segments, 1)
        let start = tail + (head - tail) * CGFloat(segment) / CGFloat(count)
        let end = tail + (head - tail) * CGFloat(segment + 1) / CGFloat(count)
        return CGRect(x: 0, y: start, width: 1, height: max(end - start, 0))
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
