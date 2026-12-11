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
    /// Magnitude constants (locked concept, Dec 10 magnitude pass +
    /// Codex+Claude coordinated geometry): the settled liquid must
    /// READ at normal size. Measured on the rework captures (liquid
    /// ~327px wide in a 1334px frame): the old meniscus (~2% of
    /// width, ~4px) and taper (6% total) were invisible, and the
    /// floor arc (3%) did not read. These fractions are shared by the
    /// SpriteKit column/mask and the Mix Lab SwiftUI shapes so both
    /// stages match: meniscus rise ~9% of width (~29px at main-stage
    /// scale), taper 5% per side (10% total). The floor dip is 17%
    /// of width (Dec 10 Codex+Claude pass): the delivered beaker's
    /// interior floor (image y1075) sits 34–43 display px above the
    /// drawn floor's front edge (y1235–1260) — the old 7% dip left
    /// the bottom band floating on a straight line above the curved
    /// glass base. 17% of the new liquid width (~165 DU) is ~28 DU,
    /// landing the bottom edge on the floor arc. The glass art is
    /// straight-sided (measured: 964px wide from y360 to y1200), so
    /// the taper is deliberately stronger than the glass — the
    /// concept's glass tapers and the build's does not; the taper is
    /// the liquid's shape, and the top-corner gap it opens against
    /// the straight glass is the known cost, watched in the captures.
    static let meniscusRiseFraction: CGFloat = 0.09
    static let taperFraction: CGFloat = 0.05
    static let floorDipFraction: CGFloat = 0.17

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
        let runList = runs(for: bands)
        var startUnits = 0
        for (index, run) in runList.enumerated() {
            let isTop = index == runList.count - 1
            var runFrame = CGRect(x: frame.minX,
                                  y: frame.minY + CGFloat(startUnits) * unitH,
                                  width: frame.width,
                                  height: CGFloat(run.units) * unitH)
            if index == 0 {
                // Floor hug (locked concept): the bottom run extends
                // `floorDipFraction` of the width BELOW the interior
                // floor, so the mask (BatchOneNodes) shapes its bottom
                // edge into the glass floor's arc instead of a flat
                // line floating above it. The column's top, seams and
                // capacity line are untouched — only the bottom edge
                // curves.
                let dip = frame.width * floorDipFraction
                runFrame = CGRect(x: runFrame.minX, y: runFrame.minY - dip,
                                  width: runFrame.width, height: runFrame.height + dip)
            }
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
                seam.strokeColor = UIColor(white: 1, alpha: 0.4)
                seam.lineWidth = max(1.5 * scale, 1.5)
                seam.zPosition = 2
                node.addChild(seam)
            }
            startUnits += run.units
        }
        // One shared gloss stripe over the whole column (upper-left
        // light): the gloss lives on the column, not per band, so the
        // stack reads as one glossy volume. Alpha 0.35, 0.14 of the
        // width — the old 0.22 / 0.10 stripe did not read against the
        // saturated bands at normal size.
        if !bands.isEmpty {
            let fillH = CGFloat(bands.count) * unitH
            let stripe = SKSpriteNode(
                texture: NodeTextures.verticalGradient(
                    top: UIColor(white: 1, alpha: 0.35),
                    bottom: UIColor(white: 1, alpha: 0.0), height: 64),
                size: CGSize(width: frame.width * 0.14, height: fillH))
            stripe.position = CGPoint(x: frame.minX + frame.width * 0.21,
                                      y: frame.minY + fillH / 2)
            stripe.zPosition = 2
            node.addChild(stripe)
        }
        // Capacity line: the fill target, when it sits below full.
        if let line = capacityLineUnits, line > 0, line < capacity {
            let y = frame.minY + CGFloat(line) * unitH
            let mark = SKShapeNode(rect: CGRect(x: frame.minX, y: y - 1,
                                                width: frame.width, height: 2))
            mark.fillColor = UIColor(hex: 0xFFD60A).withAlphaComponent(0.6)
            mark.strokeColor = .clear
            mark.zPosition = 2
            node.addChild(mark)
        }
        // Match checks, one per matched unit row (A4a), plus a
        // row-wide match wash (Dec 10 Codex+Claude pass): a matched
        // unit row reads as a gold wash across its full width, not
        // just a 14pt glyph — the check mark stays, the wash makes
        // the match readable at a glance.
        for j in 0..<min(matchedPrefix, bands.count) {
            let wash = SKShapeNode(rect: CGRect(x: frame.minX,
                                                y: frame.minY + CGFloat(j) * unitH,
                                                width: frame.width, height: unitH))
            wash.fillColor = UIColor(hex: 0xFFD60A).withAlphaComponent(0.18)
            wash.strokeColor = .clear
            wash.zPosition = 2
            node.addChild(wash)
        }
        for j in 0..<min(matchedPrefix, bands.count) {
            let check = SKLabelNode(fontNamed: "AvenirNext-Bold")
            check.text = "✓"
            check.fontSize = min(14 * scale, unitH * 0.6)
            check.fontColor = UIColor(hex: 0xFFD60A)
            check.verticalAlignmentMode = .center
            check.horizontalAlignmentMode = .left
            check.position = CGPoint(x: frame.minX + 6 * scale,
                                     y: frame.minY + (CGFloat(j) + 0.5) * unitH)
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
        // Wet-paint material (V2 spec §4.2): the run is one sprite
        // with the flat-body texture — horizontal cylinder shading
        // only, NO vertical ramp. The old liquidFill's 3-stop vertical
        // ramp lit every run separately, so the stack read as
        // separate pills; the column is lit ONCE by the shared gloss
        // stripe above, and each run is a flat body. The sprite is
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
            // the run's own light color — then a bright meniscus arc
            // stroked along the same curve. The old flat white ellipse
            // sat on a flat top and read as a sticker; the surface
            // itself must curve. `rise` is ~9% of the run width
            // (LiquidNode.meniscusRiseFraction) — the old ~2% rise
            // measured ~4px in a 1334px capture and was invisible at
            // normal size. The center dip is the same curve: the
            // surface sits `rise` lower at the center than at the
            // walls, so the dip reads with the rise.
            let rise = max(6 * scale, w * meniscusRiseFraction)
            let capPath = CGMutablePath()
            capPath.move(to: CGPoint(x: 0, y: h))
            capPath.addLine(to: CGPoint(x: 0, y: h + rise))
            capPath.addQuadCurve(to: CGPoint(x: w, y: h + rise),
                                 control: CGPoint(x: w / 2, y: h - rise))
            capPath.addLine(to: CGPoint(x: w, y: h))
            capPath.closeSubpath()
            let cap = SKShapeNode(path: capPath)
            cap.name = "meniscus"
            cap.fillColor = color.lightSK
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
            meniscus.strokeColor = UIColor(white: 1, alpha: 0.5)
            meniscus.lineWidth = max(3 * scale, 3)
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
