import CoreGraphics

// MARK: - V2 spec §2.2–2.3: measured landscape layout.
//
// The reference stage is 800 × 450 design units (DU), origin top-left,
// x right, y down — header, target card, beaker, pouring bay, right
// supply rack, bottom history strip, and the side dock. The SpriteKit
// scene owns the stage (dock included in the 800 DU width is a SwiftUI
// panel in this app, so the scene maps the 614 DU-wide stage region:
// target + beaker + rack + history). The mapper converts design coords
// to scene coords (y-up) once, with one uniform scale, centered.
//
// Deviation, documented: the rack tile is 56 DU wide on a 57 DU pitch
// (spec §2.2: 54 DU). On the smallest supported landscape play area
// (iPhone SE, 499 × 375 pt after the 168 pt side panel) a 54 DU tile
// scales to 43.9 pt — under the 44 pt minimum touch target. 56 DU
// scales to 45.5 pt and keeps the pitch.

struct PourLayout {
    /// Stage width in DU (the 800 DU reference minus the dock).
    static let stageWidth: CGFloat = 614
    static let stageHeight: CGFloat = 450

    let scale: CGFloat
    /// Scene coords of design (0, 0) — top-left of the stage.
    let originX: CGFloat
    let originY: CGFloat

    static func make(for size: CGSize) -> PourLayout {
        let scale = min(size.width / stageWidth, size.height / stageHeight)
        return PourLayout(
            scale: scale,
            originX: (size.width - stageWidth * scale) / 2,
            originY: (size.height - stageHeight * scale) / 2)
    }

    /// Design point (y-down) → scene point (y-up).
    func point(x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: originX + x * scale, y: originY + (Self.stageHeight - y) * scale)
    }

    func size(_ width: CGFloat, _ height: CGFloat) -> CGSize {
        CGSize(width: width * scale, height: height * scale)
    }

    /// Design rect (x, y, w, h, y-down) → scene rect (y-up).
    func rect(x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        let bottomLeft = point(x: x, y + height)
        return CGRect(origin: bottomLeft, size: size(width, height))
    }

    // MARK: - Named regions (§2.2)

    /// Target card (20,100,142,225). The Batch 1 card art is square, so
    /// the card is drawn square at the spec width; the height is the
    /// art's, not the spec's 225 DU.
    var targetCardRect: CGRect { rect(x: 20, 100, 142, 142) }

    /// Main beaker outer (195,95,230,256); mouth center (310,130).
    /// ~20% larger than the original (214,117,192,213): the real beaker
    /// was undersized vs the V2/V3 reference. Centered on the old
    /// center (310,223.5) so the nozzle, canvas label (bottom y88,
    /// beaker top y95) and history strip (title y369, beaker bottom
    /// y351) all still clear. The 7–8-source rack moves to x428 so its
    /// left edge (428) clears the beaker's right edge (425).
    var beakerRect: CGRect { rect(x: 195, 95, 230, 256) }
    var beakerMouthCenter: CGPoint { point(x: 310, 130) }

    /// Pouring bay (349,59,251,108): nozzle center (376,109), closed-end
    /// center (462,79). The active bottle lives here, clear of the
    /// canvas label (ends x345) and the header (ends y58).
    var nozzleCenter: CGPoint { point(x: 376, 109) }
    var closedEndCenter: CGPoint { point(x: 462, 79) }

    /// Canvas label rect center (205,68,140,20) — left of the bay, never
    /// overlapped by the tube.
    var canvasLabelCenter: CGPoint { point(x: 275, 78) }
    /// Target label center, above the card.
    var targetLabelCenter: CGPoint { point(x: 91, 88) }
    /// Rack heading center (514,166).
    var rackLabelCenter: CGPoint { point(x: 514, 166) }

    // MARK: - History strip (V3 §4)

    /// Title, left-aligned on the row above the slots.
    var historyTitlePoint: CGPoint { point(x: 34, 369) }
    /// Status, right-aligned on the same row as the title (ends x588).
    var historyStatusPoint: CGPoint { point(x: 588, 369) }
    /// Slot i (54×33 DU at x36+67i, y380), left -> right = bottom -> top.
    func historySlot(_ i: Int) -> CGRect { rect(x: 36 + CGFloat(i) * 67, 380, 54, 33) }

    // MARK: - Supply rack (§2.2)

    /// Rack grid for `count` sources, in design coords (y-down).
    /// 1–3 sources: one row. 4–6: 3 cols × 2 rows, pitch 57 × 78, tiles
    /// 56 × 73 at (428,175). 7–8: 4 cols × 2 rows, pitch 46 × 78, tiles
    /// 44 × 73 at (416,175). 9–10: paged, 8 per page (same 4 × 2 grid).
    /// Returns tile rects in supply order (row-major), plus paging info.
    static func rackGrid(count: Int) -> (tiles: [CGRect], cols: Int, rows: Int, pageSize: Int) {
        let rows: Int
        let cols: Int
        let tileW: CGFloat
        let tileH: CGFloat = 73
        let pitchX: CGFloat
        let pitchY: CGFloat = 78
        let originX: CGFloat
        let originY: CGFloat = 175
        switch count {
        case ...3:
            rows = 1; cols = max(count, 1); tileW = 56; pitchX = 57; originX = 428
        case 4...6:
            rows = 2; cols = 3; tileW = 56; pitchX = 57; originX = 428
        default:
            // 7–8 sources share the 428 left edge: the enlarged beaker
            // (right edge x425) leaves a 3 DU gap, and the 4-col grid
            // still ends at 610 < 614.
            rows = 2; cols = 4; tileW = 44; pitchX = 46; originX = 428
        }
        let pageSize = cols * rows
        let shown = min(count, pageSize)
        var tiles: [CGRect] = []
        for i in 0..<shown {
            let col = i % cols
            let row = i / cols
            tiles.append(CGRect(x: originX + CGFloat(col) * pitchX,
                                y: originY + CGFloat(row) * pitchY,
                                width: tileW, height: tileH))
        }
        return (tiles, cols, rows, pageSize)
    }

    /// Smallest rack tile hit width (pt) for a scene of this size, at the
    /// densest grid (8 sources, 44 DU tiles). Must stay ≥ 44 pt.
    func minRackTileHitWidth() -> CGFloat {
        44 * scale
    }

    /// Rack tile hit width (pt) for a given source count.
    func rackTileHitWidth(count: Int) -> CGFloat {
        let tileW = Self.rackGrid(count: count).tiles.first?.width ?? 56
        return tileW * scale
    }
}

// MARK: - History-only strip model (V3 §4)
//
// The strip is a record of actions ALREADY taken — never a recipe. It is
// derived from one committed snapshot (the settled canvas + the committed
// pour count), so the strip, the count and the matched progress can never
// disagree, and no solver output can leak into it: the only inputs are
// what the player actually poured.

struct PourHistory: Equatable {
    /// "YOUR POURS" in layer mode; "YOUR MOVES" in modes with Swirl.
    let title: String
    /// Committed colors, bottom -> top (the settled canvas).
    let committed: [Int]
    let target: [Int]
    let pours: Int

    init(title: String = "YOUR POURS", committed: [Int], target: [Int], pours: Int) {
        self.title = title
        self.committed = committed
        self.target = target
        self.pours = pours
    }

    /// Slots: one per target band — the committed colors, then empty
    /// neutral slots for the bands not yet poured. A filled sixth slot
    /// does not mean no moves remain: pours can exceed the target count
    /// (undo / re-pour), and the status line always shows the real count.
    var slots: [Int?] {
        committed.map { Optional($0) }
            + Array(repeating: nil, count: max(0, target.count - committed.count))
    }

    /// Correct-prefix progress: a wrong committed pour counts as a move
    /// but does NOT increase matched bands.
    var bandsMatched: Int { correctPrefixLength(canvas: committed, target: target) }

    var status: String {
        "\(bandsMatched)/\(target.count) bands matched · \(pours) \(pours == 1 ? "pour" : "pours")"
    }
}
