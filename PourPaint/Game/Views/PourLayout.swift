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

    /// Main beaker: 0.33 × stageWidth wide (Codex+Claude coordinated
    /// geometry, Dec 10 — the old 0.40 vessel measured ~45px too wide
    /// against the locked concept, its rim ~43px too high and its
    /// center ~22px too far right) and 248 DU tall, filling the
    /// vertical band between the header (y58) and the history strip
    /// (y369) with its bottom at y351. Center-anchored on the stage
    /// at 0.475 × stageWidth (the concept pours into the LEFT half of
    /// the vessel; the old center put the impact right of center).
    ///
    /// Aspect note (A2.2): 0.33 × stageWidth at 248 tall is NOT the
    /// glass's 0.80 aspect — the GLASS is letterboxed to its true 0.80
    /// aspect inside it by BeakerNode, and the liquid interior is
    /// derived from the letterboxed glass frame, never from this rect.
    /// The visible glass is ~198 DU wide (~30% of the SE stage) and
    /// ~248 DU tall, matching the concept's glass height; its width is
    /// the concept's width within the art's fixed 0.80 aspect.
    var beakerRect: CGRect {
        rect(x: 0.31 * stageWidth, 103, 0.33 * stageWidth, 248)
    }
    var beakerMouthCenter: CGPoint { point(x: 0.475 * stageWidth, 103) }

    /// Pour pose (locked concept): the bottle rotates to 2.04 rad
    /// (117°), body ~27° above horizontal, mouth at the nozzle. The
    /// angle is MEASURED from the locked concept (PCA on the concept
    /// bottle's glass: 27.3° above horizontal) — the old 2.44 rad /
    /// 50° never matched the concept's bottle, and the steep tilt is
    /// what capped the fall: at 50° a big bottle's top leaves the
    /// stage before the mouth can rise. The tilted bottle is 165 DU
    /// tall: the concept's bottle is ~239 px long at our capture
    /// scale (1334×750), and the bottle is sized by OPAQUE EXTENT,
    /// not sprite rect — ~32% of the current jar sprite's height is
    /// transparent neon-bloom halo, so the visible glass is 0.679 ×
    /// tiltedSize = 112 DU ≈ 187 px on an SE capture, 78% of the
    /// concept's 239 px. The remaining 22% plus the long-necked
    /// silhouette needs the new art (separate commission — not code).
    /// The old 144 DU sprite gave only 163 px (68%). 165 is the
    /// largest sprite whose top corner still fits the scene: its
    /// offset from the nozzle is 0.5334 × 165 = 88 DU, so the top
    /// corner lands at design y2 with the nozzle at y90. The 212 DU
    /// value (tiltedSize / 0.679) does NOT fit even with the lip
    /// anchor — it needs the nozzle 31 DU below the rim. Do not raise
    /// this without re-running the visibleBottleTopCorner check.
    /// Both numbers live HERE, the single source of truth: PaintScene
    /// reads them, and `closedEndCenter` below derives from them, so
    /// the stream's closed end can never drift from the real bottle
    /// again.
    static let tiltAngle: CGFloat = 2.04
    static let tiltedSize: CGFloat = 165

    /// The bottle art's opaque fractions (measured Dec 10 from
    /// supply-tube-blue.png, 1024×1536, lip anchor at (0.5, 0.884)):
    /// the cork spans image y178–503, i.e. unit y 0.672–0.884 from
    /// the bottom, so the LIP (the pour exit, top of the cork) is at
    /// 0.884 and the opaque glass base is at 0.182. From the lip
    /// anchor the visible glass runs 0.702 of the art height down
    /// the axis to the base, and the opaque width is 72.3% of the art
    /// width. The sprite is tiltedSize tall × (2/3) tiltedSize wide,
    /// so these fractions give the VISIBLE bottle geometry — the
    /// sprite rect's corners are transparent margin and must never
    /// be pinned as if they were the bottle. The old anchor (0.5,
    /// 0.67) sat at the cork's BOTTOM edge, 27.5 DU inside the cork
    /// at the old size — the bottle poured "through" its cork.
    /// `BatchOne.pourMouthUnit` is the lip anchor; the shared
    /// `BatchOne.bottleMouthUnit` (0.5, 0.67) is NOT changed — it is
    /// the documented neck anchor (the cork's bottom edge), retained
    /// so the neck anchor stays legible in one place. The 0.884
    /// fraction lives HERE as `pourAnchorUnit` (not in BatchOne):
    /// the engine regression compiles PourLayout without
    /// BatchOneAssets (UIKit), so PourLayout must not reference it.
    static let bottleVisibleGlassFraction: CGFloat = 0.702
    static let bottleBaseUnit: CGFloat = 0.182
    /// Lip-anchor fraction of the bottle art height, from the bottom:
    /// the top of the cork, image y178 of 1536 → 1 − 178/1536 =
    /// 0.884. `BatchOne.pourMouthUnit` is (0.5, this) — one source
    /// of truth, defined here where the engine test can see it.
    static let pourAnchorUnit: CGFloat = 0.884
    static let bottleWidthFraction: CGFloat = 0.723

    /// The bottle's long axis in scene coords (mouth → base):
    /// (sin θ, −cos θ), y-up.
    var tiltAxisScene: CGVector {
        CGVector(dx: sin(Self.tiltAngle), dy: -cos(Self.tiltAngle))
    }

    /// The VISIBLE closed end (the bottle's base center): mouth +
    /// axis × the art's opaque base extent from the LIP anchor.
    /// The lip anchor is 0.884 of the sprite height from the bottom
    /// and the opaque base is at 0.182, so the visible base sits
    /// 0.702 × tiltedSize along the axis from the mouth. This is the
    /// real bottle. The drain's bottom must land HERE (its local y
    /// is −0.702 × spriteSize), not 1.7 DU below it as the old drain
    /// did.
    var visibleBottleBaseCenter: CGPoint {
        let axis = tiltAxisScene
        let d = Self.bottleVisibleGlassFraction * Self.tiltedSize * scale
        return CGPoint(x: nozzleCenter.x + axis.dx * d,
                       y: nozzleCenter.y + axis.dy * d)
    }

    /// The VISIBLE top corner of the tilted bottle: the base center
    /// plus the opaque half-width along the up-perpendicular. The
    /// computed corner is conservative: the art's rounded shoulder
    /// sits a few DU below it, so a corner a DU inside the stage
    /// means the real bottle has a few DU of margin.
    var visibleBottleTopCorner: CGPoint {
        let axis = tiltAxisScene
        let perpUp = CGVector(dx: -axis.dy, dy: axis.dx)
        let halfW = 0.5 * Self.bottleWidthFraction * (2.0 / 3.0) * Self.tiltedSize * scale
        let base = visibleBottleBaseCenter
        return CGPoint(x: base.x + perpUp.dx * halfW,
                       y: base.y + perpUp.dy * halfW)
    }

    /// Pouring bay: nozzle center 30 DU right of the beaker center
    /// and 13 DU above the rim plane (locked concept: the mouth sits
    /// outside the glass with a long graceful arc — the old bay put
    /// the mouth 11 DU BELOW the rim, so the fall was ~90px in a
    /// 750px capture; the magnitude passes raised it to 13 DU, then
    /// 20 DU above, and this coordinated pass to 13 DU above the
    /// LOWERED rim, design y90). The mouth can rise this far because
    /// the tilt flattened to ~27° (the concept's angle): the bottle's
    /// visible top corner lands ~2 DU inside the stage top, in the
    /// empty header gap between the Level pill (right edge ~x390
    /// design, SE capture) and the gear (left edge ~x603) — clear of
    /// both. The fall at the 3-band state is ~162 DU geometric
    /// (mouth→surface) and ~150 DU visible (the cork hides ~12 DU
    /// of the stream's start), ~32% of image height vs the concept's
    /// ~31%. The longer fall is the Dec 10 Codex+Claude pass.
    var nozzleCenter: CGPoint { point(x: stageWidth / 2 + 30, 90) }

    /// The bottle's closed end, computed from the REAL rotation axis
    /// — mouth + axis × (lip anchor × tiltedSize), axis = (sin θ,
    /// −cos θ) in scene coords — never a hardcoded point. The old
    /// hardcoded closed end pointed 19° below horizontal while the
    /// mouth points 50° down, so the stream left at the wrong angle
    /// ("doesn't fit the angles"). The lip anchor is 0.884 of the
    /// sprite height from the bottom, so the sprite's far edge (its
    /// base end) sits 0.884 × tiltedSize along the axis from the
    /// mouth — the old code used the full tiltedSize, 0.116 × size
    /// past the sprite. It is kept as the stream direction
    /// (PaintScene normalizes it) and is NOT a bound: the tests pin
    /// `visibleBottleBaseCenter` and `visibleBottleTopCorner`
    /// instead.
    var closedEndCenter: CGPoint {
        let axis = CGVector(dx: sin(Self.tiltAngle), dy: -cos(Self.tiltAngle))
        return CGPoint(x: nozzleCenter.x + axis.dx * Self.pourAnchorUnit * Self.tiltedSize * scale,
                       y: nozzleCenter.y + axis.dy * Self.pourAnchorUnit * Self.tiltedSize * scale)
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
    /// an SE (below the 44pt touch floor). The ladder never reaches
    /// it now — LevelGenerator caps supplies at 6 (Dec 10 Codex+Claude
    /// pass, the concept shows 3×2 larger) — but the function still
    /// supports 8 and the regression still pins its geometry. The rack
    /// cannot go wider without overflowing the stage (target 142 +
    /// beaker 0.33×stageW + rack 186 already fill it), so the densest
    /// grid stays 44 DU — verify with the Accessibility Inspector on
    /// device.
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
