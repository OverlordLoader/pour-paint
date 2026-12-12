import SpriteKit
import UIKit

/// Batch 1 art nodes: the target card, the canvas beaker, and the corked
/// supply tubes, drawn from the delivered Batch 1 images. They share the
/// BoardTubeNode interface with the procedural TubeNode, so the scene
/// drives them the same way; the portrait board keeps TubeNode.
///
/// The liquid itself is procedural, not the delivered band image: the
/// band image is a beveled pill with transparent margins, and drawing
/// it per band read as separate pills with dark gaps. The scene's
/// target stack and beaker draw contiguous liquid volumes (LiquidNode,
/// V2 spec §4.2) in the palette's exact colors — no hue rotation is
/// needed for them. The hue-rotated band image still serves the small
/// SwiftUI thumbnails (MiniPaintTube) via `BatchOne.bandImage`, and
/// the supply tubes are hue-rotated per game color with the cork
/// masked back to tan (BatchOne.supplyTexture, Dec 10 Codex+Claude
/// pass) — Mint/Sky/Blueberry/Lagoon no longer share one blue file.
/// The number pill below a tube is color-ID accessibility mode only.
/// Every texture accessor returns nil when an asset is missing; the
/// nodes then fall back to a procedural shape in the game's flat
/// color, so the game stays playable.
///
/// The target artwork card: the liquid column (LiquidNode) inside the
/// card's measured interior, with a gold check on each slot the player
/// has already matched (A4a — the target↔canvas comparison, set by the
/// scene before each render).
final class TargetCardNode: BoardTubeNode {
    private let side: CGFloat
    private let finish: Cosmetic
    private var bandLayer: SKNode!
    /// Unit rows already matched (correct prefix length), set by the
    /// scene from the live canvas before render.
    var matchedPrefix: Int = 0

    init(side: CGFloat, finish: Cosmetic) {
        self.side = side
        self.finish = finish
        super.init(index: -1, tubeW: side, tubeH: side)
        if let tex = BatchOne.targetCardTexture() {
            let card = SKSpriteNode(texture: tex, size: CGSize(width: side, height: side))
            card.position = CGPoint(x: 0, y: side / 2)
            card.zPosition = 0
            addChild(card)
        } else {
            let card = SKShapeNode(rect: CGRect(x: -side / 2, y: 0, width: side, height: side),
                                   cornerRadius: 18)
            card.fillColor = .white
            card.strokeColor = .clear
            card.zPosition = 0
            addChild(card)
        }
        bandLayer = SKNode()
        bandLayer.zPosition = 1
        addChild(bandLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Target band j (bottom -> top) sits in the card's interior as a
    /// chunky glossy pill: one delivered band-glossy sprite per band, in
    /// the same six contiguous rows the liquid column used (shared
    /// boundaries, no gaps — the delivered pills' 7–22px gaps were the
    /// pill look). The working beaker stays one contiguous wet volume
    /// (LiquidNode): the mock's contrast — pills are the recipe, your
    /// paint is one volume. Falls back to the liquid column if any band
    /// art is missing, so the target never renders empty. The scene
    /// sets matchedPrefix first; its gold checks ride at the same
    /// geometry the column used (A4a).
    override func render(_ bands: [Int], palette: [GameColor]) {
        bandLayer.removeAllChildren()
        let unit = BatchOne.targetInteriorRect()
        let frame = CGRect(x: (unit.minX - 0.5) * side, y: unit.minY * side,
                           width: unit.width * side, height: unit.height * side)
        // The delivered card art bakes SIX grey wells. On a level
        // with fewer bands the active pills are taller than the
        // baked wells, so the six wells showed through behind and
        // between three pills (level-1 capture, Dec 10 r2 review).
        // For rows ≠ 6, cover the interior with a plate in the
        // card's own interior color and draw exactly `rows` wells;
        // the six-row card keeps the baked art untouched.
        if bands.count != 6 {
            let plate = SKShapeNode(rect: frame.insetBy(dx: -side * 0.012, dy: -side * 0.012),
                                    cornerRadius: side * 0.045)
            plate.fillColor = UIColor(hex: 0xE9E1F8)
            plate.strokeColor = .clear
            plate.zPosition = 0
            bandLayer.addChild(plate)
            for j in bands.indices {
                let row = BatchOne.targetContiguousRect(band: j, rows: bands.count)
                let rowRect = CGRect(x: (row.minX - 0.5) * side, y: row.minY * side,
                                     width: row.width * side, height: row.height * side)
                let well = SKShapeNode(
                    rect: rowRect.insetBy(dx: rowRect.width * 0.008,
                                          dy: rowRect.height * 0.07),
                    cornerRadius: rowRect.height * 0.36)
                well.fillColor = UIColor(hex: 0xD8CDEE)
                well.strokeColor = UIColor(hex: 0xC4B4E2)
                well.lineWidth = 1
                well.zPosition = 0
                bandLayer.addChild(well)
            }
        }
        var pillsDrawn = true
        for (j, colorId) in bands.enumerated() {
            guard let tex = BatchOne.bandTexture(for: colorId) else { pillsDrawn = false; break }
            // Sized to the target's own row count (Dec 10 Codex+Claude
            // pass): a three-band level shows three rows, not six
            // slots for three bands. On the plated card the pill
            // insets inside its well, like the baked six.
            let row = BatchOne.targetContiguousRect(band: j, rows: bands.count)
            var rect = CGRect(x: (row.minX - 0.5) * side, y: row.minY * side,
                              width: row.width * side, height: row.height * side)
            if bands.count != 6 {
                rect = rect.insetBy(dx: rect.width * 0.018, dy: rect.height * 0.16)
            }
            let pill = SKSpriteNode(texture: tex, size: rect.size)
            pill.position = CGPoint(x: rect.midX, y: rect.midY)
            pill.zPosition = 1
            bandLayer.addChild(pill)
        }
        if !pillsDrawn {
            bandLayer.removeAllChildren()
            bandLayer.addChild(LiquidNode.column(frame: frame, capacity: canvasCapacity,
                                                 bands: bands, palette: palette,
                                                 finishID: finish.id,
                                                 matchedPrefix: matchedPrefix, scale: 1))
            return
        }
        // Match state, one per matched unit row (A4a): a gold edge
        // bar in the card's left margin plus a gold check badge at
        // the pill's right end. The old bar sat at frame.minX−5 —
        // outside the card entirely, floating on the backdrop —
        // and the check glyph was squeezed into the margin and
        // clipped by the pill (r4 D2; now visible on every pour
        // since matched state refreshes in animated play). The
        // badge veils only its own disc, not the pigment the
        // player compares against the beaker.
        let unitH = frame.height / CGFloat(max(bands.count, 1))
        for j in 0..<min(matchedPrefix, bands.count) {
            let rowY = frame.minY + CGFloat(j) * unitH
            // Bar just inside the interior frame's left edge: the
            // card art is inset within its sprite (transparent
            // margin), so sprite-edge-relative placement still
            // landed on the backdrop in the first capture read.
            let barW = max(3, side * 0.02)
            // Proportional inset (r6 A7): a fixed 4pt inset is
            // absorbed by the 1.04 win-pulse growth on iPad-size
            // cards (side ~2x iPhone), pushing the bar/badge to
            // the plate edge; scale the inset with the card.
            let inset = max(4, side * 0.016)
            let bar = SKShapeNode(rect: CGRect(x: frame.minX + inset,
                                               y: rowY + unitH * 0.12,
                                               width: barW, height: unitH * 0.76),
                                  cornerRadius: barW / 2)
            bar.fillColor = UIColor(hex: 0xFFD60A)
            bar.strokeColor = .clear
            bar.zPosition = 2
            bandLayer.addChild(bar)
            let badgeD = min(unitH * 0.82, 18)
            let badge = SKShapeNode(circleOfRadius: badgeD / 2)
            badge.position = CGPoint(x: frame.maxX - badgeD / 2 - inset - 2,
                                     y: rowY + unitH / 2)
            badge.fillColor = UIColor(hex: 0xFFD60A)
            badge.strokeColor = UIColor(hex: 0x8A6D00)
            badge.lineWidth = 1
            badge.zPosition = 3
            bandLayer.addChild(badge)
            let check = SKLabelNode(fontNamed: "AvenirNext-Bold")
            check.text = "✓"
            check.fontSize = badgeD * 0.72
            check.fontColor = UIColor(hex: 0x3A2E00)
            check.verticalAlignmentMode = .center
            check.horizontalAlignmentMode = .center
            check.position = badge.position
            check.zPosition = 4
            bandLayer.addChild(check)
        }
    }

    override func popTop() {
        bandLayer.removeAction(forKey: "pop")
        bandLayer.setScale(1.0)
        bandLayer.position = .zero
        // Scale about the card centre, not the node origin (r5
        // win-pulse containment): scaling 1.06 about the origin
        // pushed the matched bar ~1px outside the card plate at
        // peak. Compensating position keeps the centre fixed, and
        // the matched bar/badge insets absorb the residual growth.
        let centre = CGPoint(x: 0, y: side / 2)
        let peak: CGFloat = 1.04
        let grow = SKAction.group([
            .scale(to: peak, duration: 0.10),
            .move(to: CGPoint(x: centre.x * (1 - peak),
                              y: centre.y * (1 - peak)), duration: 0.10),
        ])
        let shrink = SKAction.group([
            .scale(to: 1.0, duration: 0.16),
            .move(to: .zero, duration: 0.16),
        ])
        let pop = SKAction.sequence([grow, shrink])
        pop.timingMode = .easeInEaseOut
        bandLayer.run(pop, withKey: "pop")
    }

    #if DEBUG
    /// DEBUG probe (scene regression): the liquid subtree for
    /// diagnosis — the band layer's children, so the regression can
    /// prove the liquid nodes exist in the tree, not just in the model.
    func debugBandLayer() -> SKNode { bandLayer }
    #endif
}

/// The player's canvas: the glass beaker, with landed bands stacked
/// bottom -> top inside its measured interior.
final class BeakerNode: BoardTubeNode {
    private let width: CGFloat
    private let height: CGFloat
    private let finish: Cosmetic
    /// Layout scale (A3.3): the meniscus height and mark sizes scale
    /// with it, floored so they never vanish on small screens.
    private let scale: CGFloat
    /// The fill target in units (the level's target count), set by the
    /// scene before render: LiquidNode draws the capacity line there.
    var capacityLineUnits: Int?
    /// The letterboxed glass sprite's frame in node coords (A2.2), and
    /// the liquid interior derived from it — the liquid never uses the
    /// whole node rect, because the rect is 0.33 × stageWidth wide
    /// while the glass is 0.80 aspect.
    private var glassFrame: CGRect = .zero
    var liquidFrame: CGRect = .zero
    private var bandLayer: SKNode!
    /// Empty-state interior tint (hidden once paint lands) and the
    /// foreground glass (ticks + highlights, drawn OVER the fill, §4.1).
    private var emptyTint: SKShapeNode!
    /// V3 §3 — first-time caption inside the empty beaker
    /// ("Tap paint to start"), shown by the scene only while the canvas
    /// is empty and the first layering lesson was never completed.
    private var captionLabel: SKLabelNode?

    /// Node-local y of the liquid surface after `units` units have
    /// landed (the interior floor when 0) — the stream and splash aim
    /// here. Unit-based: one unit is liquidFrame.height ×
    /// fillHeadroom / capacity (Dec 10 Codex+Claude pass: the liquid
    /// fills only the bottom 0.65 of the interior, so the fall keeps
    /// room at every state — the old full-interior unit made a 6/6
    /// vessel end at the rim). The column sits floorShift below the
    /// interior floor (Dec 10 color lane dip split), so the surface
    /// does too — the stream aims at the visual surface, not the
    /// registered floor.
    func liquidSurfaceY(forUnits units: Int) -> CGFloat {
        let unitH = liquidFrame.height * BatchOne.fillHeadroom / CGFloat(max(canvasCapacity, 1))
        return liquidFrame.minY - LiquidNode.floorShift(width: liquidFrame.width)
            + CGFloat(max(units, 0)) * unitH
    }

    /// Front-rim occlusion layer (Dec 10 color lane): a scene-level
    /// sprite cropped from the beaker art's front-rim band (image
    /// y 180–360 of 1402: below the back rim, through the front
    /// rim arc and wall tops), registered to the glass frame by
    /// construction. The scene places it above the stream (z 42,
    /// below the bottle and splash) so the stream passes BEHIND
    /// the beaker's front rim where it crosses it, as in the
    /// concept — the old layering drew the whole stream in front
    /// of the glass. The band's interior pixels are transparent,
    /// so only the rim arc and wall highlights occlude. Returns
    /// nil when the art is missing (procedural glass fallback).
    func makeFrontRimNode() -> SKSpriteNode? {
        guard let tex = BatchOne.beakerFrontTexture() else { return nil }
        // Unit rect, origin bottom-left: image y [0, 360] of 1632 (v9 front rim).
        let band = CGRect(x: 0, y: (1632.0 - 360.0) / 1632.0,
                          width: 1, height: 360.0 / 1632.0)
        let rim = SKSpriteNode(texture: SKTexture(rect: band, in: tex),
                               size: CGSize(width: glassFrame.width,
                                            height: glassFrame.height * band.height))
        rim.position = CGPoint(x: glassFrame.midX,
                               y: glassFrame.minY + glassFrame.height * band.midY)
        return rim
    }

    /// Shows or hides the empty-beaker caption. Created lazily so a
    /// beaker that never needs it pays nothing.
    func setCaption(_ text: String?) {
        guard let text else {
            captionLabel?.isHidden = true
            return
        }
        if captionLabel == nil {
            let label = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
            // A1.6 — the caption font scales with the layout (floored
            // at 10pt so it stays readable on the smallest screens).
            label.fontSize = max(10, 13 * scale)
            label.fontColor = UIColor(white: 1, alpha: 0.75)
            label.horizontalAlignmentMode = .center
            label.verticalAlignmentMode = .center
            label.position = CGPoint(x: 0, y: height * 0.45)
            label.zPosition = 6
            addChild(label)
            captionLabel = label
        }
        captionLabel?.text = text
        captionLabel?.isHidden = false
    }

    init(width: CGFloat, height: CGFloat, finish: Cosmetic, scale: CGFloat = 1) {
        self.width = width
        self.height = height
        self.finish = finish
        self.scale = scale
        super.init(index: -2, tubeW: width, tubeH: height)
        // A2.2 — the glass sprite is letterboxed to its true aspect
        // (delivered hero beaker, 1122×1402 = 0.80) inside the wider
        // layout box: the sprite's height is the box height (or the
        // width-implied height, whichever fits) and it is centered.
        // The liquid interior is derived from this frame, never from
        // the node rect — drawing the 0.80-aspect art into the 0.33×248
        // box would stretch it wide. On SE the glass is 198 DU wide
        // (was 240 with the old 0.40×300 box).
        let artSize = BatchOne.beakerImageSize
        let spriteH = min(height, width * artSize.height / artSize.width)
        let spriteW = spriteH * artSize.width / artSize.height
        let spriteFrame = CGRect(x: -spriteW / 2, y: (height - spriteH) / 2,
                                 width: spriteW, height: spriteH)
        glassFrame = spriteFrame
        let interior = BatchOne.beakerInteriorRect()
        liquidFrame = CGRect(x: spriteFrame.minX + interior.minX * spriteW,
                             y: spriteFrame.minY + interior.minY * spriteH,
                             width: interior.width * spriteW,
                             height: interior.height * spriteH)
        if let tex = BatchOne.beakerTexture() {
            let beaker = SKSpriteNode(texture: tex, size: spriteFrame.size)
            beaker.position = CGPoint(x: 0, y: height / 2)
            beaker.zPosition = 0
            addChild(beaker)
        } else {
            let glass = SKShapeNode(rect: CGRect(x: -width / 2, y: 0, width: width, height: height),
                                    cornerRadius: width * 0.28)
            glass.fillColor = UIColor(white: 1, alpha: 0.08)
            glass.strokeColor = UIColor(white: 1, alpha: 0.55)
            glass.lineWidth = 6
            glass.zPosition = 0
            addChild(glass)
        }
        // Empty glass reads as glass, not as a missing render: a faint
        // lavender interior tint, visible only while the beaker is empty.
        let tintRect = liquidFrame.insetBy(dx: 4, dy: 4)
        let tint = SKShapeNode(rect: tintRect, cornerRadius: tintRect.width * 0.22)
        tint.fillColor = UIColor(hex: 0xB6E8FF).withAlphaComponent(0.06)
        tint.strokeColor = .clear
        tint.zPosition = 0.5
        addChild(tint)
        emptyTint = tint
        // Foreground glass (z 5, above the fill, so reflections overlay
        // the paint, §4.1): the curved glass floor and a warm bottom
        // reflection — both mapped to the letterboxed glass frame.
        // A2.3: the six procedural ticks and the left highlight + glint
        // are GONE — the asset already bakes its own ticks and left
        // highlight, and the procedural copies sat offset from them as
        // a double column. The procedural RIGHT highlight is gone too
        // (Dec 10 Codex+Claude pass): the asset bakes its own right
        // frosted wall + rainbow rim highlight, and the procedural
        // rect doubled it into the strong vertical edge at ≈x730 in
        // the captures. The baked wall highlight itself remains — it
        // is the glass rim in the art, not removable in code. The
        // three glass layers are: the rear glass (the Batch 1 beaker
        // texture, z 0), the liquid (z 1), and this foreground glass
        // (z 5).
        let glassLayer = SKNode()
        glassLayer.zPosition = 5
        if let frontTex = BatchOne.beakerFrontTexture() {
            let front = SKSpriteNode(texture: frontTex, size: spriteFrame.size)
            front.position = CGPoint(x: 0, y: height / 2)
            front.zPosition = 1
            glassLayer.addChild(front)
        }
        // Curved glass floor: the front edge of the beaker's base, a
        // shallow arc across the bottom interior (upper-left light, so
        // the arc reads as glass, not as a band boundary).
        let floor = SKShapeNode(ellipseOf: CGSize(width: spriteFrame.width * 0.62,
                                                  height: spriteFrame.height * 0.09))
        floor.position = CGPoint(x: 0, y: spriteFrame.minY + spriteFrame.height * 0.055)
        floor.fillColor = .clear
        floor.strokeColor = UIColor(white: 1, alpha: 0.15)
        floor.lineWidth = 2
        glassLayer.addChild(floor)
        // Warm bottom reflection: the studio's warm light pooling at
        // the base of the glass.
        let warm = SKShapeNode(ellipseOf: CGSize(width: spriteFrame.width * 0.5,
                                                 height: spriteFrame.height * 0.05))
        warm.position = CGPoint(x: 0, y: spriteFrame.minY + spriteFrame.height * 0.05)
        warm.fillColor = UIColor(hex: 0xFFD9A0).withAlphaComponent(0.08)
        warm.strokeColor = .clear
        glassLayer.addChild(warm)
        addChild(glassLayer)
        bandLayer = SKNode()
        // The liquid is clipped to the glass's real interior shape
        // (locked concept): the vessel tapers — the column is ~10%
        // narrower at the top than at the floor (LiquidNode
        // .taperFraction per side) — and the floor is an arc the
        // bottom band hugs, dipping `dip` at the center
        // (LiquidNode.floorDipFraction). The mask's top edge follows
        // the same meniscus arc (rising `rise` at the walls,
        // LiquidNode.meniscusRiseFraction) so a full beaker's surface
        // is never clipped flat. Every band (column + landing) passes
        // through this crop, so the taper and floor hold for the whole
        // stack, in the main stage and wherever BeakerNode is used.
        // The magnitudes are the Dec 10 magnitude pass: the old 6%
        // taper / 3% dip / 2% rise measured invisible at normal size.
        // The sides are quad curves, not straight lines: the control
        // sits at 0.75×topInset, so the inset at mid-height is
        // 0.625×topInset (a straight side gives 0.5×). A linear side
        // tapers the visible column only ~3% at half-fill — the
        // concept's bands taper ~6% — while the full-fill taper stays
        // 10% total, so the top corners never pull further from the
        // glass than the linear mask already did. The Mix Lab clip
        // keeps straight sides: it already measures ~6.6% at its
        // fill, so both stages read the same visible taper.
        let maskPath = CGMutablePath()
        let f = liquidFrame
        let topInset = f.width * LiquidNode.taperFraction
        let dip = f.width * LiquidNode.floorDipFraction
        let rise = max(5 * scale, f.width * LiquidNode.meniscusRiseFraction)
        maskPath.move(to: CGPoint(x: f.minX, y: f.minY))
        maskPath.addQuadCurve(to: CGPoint(x: f.maxX, y: f.minY),
                              control: CGPoint(x: f.midX, y: f.minY - 2 * dip))
        maskPath.addQuadCurve(to: CGPoint(x: f.maxX - topInset, y: f.maxY + rise),
                              control: CGPoint(x: f.maxX - topInset * 0.75, y: f.midY))
        maskPath.addQuadCurve(to: CGPoint(x: f.minX + topInset, y: f.maxY + rise),
                              control: CGPoint(x: f.midX, y: f.maxY - rise))
        maskPath.addQuadCurve(to: CGPoint(x: f.minX, y: f.minY),
                              control: CGPoint(x: f.minX + topInset * 0.75, y: f.midY))
        maskPath.closeSubpath()
        let crop = SKCropNode()
        if let maskTex = BatchOne.beakerMaskTexture() {
            // v9 interior mask, registered to the glass frame: bands
            // clip to the real cavity, not the procedural taper path.
            let maskSprite = SKSpriteNode(texture: maskTex, size: spriteFrame.size)
            maskSprite.position = CGPoint(x: 0, y: height / 2)
            crop.maskNode = maskSprite
        } else {
            let mask = SKShapeNode(path: maskPath)
            mask.fillColor = .white
            mask.strokeColor = .clear
            crop.maskNode = mask
        }
        crop.zPosition = 1
        crop.addChild(bandLayer)
        addChild(crop)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Contiguous liquid volumes (V2 spec §4.2): one fill per
    /// contiguous colour run inside the letterboxed interior, a single
    /// free top meniscus, one shared gloss stripe, and the capacity
    /// line at the fill target (set by the scene in capacityLineUnits).
    /// The column frame is the interior shortened to the fill
    /// headroom (Dec 10 Codex+Claude pass): the liquid fills only the
    /// bottom 0.65 of the interior, so the fall keeps room at every
    /// state. The mask still uses the full liquidFrame — the shorter
    /// column sits inside it, and the floor dip still shapes the
    /// bottom edge.
    override func render(_ bands: [Int], palette: [GameColor]) {
        bandLayer.removeAllChildren()
        emptyTint.isHidden = !bands.isEmpty
        let columnFrame = CGRect(x: liquidFrame.minX, y: liquidFrame.minY,
                                 width: liquidFrame.width,
                                 height: liquidFrame.height * BatchOne.fillHeadroom)
        bandLayer.addChild(LiquidNode.column(frame: columnFrame, capacity: canvasCapacity,
                                             bands: bands, palette: palette,
                                             finishID: finish.id,
                                             capacityLineUnits: capacityLineUnits,
                                             scale: scale))
    }

    /// Land one band with a growth animation: the liquid rises from a thin
    /// layer to its full height, with a meniscus at the surface and a soft
    /// overshoot wobble as it settles. The caller renders the lower bands
    /// first (render with the new band dropped), so this only adds the top.
    /// The band is one run-length unit (V2 §4.2), not the delivered pill
    /// texture: it grows from the floor of its unit, the meniscus rides
    /// on it as a child, and the old top's meniscus is dropped (its
    /// surface is now an internal boundary) with a bright arc seam in its
    /// place — but only when the new color differs from the one below:
    /// two units of the same color merge into one run with no seam.
    /// Returns the landing node so the smoke freeze can snap its
    /// growth to an exact fraction (deterministic captures).
    @discardableResult
    func landBand(colorId: Int, palette: [GameColor], bandIndex: Int, duration: TimeInterval,
                  previousColorID: Int? = nil) -> SKNode {
        let unitH = liquidFrame.height * BatchOne.fillHeadroom / CGFloat(max(canvasCapacity, 1))
        // Same floor shift as the settled column (dip split): the
        // landing band's base sits at floor − dip/2 + bandIndex
        // units, so it settles exactly where render() will draw it
        // and the bottom band's center height is one unit.
        let frame = CGRect(x: liquidFrame.minX,
                           y: liquidFrame.minY
                               - LiquidNode.floorShift(width: liquidFrame.width)
                               + CGFloat(bandIndex) * unitH,
                           width: liquidFrame.width, height: unitH)
        // The previous top band's meniscus is now an internal boundary:
        // remove it (recursively — the meniscus rides inside its band)
        // and draw the bright arc seam in its place (not under the first
        // band: there is no boundary below it; not when the colors
        // match: same-color units merge into one run). The arc follows
        // the meniscus curve — bright edge, not the old dark flat
        // hairline that made the stack read as rectangles.
        bandLayer.enumerateChildNodes(withName: "//meniscus") { node, _ in node.removeFromParent() }
        if bandIndex > 0, previousColorID != colorId {
            let seamRise = max(2 * scale, frame.width * 0.02)
            let seamPath = CGMutablePath()
            seamPath.move(to: CGPoint(x: frame.minX, y: frame.minY + seamRise))
            seamPath.addQuadCurve(to: CGPoint(x: frame.maxX, y: frame.minY + seamRise),
                                  control: CGPoint(x: frame.minX + frame.width / 2,
                                                   y: frame.minY - seamRise))
            let seam = SKShapeNode(path: seamPath)
            seam.fillColor = .clear
            seam.strokeColor = UIColor(white: 1, alpha: 0.28)
            seam.lineWidth = max(1.5 * scale, 1.5)
            seam.zPosition = 2
            bandLayer.addChild(seam)
        }
        let band = LiquidNode.runNode(frame: frame, colorID: colorId, palette: palette,
                                      finishID: finish.id, isTop: true, scale: scale)
        band.yScale = 0.15
        bandLayer.addChild(band)
        let grow = SKAction.sequence([
            .scaleY(to: 1.08, duration: duration * 0.7),
            .scaleY(to: 1.0, duration: duration * 0.3),
        ])
        grow.timingMode = .easeOut
        band.run(grow)
        return band
    }

    override func popTop() {
        bandLayer.removeAction(forKey: "pop")
        bandLayer.setScale(1.0)
        bandLayer.position = .zero
        // Scale about the card centre, not the node origin (r5
        // win-pulse containment): scaling 1.06 about the origin
        // pushed the matched bar ~1px outside the card plate at
        // peak. Compensating position keeps the centre fixed, and
        // the matched bar/badge insets absorb the residual growth.
        let centre = CGPoint(x: 0, y: height / 2)
        let peak: CGFloat = 1.04
        let grow = SKAction.group([
            .scale(to: peak, duration: 0.10),
            .move(to: CGPoint(x: centre.x * (1 - peak),
                              y: centre.y * (1 - peak)), duration: 0.10),
        ])
        let shrink = SKAction.group([
            .scale(to: 1.0, duration: 0.16),
            .move(to: .zero, duration: 0.16),
        ])
        let pop = SKAction.sequence([grow, shrink])
        pop.timingMode = .easeInEaseOut
        bandLayer.run(pop, withKey: "pop")
    }

    #if DEBUG
    /// DEBUG probe (scene regression): the liquid subtree for
    /// diagnosis — the band layer's children, so the regression can
    /// prove the liquid nodes exist in the tree, not just in the model.
    func debugBandLayer() -> SKNode { bandLayer }
    /// DEBUG probe: whether the empty-glass tint is hidden (it must be
    /// once any band has landed — if it is visible after a pour, the
    /// beaker was last rendered empty).
    func debugEmptyTintHidden() -> Bool { emptyTint.isHidden }
    /// DEBUG probe: the liquid interior frame in node coords.
    func debugLiquidFrame() -> CGRect { liquidFrame }
    #endif
}

/// One fat corked supply bottle, full of paint (the supply is
/// bottomless). The bottle art is 2:3 portrait and stands on the glass
/// shelf; a number pill below the bottle names the color (color id + 1)
/// in color-ID accessibility mode only.
final class SupplyTubeNode: BoardTubeNode {
    private let imageSize: CGFloat
    private let colorId: Int
    private var glowNode: SKSpriteNode!

    /// - Parameters:
    ///   - imageSize: the tile width; the bottle image is 2:3
    ///     portrait and fills the tile height at true aspect.
    ///   - pillH: the number pill's height below the image.
    ///   - scale: the layout scale (A1.6) — the pill rect and its font
    ///     scale with it, floored at a readable 9pt, so the pill stays
    ///     proportional to the tile instead of a fixed 22pt on every
    ///     screen size.
    init(index: Int, colorId: Int, imageSize: CGFloat, pillH: CGFloat = 14,
         finish: Cosmetic = Cosmetics.finishes[0], scale: CGFloat = 1) {
        self.imageSize = imageSize
        self.colorId = colorId
        super.init(index: index, tubeW: imageSize, tubeH: imageSize + pillH)
        let color = Palette.color(id: colorId)

        // The pill is built once; toggling the setting rebuilds the
        // board on the next level / resize. In default mode there is NO
        // pill: the bottle's own color is the identity (the 22pt pill
        // read as a poker chip on the shelf), and ∞ moves to a small
        // corner glyph on the bottle. In color-ID accessibility mode
        // the pill stays: white, numeral + ∞.
        let colorIDsOn = ProgressStore.shared.colorIDsEnabled
        // The bottle stands ON the shelf: its base (or the pill, in
        // accessibility mode) is at the tile bottom. The delivered
        // bottles are fat corked jars, 2:3 portrait — displayed at true
        // aspect, filling the tile height (70 in default mode, 56 above
        // the pill), never squashed square.
        let imgY: CGFloat = colorIDsOn ? pillH : 0
        let imgH = imageSize + pillH - imgY
        let imgW = imgH * 2 / 3

        glowNode = SKSpriteNode(texture: NodeTextures.glow, color: .white,
                                size: CGSize(width: imgW * 2.2, height: imgH * 1.6))
        glowNode.colorBlendFactor = 1
        glowNode.alpha = 0
        glowNode.position = CGPoint(x: 0, y: imgY + imgH / 2)
        glowNode.zPosition = -1
        addChild(glowNode)

        // A2.6 — a small contact shadow under each vial, scaled by the
        // image size, so the rack reads as sitting on a surface instead
        // of floating. Behind the tube (z −0.5), just below the image.
        let vialShadow = SKShapeNode(ellipseOf: CGSize(width: imgW * 0.9,
                                                       height: max(4, imgW * 0.12)))
        vialShadow.position = CGPoint(x: 0, y: imgY - 4)
        vialShadow.fillColor = UIColor(white: 0, alpha: 0.25)
        vialShadow.strokeColor = .clear
        vialShadow.zPosition = -0.5
        addChild(vialShadow)

        if let tex = BatchOne.supplyTexture(for: colorId) {
            let tube = SKSpriteNode(texture: tex, size: CGSize(width: imgW, height: imgH))
            // Base-anchor the OPAQUE bottle, not the canvas: the
            // art carries a per-file transparent margin under the
            // base (221–281px of 1536), so bottom-anchoring the
            // sprite floated each bottle a different 16–34px above
            // its shelf (r4 D3). Offset down by the measured gap
            // so the base sits on the shelf/shadow plane.
            let baseGap = CGFloat(BatchOne.supplyBaseGapFraction(for: colorId)) * imgH
            tube.position = CGPoint(x: 0, y: imgY + imgH / 2 - baseGap)
            tube.zPosition = 0
            addChild(tube)
        } else {
            let tube = SKShapeNode(rect: CGRect(x: -imgW / 2 + 6, y: imgY + 6,
                                                width: imgW - 12, height: imgH - 12),
                                   cornerRadius: 8)
            tube.fillColor = color.skColor
            tube.strokeColor = .clear
            tube.zPosition = 0
            addChild(tube)
        }
        if colorIDsOn {
            let pillW = 22 * scale
            let pill = SKShapeNode(rect: CGRect(x: -pillW / 2, y: 0, width: pillW, height: pillH),
                                   cornerRadius: pillH / 2)
            pill.fillColor = UIColor(white: 1, alpha: 0.92)
            pill.strokeColor = .clear
            pill.zPosition = 2
            addChild(pill)
            let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
            mark.text = "\(colorId + 1)∞"
            mark.fontSize = max(9, 9 * scale)
            mark.fontColor = .black
            mark.verticalAlignmentMode = .center
            mark.position = CGPoint(x: 0, y: pillH / 2)
            mark.zPosition = 3
            addChild(mark)
        } else {
            // Small ∞ corner glyph on the bottle: unlimited supply,
            // no chip. (V3 §3: a color ID is never a quantity.)
            let inf = SKLabelNode(fontNamed: "AvenirNext-Bold")
            inf.text = "∞"
            inf.fontSize = max(9, 9 * scale)
            inf.fontColor = UIColor(white: 1, alpha: 0.9)
            inf.verticalAlignmentMode = .center
            inf.horizontalAlignmentMode = .right
            inf.position = CGPoint(x: imgW / 2 - 4, y: imgY + 8)
            inf.zPosition = 3
            addChild(inf)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// The "in use" ghost (§2.1): while this supply is pouring, its slot
    /// stays occupied — dimmed with a dashed outline — so it reads as an
    /// intentional ghost, never a broken empty slot.
    private var ghostNode: SKShapeNode?

    func setGhost(_ ghost: Bool) {
        alpha = ghost ? 0.35 : 1.0
        if ghost {
            if ghostNode == nil {
                // Exact tile bounds (Dec 10 Codex+Claude pass): the
                // old rect expanded 4 DU beyond the tile on every
                // side, so its top (design y171) collided with the
                // "PAINT SUPPLY" heading (bottom ~y172).
                let rect = CGRect(x: -imageSize / 2, y: 0,
                                  width: imageSize, height: tubeH)
                let base = CGPath(rect: rect, transform: nil)
                let dashed = base.copy(dashingWithPhase: 0, lengths: [6, 5]) ?? base
                let outline = SKShapeNode(path: dashed)
                outline.fillColor = .clear
                outline.strokeColor = UIColor(white: 1, alpha: 0.6)
                outline.lineWidth = 2
                outline.zPosition = 4
                ghostNode = outline
                addChild(outline)
            }
            ghostNode?.isHidden = false
        } else {
            ghostNode?.isHidden = true
        }
    }

    /// The supply is bottomless and always full: nothing to redraw.
    override func render(_ bands: [Int], palette: [GameColor]) {}

    override func flash(duration: TimeInterval = 1.4) {
        removeAction(forKey: "flash")
        let pulse = SKAction.sequence([
            .group([
                .scale(to: 1.12, duration: 0.22),
                .fadeAlpha(to: 0.7, duration: 0.22),
            ]),
            .group([
                .scale(to: 1.0, duration: 0.28),
                .fadeAlpha(to: 0.0, duration: 0.28),
            ]),
        ])
        pulse.timingMode = .easeInEaseOut
        glowNode.run(.repeat(pulse, count: Int(duration / 0.5)), withKey: "flash")
    }
}

// MARK: - Shared helpers

/// Luminance + mark helpers shared by the liquid nodes. The per-band
/// drawing itself moved to LiquidNode (one fill per contiguous colour
/// run); the old `addBand` / `addColumnGloss` are deleted with it.
enum BatchOneNodes {
    /// Black or white number text, by the band color's luminance
    /// (the same threshold TubeNode uses).
    static func luminanceTextColor(for color: GameColor) -> UIColor {
        let channels = [16, 8, 0].map { shift -> Double in
            let value = Double((color.hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        return luminance > 0.179 ? .black : .white
    }
}
