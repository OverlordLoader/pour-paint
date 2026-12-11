import CoreGraphics

// MARK: - V2 spec §2.2–2.3: measured landscape layout.
//
// The reference stage is 450 design units (DU) tall, origin top-left,
// x right, y down — header, target card, beaker, pouring bay, right
// supply rack, bottom history strip, and the side dock. The SpriteKit
// scene owns the stage (dock excluded: the dock is a SwiftUI panel in
// this app, so the scene maps the stage region: target + beaker + rack
// + history). The mapper converts design coords to scene coords (y-up)
// once, with one uniform vertical scale.
//
// FLUID WIDTH (Claude review A1.1 — the old fixed 614 DU stage
// letterboxed ~20% on modern iPhones): the stage is NO LONGER a fixed
// aspect. `scale = size.height / 450` (vertical fit is the real
// constraint); `stageWidth = size.width / scale` is whatever the play
// area is wide in DU. X-positioned regions anchor instead of using
// literals: the target card left-anchors, the beaker center-anchors,
// the rack right-anchors. On an iPhone SE (557 × 375 pt play area
// after the 110pt panel) stageWidth is ~668 DU; on wider phones it
// grows and the regions spread instead of letterboxing. This cannot be
// pixel-proven on a modern iPhone in CI (SE-only smoke runs) — the
// modern-iPhone framing is code-verified, not capture-proven.
//
// Deviation, documented: the rack tile is 56 DU wide on a 57 DU pitch
// (spec §2.2: 54 DU). On the smallest supported landscape play area
// (iPhone SE, 557 × 375 pt after the 110pt side panel) a 54 DU tile
// scales to 45.0 pt — just over the 44 pt minimum touch target. 56 DU
// scales to 46.7 pt and keeps the pitch.

struct PourLayout {
    /// Legacy reference width (the old fixed stage). Kept so the old
    /// number stays legible in comments; the live width is the instance
    /// `stageWidth` below.
    static let stageWidth: CGFloat = 614
    static let stageHeight: CGFloat = 450

    let scale: CGFloat
    /// The stage's live width in DU: the play area's width at this
    /// scale. Shadows the static above — regions read this, never the
    /// 614 literal.
    let stageWidth: CGFloat
    /// Scene coords of design (0, 0) — top-left of the stage.
    let originX: CGFloat
    let originY: CGFloat

    static func make(for size: CGSize) -> PourLayout {
        let scale = size.height / stageHeight
        let stageWidth = size.width / scale
        return PourLayout(
            scale: scale,
            stageWidth: stageWidth,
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

    /// Target card (20,100,142,142), left-anchored. The Batch 1 card
    /// art is square, so the card is drawn square at the spec width;
    /// the height is the art's, not the spec's 225 DU.
    var targetCardRect: CGRect { rect(x: 20, 100, 142, 142) }

    /// Main beaker: 0.40 × stageWidth wide (A1.2 — the real beaker was
    /// 18–19% of screen width vs the V2/V3 40–45%) and 300 DU tall,
    /// filling the vertical band between the header (y58) and the
    /// history strip (y369). Center-anchored on the stage.
    ///
    /// Aspect note (A2.2): 0.40 × stageWidth at 300 tall is NOT 2:3 —
    /// a 2:3 beaker 0.40 wide would need 459 DU of height in a 450 DU
    /// stage, so the three numbers cannot all hold. The RECT is
    /// 0.40 × 300; the GLASS is letterboxed to its true 2:3 aspect
    /// inside it by BeakerNode, and the liquid interior is derived
    /// from the letterboxed glass frame, never from this rect. The
    /// visible glass is ~200 DU wide (~33% of the SE stage) — the
    /// honest maximum at 2:3 in this vertical band.
    var beakerRect: CGRect {
        rect(x: 0.30 * stageWidth, 63, 0.40 * stageWidth, 300)
    }
    var beakerMouthCenter: CGPoint { point(x: stageWidth / 2, 98) }

    /// Pour pose (locked concept): the bottle rotates to 2.44 rad
    /// (140°), body ~50° above horizontal, mouth at the nozzle. The
    /// tilted bottle is 96 DU tall — a hero pourer, ~1/3 the beaker
    /// height. Both numbers live HERE, the single source of truth:
    /// PaintScene reads them, and `closedEndCenter` below derives
    /// from them, so the stream's closed end can never drift from
    /// the real bottle again.
    static let tiltAngle: CGFloat = 2.44
    static let tiltedSize: CGFloat = 96

    /// Pouring bay: nozzle center 90 DU right of the beaker center
    /// and 20 DU above the rim plane (locked concept: the mouth sits
    /// outside the glass with a long graceful arc, not right at the
    /// rim — the old bay put the mouth 11 DU BELOW the rim, so the
    /// fall was ~90px in a 750px capture; the magnitude pass raised it
    /// to 13 DU above, and magnitude pass 2 to 20 DU, the most the
    /// stage allows: the bottle's base reaches design y4.7, still
    /// inside the stage). The bottle's base sits inside the header
    /// band's vertical range but in the empty gap between the Level
    /// pill (right edge ~x645 in the capture) and the gear (x1006+),
    /// clear of both; the bottle's visible top corner lands ~x710,
    /// y53 in the capture, clear of the pill. The longer fall is the
    /// Dec 10 magnitude pass 2.
    var nozzleCenter: CGPoint { point(x: stageWidth / 2 + 90, 78) }

    /// The bottle's closed end, computed from the REAL rotation axis
    /// — mouth + axis × tiltedSize, axis = (sin θ, −cos θ) in scene
    /// coords — never a hardcoded point. The old hardcoded closed end
    /// pointed 19° below horizontal while the mouth points 50° down,
    /// so the stream left at the wrong angle ("doesn't fit the angles").
    ///
    /// Honest bound (see EngineRegression): at 96 DU the base reaches
    /// design y11.5, inside the header band's vertical range (DU y10–58)
    /// but in the empty gap between the Level pill and the gear — no
    /// header control sits there, verified in pour.png. It stays inside
    /// the stage and clear of the rack (top DU y156).
    var closedEndCenter: CGPoint {
        let axis = CGVector(dx: sin(Self.tiltAngle), dy: -cos(Self.tiltAngle))
        return CGPoint(x: nozzleCenter.x + axis.dx * Self.tiltedSize * scale,
                       y: nozzleCenter.y + axis.dy * Self.tiltedSize * scale)
    }

    /// Target label center, above the card.
    var targetLabelCenter: CGPoint { point(x: 91, 88) }
    /// Rack heading center (panel center, panel top y156).
    var rackLabelCenter: CGPoint { point(x: stageWidth - 97, 166) }

    // MARK: - History strip (V3 §4)

    /// Title, left-aligned on the row above the slots.
    var historyTitlePoint: CGPoint { point(x: 34, 369) }
    /// Status, right-aligned on the same row as the title.
    var historyStatusPoint: CGPoint { point(x: stageWidth - 26, 369) }
    /// Slot i (54×33 DU at x36+67i, y380), left -> right = bottom -> top.
    /// Left-anchored: the strip is a fixed-width record, so it does not
    /// stretch on wider stages — only the status (above) right-anchors.
    func historySlot(_ i: Int) -> CGRect { rect(x: 36 + CGFloat(i) * 67, 380, 54, 33) }

    // MARK: - Supply rack (§2.2)

    /// Rack grid for `count` sources, in design coords (y-down).
    /// Right-anchored: the panel is 186 DU wide ending 4 DU from the
    /// stage's right edge, so the grid origin is stageWidth − 190.
    /// 1–3 sources: one row. 4–6: 3 cols × 2 rows, pitch 57 × 78, tiles
    /// 56 × 73. 7–8: 4 cols × 2 rows, pitch 46 × 78, tiles 44 × 73.
    /// 9–10: paged, 8 per page (same 4 × 2 grid).
    /// Returns tile rects in supply order (row-major), plus paging info.
    ///
    /// Known limit: the 44 DU tiles of the 7–8 grid scale to ~37pt on
    /// an SE (below the 44pt touch floor). The rack cannot go wider
    /// without overflowing the stage (target 142 + beaker 0.40×stageW
    /// + rack 186 already fill it), so the densest grid stays 44 DU —
    /// verify with the Accessibility Inspector on device.
    func rackGrid(count: Int) -> (tiles: [CGRect], cols: Int, rows: Int, pageSize: Int) {
        let rows: Int
        let cols: Int
        let tileW: CGFloat
        let tileH: CGFloat = 73
        let pitchX: CGFloat
        let pitchY: CGFloat = 78
        let originX: CGFloat = stageWidth - 190
        let originY: CGFloat = 175
        switch count {
        case ...3:
            rows = 1; cols = max(count, 1); tileW = 56; pitchX = 57
        case 4...6:
            rows = 2; cols = 3; tileW = 56; pitchX = 57
        default:
            rows = 2; cols = 4; tileW = 44; pitchX = 46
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
    /// densest grid (8 sources, 44 DU tiles). Must stay ≥ 44 pt for the
    /// 1–6 grids; see the rackGrid note for the 7–8 limit.
    func minRackTileHitWidth() -> CGFloat {
        44 * scale
    }

    /// Rack tile hit width (pt) for a given source count.
    func rackTileHitWidth(count: Int) -> CGFloat {
        let tileW = rackGrid(count: count).tiles.first?.width ?? 56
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
    /// Par (the 3-star line) and the standard-moves budget (the 2-star
    /// line), for the star projection and the status line. Defaults are
    /// the target count: a history without a budget is graded as par.
    let par: Int
    let pourLimit: Int
    /// Hints used so far: any hint caps the run at 1 star.
    let hintsUsed: Int
    /// D5(ii) — total taps including undone ones, the star grade's
    /// input. Nil when unknown (unit tests without an engine): falls
    /// back to the committed pour count.
    let totalPours: Int?

    init(title: String = "YOUR POURS", committed: [Int], target: [Int], pours: Int,
         par: Int? = nil, pourLimit: Int? = nil, hintsUsed: Int = 0,
         totalPours: Int? = nil) {
        self.title = title
        self.committed = committed
        self.target = target
        self.pours = pours
        self.par = par ?? target.count
        self.pourLimit = pourLimit ?? target.count
        self.hintsUsed = hintsUsed
        self.totalPours = totalPours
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

    /// Standard moves left (the 2-star budget). Reaching zero is a soft
    /// milestone, never a block.
    var poursLeft: Int { max(0, pourLimit - pours) }

    /// The star rule, graded on total taps including undone ones
    /// (D5(ii)): 1 after any hint, 3 within par, 2 within the
    /// standard-moves budget, 1 beyond it.
    private func starsFor(pours: Int) -> Int {
        if hintsUsed > 0 { return 1 }
        if pours <= par { return 3 }
        if pours <= pourLimit { return 2 }
        return 1
    }

    /// Stars earned if the run ended now, at the committed pour count.
    var stars: Int { starsFor(pours: totalPours ?? pours) }

    /// Stars the player is on track for if they win from here without
    /// another hint or extra pour: the same grade, shown live in the
    /// strip so the star tier is visible during play (A1.4).
    var projectedStars: Int { starsFor(pours: totalPours ?? pours) }

    /// The single source of progress (A1.3): bands matched, pours,
    /// par and pours left. The HUD subtitle and the panel's progress
    /// row were deleted so this line is the only copy.
    var status: String {
        "\(bandsMatched)/\(target.count) bands matched · \(pours) \(pours == 1 ? "pour" : "pours") · Par \(par) · \(poursLeft) left"
    }
}
