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
            let runFrame = CGRect(x: frame.minX,
                                  y: frame.minY + CGFloat(startUnits) * unitH,
                                  width: frame.width,
                                  height: CGFloat(run.units) * unitH)
            node.addChild(runNode(frame: runFrame, colorID: run.colorID,
                                  palette: palette, finishID: finishID,
                                  isTop: isTop, scale: scale))
            if !isTop {
                // Internal boundary between different colors: a hairline
                // shade at the run's top edge — separate layers, no gap.
                let seam = SKShapeNode(rect: CGRect(x: runFrame.minX,
                                                    y: runFrame.maxY - 1.5,
                                                    width: runFrame.width, height: 1.5))
                seam.fillColor = UIColor(white: 0, alpha: 0.12)
                seam.strokeColor = .clear
                seam.zPosition = 2
                node.addChild(seam)
            }
            startUnits += run.units
        }
        // One shared gloss stripe over the whole column (upper-left
        // light): the gloss lives on the column, not per band, so the
        // stack reads as one glossy volume. Alpha 0.22 with a vertical
        // falloff (bright at the top, fading down) instead of a hard
        // 0.07 rectangle.
        if !bands.isEmpty {
            let fillH = CGFloat(bands.count) * unitH
            let stripe = SKSpriteNode(
                texture: NodeTextures.verticalGradient(
                    top: UIColor(white: 1, alpha: 0.22),
                    bottom: UIColor(white: 1, alpha: 0.0), height: 64),
                size: CGSize(width: frame.width * 0.10, height: fillH))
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
        // Match checks, one per matched unit row (A4a).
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
        // Wet-paint material (V2 spec §4.2): the run is one sprite with
        // the cached 3-stop ramp + cylinder shading, not a flat fill.
        // The sprite is centered in the run rect so the landing
        // animation's yScale grows it from the floor, and the meniscus
        // rides with it as a child.
        let band = SKSpriteNode(texture: NodeTextures.liquidFill(highlight: color.highlightSK,
                                                                 body: color.skColor,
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
            // itself must curve. `rise` scales with the run width
            // (~2%), floored so it never vanishes on small screens.
            let rise = max(3 * scale, w * 0.02)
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
            meniscus.lineWidth = max(2 * scale, 2)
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
