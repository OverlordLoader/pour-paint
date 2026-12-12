import SpriteKit
import UIKit

/// Contiguous liquid volumes (V2 spec §4.2, Claude review A2.1/B.1):
/// one rectangular fill per contiguous colour run, square sides, a
/// single meniscus ellipse on the top run only, one shared gloss
/// overlay. The old per-band pill image (`band-glossy-*.png`) is
/// retired from the beaker path — it stays only for MiniPaintTube
/// thumbnails, where a pill reads fine.
///
/// The column is UNIT-BASED: `frame` is the liquid column's frame in
/// the parent node's coords, `capacity` is the units that fill it, and
/// each band is one unit tall. Runs merge adjacent equal colors, so two
/// units of the same color poured in a row read as one taller volume
/// with no seam — the honest liquid behavior, and the same model the
/// run-length canvas (D6) renders. The capacity line marks the fill
/// target (`target.count` units) when it sits below full.
enum LiquidNode {
    /// Magnitude constants, shared by the SpriteKit column/mask and
    /// the Mix Lab SwiftUI shapes so both stages match.
    ///
    /// Meniscus rise 5% of width (Dec 10 color lane; was 9%): the
    /// old cap rose 22px in the capture — taller than a whole band
    /// (20.6px) — and was filled near-white, so the top of the
    /// stack read as a white lens. 5% is ~12px at main-stage scale:
    /// the surface curve still reads, the cap no longer dominates.
    /// Taper 5% per side (10% total), unchanged.
    ///
    /// Floor dip 6% of width (Dec 10 color lane; was 17%): the dip
    /// is SPLIT from the unit height now. The old model extended
    /// the bottom run the full dip below the interior floor, so the
    /// bottom band measured 62.8px at center against 20.6px units —
    /// 3× its neighbours, a code choice, not the beaker. Now the
    /// whole column shifts down by dip/2 and the bottom run's flat
    /// base sits at floor − dip/2: the mask arc shapes the bottom
    /// edge near the walls, the center height of the bottom band is
    /// exactly one unit, and every seam stays one unit apart. The
    /// surface sits dip/2 (~7px) lower; liquidSurfaceY accounts for
    /// it so the stream still aims at the visual surface.
    static let meniscusRiseFraction: CGFloat = 0.05
    static let taperFraction: CGFloat = 0.05
    static let floorDipFraction: CGFloat = 0.06

    /// How far the column shifts down so the floor arc eats into
    /// the bottom unit instead of adding height below it (dip/2).
    static func floorShift(width: CGFloat) -> CGFloat {
        width * floorDipFraction / 2
    }

    /// Collapse adjacent equal colors into runs: [(colorID, units)].
    /// The empty canvas has no runs; a single unit is a run of one.
    static func runs(for bands: [Int]) -> [PaintCanvasRun] {
        canvasRuns(for: bands)
    }

    /// Build a whole static column: run rects + seams + meniscus +
    /// gloss + optional capacity line + marks. `matchedPrefix` draws a
    /// gold check on each of the first that many unit rows (the target
    /// card's comparison, A4a); 0 draws none.
    static func column(frame: CGRect, capacity: Int, bands: [Int],
                       palette: [GameColor], finishID: String,
                       capacityLineUnits: Int? = nil, matchedPrefix: Int = 0,
                       scale: CGFloat = 1) -> SKNode {
        let node = SKNode()
        let unitH = frame.height / CGFloat(max(capacity, 1))
        // Floor-dip split (Dec 10 color lane): the column shifts
        // down by dip/2 so the bottom band's center height is one
        // unit, not unit + dip. Every run, seam, gloss, capacity
        // line and check below uses this shifted floor.
        let floorY = frame.minY - floorShift(width: frame.width)
        let runList = runs(for: bands)
        var startUnits = 0
        for (index, run) in runList.enumerated() {
            let isTop = index == runList.count - 1
            let runFrame = CGRect(x: frame.minX,
                                  y: floorY + CGFloat(startUnits) * unitH,
                                  width: frame.width,
                                  height: CGFloat(run.units) * unitH)
            node.addChild(runNode(frame: runFrame, colorID: run.colorID,
                                  palette: palette, finishID: finishID,
                                  isTop: isTop, scale: scale))
            if !isTop {
                // Internal boundary between different colors: a BRIGHT
                // arc following the meniscus curve (rising ~2% of the
                // width at the walls, dipping at the center), not a
                // dark flat hairline — the concept's boundaries follow
                // the cylinder's ellipse with a bright edge, and the
                // old black hairline is what made the stack read as
                // separate rectangles.
                let seamRise = max(2 * scale, runFrame.width * 0.02)
                let seamPath = CGMutablePath()
                seamPath.move(to: CGPoint(x: runFrame.minX, y: runFrame.maxY + seamRise))
                seamPath.addQuadCurve(to: CGPoint(x: runFrame.maxX, y: runFrame.maxY + seamRise),
                                      control: CGPoint(x: runFrame.minX + runFrame.width / 2,
                                                       y: runFrame.maxY - seamRise))
                let seam = SKShapeNode(path: seamPath)
                seam.fillColor = .clear
                seam.strokeColor = UIColor(white: 1, alpha: 0.28)
                seam.lineWidth = max(1.5 * scale, 1.5)
                seam.zPosition = 2
                node.addChild(seam)
            }
            startUnits += run.units
        }
        // No shared gloss stripe (Dec 11 material code lane): gloss
        // is baked into each band's PaintMaterial texture, the way
        // the concept lights each band separately. The old column
        // stripe over flat bodies was half of why the stack read as
        // flat stripes with a white rectangle through them.
        // Capacity line: the fill target, when it sits below full.
        if let line = capacityLineUnits, line > 0, line < capacity {
            let y = floorY + CGFloat(line) * unitH
            let mark = SKShapeNode(rect: CGRect(x: frame.minX, y: y - 1,
                                                width: frame.width, height: 2))
            mark.fillColor = UIColor(hex: 0xFFD60A).withAlphaComponent(0.6)
            mark.strokeColor = .clear
            mark.zPosition = 2
            node.addChild(mark)
        }
        // Match state, one per matched unit row (A4a): a gold edge
        // bar at the row's left edge plus the check. The Dec 10
        // Codex+Claude pass painted an 18% gold WASH over the whole
        // matched row; that veiled the pigment (−22–26% relative
        // saturation on cool colors, hue shifted) on exactly the
        // bands the player got right. Matched state must not change
        // band color (Dec 10 color lane): the indicator lives at
        // the edge and in the glyph, never as a film over the paint.
        for j in 0..<min(matchedPrefix, bands.count) {
            let bar = SKShapeNode(rect: CGRect(x: frame.minX,
                                               y: floorY + CGFloat(j) * unitH,
                                               width: max(3 * scale, 3), height: unitH))
            bar.fillColor = UIColor(hex: 0xFFD60A)
            bar.strokeColor = .clear
            bar.zPosition = 2
            node.addChild(bar)
            let check = SKLabelNode(fontNamed: "AvenirNext-Bold")
            check.text = "✓"
            check.fontSize = min(14 * scale, unitH * 0.6)
            check.fontColor = UIColor(hex: 0xFFD60A)
            check.verticalAlignmentMode = .center
            check.horizontalAlignmentMode = .left
            check.position = CGPoint(x: frame.minX + 6 * scale,
                                     y: floorY + (CGFloat(j) + 0.5) * unitH)
            check.zPosition = 3
            node.addChild(check)
        }
        return node
    }

    /// One run's node (also the landing-animation piece): the rect, its
    /// meniscus when top, its marks and finish effects. Positioned at
    /// `frame`'s bottom-left, so a yScale animation grows it from the
    /// floor and the meniscus rides with it.
    static func runNode(frame: CGRect, colorID: Int, palette: [GameColor],
                        finishID: String, isTop: Bool, scale: CGFloat) -> SKNode {
        let node = SKNode()
        node.position = CGPoint(x: frame.minX, y: frame.minY)
        let color = palette[colorID % palette.count]
        let w = frame.width
        let h = frame.height
        if finishID == "finish-neon" {
            let glow = SKSpriteNode(texture: NodeTextures.softCircle, color: color.skColor,
                                    size: CGSize(width: w * 1.15, height: h * 2.2))
            glow.colorBlendFactor = 1
            glow.alpha = 0.45
            glow.position = CGPoint(x: w / 2, y: h / 2)
            glow.zPosition = 0
            node.addChild(glow)
        }
        // Wet-paint material (Dec 11 material code lane): the run
        // is one sprite with the PaintMaterial field texture —
        // vertical value ramp, horizontal cylinder, gloss column,
        // chromatic drift. The flat-body texture it replaces had
        // gradient stops 0.14/0.80 both at the body, so half of
        // every band was one RGB value (r3 reviews). The sprite is
        // centered in the run rect so the landing animation's yScale
        // grows it from the floor, and the meniscus rides with it as
        // a child.
        let band = SKSpriteNode(texture: NodeTextures.liquidBody(body: color.skColor,
                                                                 shadow: color.shadowSK),
                                size: CGSize(width: w, height: h))
        band.position = CGPoint(x: w / 2, y: h / 2)
        band.zPosition = 1
        if finishID == "finish-matte" { band.alpha = 0.92 }
        node.addChild(band)
        // Per-band gloss plate (Dec 11 beaker v9 lane): a soft
        // colour-independent highlight plate sized to THIS run's
        // height (1-6 units, any colour/order), so each band
        // catches light separately like the concept instead of one
        // column stripe. White at low alpha; pigment hue untouched.
        let gloss = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                 size: CGSize(width: w * 0.34, height: h * 0.92))
        gloss.colorBlendFactor = 1
        gloss.alpha = finishID == "finish-matte" ? 0 : 0.08
        gloss.position = CGPoint(x: w * 0.20, y: h / 2)
        gloss.zPosition = 2
        node.addChild(gloss)
        if finishID == "finish-glitter" {
            for (dx, dy) in [(-0.22, 0.3), (0.18, 0.55), (0.0, 0.75)] as [(CGFloat, CGFloat)] {
                let dot = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                       size: CGSize(width: 5, height: 5))
                dot.colorBlendFactor = 1
                dot.position = CGPoint(x: w * (0.5 + dx), y: h * dy)
                dot.zPosition = 2
                node.addChild(dot)
            }
        }
        if isTop {
            // The top surface curves UP where the liquid meets the
            // glass (locked concept): a shallow lens cap on the run,
            // rising `rise` at the walls and flat at the center, in
            // the run's own SURFACE color — brighter than the body
            // but still pigmented (GameColor.surfaceSK). The old cap
            // was lightSK (+0.38/channel: near-white for Mint) over a
            // 22px rise, so the stack wore a white lens taller than
            // a band; the concept's surface is a bright teal ellipse
            // (Dec 10 color lane). Rise is 5% of width
            // (LiquidNode.meniscusRiseFraction).
            let rise = max(5 * scale, w * meniscusRiseFraction)
            let capPath = CGMutablePath()
            capPath.move(to: CGPoint(x: 0, y: h))
            capPath.addLine(to: CGPoint(x: 0, y: h + rise))
            capPath.addQuadCurve(to: CGPoint(x: w, y: h + rise),
                                 control: CGPoint(x: w / 2, y: h - rise))
            capPath.addLine(to: CGPoint(x: w, y: h))
            capPath.closeSubpath()
            let cap = SKShapeNode(path: capPath)
            cap.name = "meniscus"
            cap.fillColor = color.surfaceSK
            cap.strokeColor = .clear
            cap.zPosition = 2
            node.addChild(cap)
            let arcPath = CGMutablePath()
            arcPath.move(to: CGPoint(x: 0, y: h + rise))
            arcPath.addQuadCurve(to: CGPoint(x: w, y: h + rise),
                                 control: CGPoint(x: w / 2, y: h - rise))
            let meniscus = SKShapeNode(path: arcPath)
            meniscus.name = "meniscus"
            meniscus.fillColor = .clear
            meniscus.strokeColor = UIColor(white: 1, alpha: 0.35)
            meniscus.lineWidth = max(2.5 * scale, 2.5)
            meniscus.zPosition = 3
            node.addChild(meniscus)
        }
        // Color marks: numerals ONLY in color-ID accessibility mode.
        // In default mode the paint is clean — no symbol pasted on the
        // liquid (the mock has none). The accessibility mode stays fully
        // intact.
        if ProgressStore.shared.colorIDsEnabled {
            let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
            mark.text = String(colorID + 1)
            mark.fontSize = min(14 * scale, h * 0.6)
            mark.fontColor = BatchOneNodes.luminanceTextColor(for: color)
            mark.position = CGPoint(x: w / 2, y: h / 2)
            mark.verticalAlignmentMode = .center
            mark.horizontalAlignmentMode = .center
            mark.zPosition = 3
            node.addChild(mark)
        }
        return node
    }
}
