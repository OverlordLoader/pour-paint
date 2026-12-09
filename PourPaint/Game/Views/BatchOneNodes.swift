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
/// target stack and beaker now draw flat full-width contiguous volumes
/// (V2 spec §4.2) in the palette's exact colors — no hue rotation is
/// needed for them. The hue-rotated band image still serves the small
/// SwiftUI thumbnails (MiniPaintTube) via `BatchOne.bandImage`, and
/// the supply tubes use the six named files directly (rotating them
/// would recolor their tan corks), so each carries a number pill below
/// it — the color id + 1, the same number the bands carry — to tell
/// the colliding blues apart. Every texture accessor returns nil when
/// an asset is missing; the nodes then fall back to a procedural shape
/// in the game's flat color, so the game stays playable.
final class TargetCardNode: BoardTubeNode {
    private let side: CGFloat
    private let finish: Cosmetic
    private var bandLayer: SKNode!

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

    /// Target band j (bottom -> top) sits in contiguous row j of the
    /// card (V2 spec §4.2: full-width volumes, shared boundaries, one
    /// free top meniscus — not the delivered pills with gaps).
    override func render(_ bands: [Int], palette: [GameColor]) {
        bandLayer.removeAllChildren()
        for (j, colorId) in bands.enumerated() {
            let rect = BatchOne.targetContiguousRect(band: j)
            BatchOneNodes.addBand(to: bandLayer, colorId: colorId, palette: palette,
                                  unitRect: rect, size: CGSize(width: side, height: side),
                                  finishID: finish.id, isTop: j == bands.count - 1)
        }
        if !bands.isEmpty {
            let column = bands.indices.map { BatchOne.targetContiguousRect(band: $0) }
                .reduce(CGRect.null) { $0.union($1) }
            BatchOneNodes.addColumnGloss(to: bandLayer, columnUnitRect: column,
                                         size: CGSize(width: side, height: side))
        }
    }

    override func popTop() {
        bandLayer.removeAction(forKey: "pop")
        bandLayer.setScale(1.0)
        let pop = SKAction.sequence([
            .scale(to: 1.06, duration: 0.10),
            .scale(to: 1.0, duration: 0.16),
        ])
        pop.timingMode = .easeInEaseOut
        bandLayer.run(pop, withKey: "pop")
    }
}

/// The player's canvas: the glass beaker, with landed bands stacked
/// bottom -> top inside its measured interior.
final class BeakerNode: BoardTubeNode {
    private let width: CGFloat
    private let height: CGFloat
    private let finish: Cosmetic
    private var bandLayer: SKNode!
    /// Empty-state interior tint (hidden once paint lands) and the
    /// foreground glass (ticks + highlights, drawn OVER the fill, §4.1).
    private var emptyTint: SKShapeNode!
    /// V3 §3 — first-time caption inside the empty beaker
    /// ("Tap paint to start"), shown by the scene only while the canvas
    /// is empty and the first layering lesson was never completed.
    private var captionLabel: SKLabelNode?

    /// Shows or hides the empty-beaker caption. Created lazily so a
    /// beaker that never needs it pays nothing.
    func setCaption(_ text: String?) {
        guard let text else {
            captionLabel?.isHidden = true
            return
        }
        if captionLabel == nil {
            let label = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
            label.fontSize = 13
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

    init(width: CGFloat, height: CGFloat, finish: Cosmetic) {
        self.width = width
        self.height = height
        self.finish = finish
        super.init(index: -2, tubeW: width, tubeH: height)
        if let tex = BatchOne.beakerTexture() {
            let beaker = SKSpriteNode(texture: tex, size: CGSize(width: width, height: height))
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
        let tintRect = CGRect(x: -width / 2 + 8, y: 8, width: width - 16, height: height - 16)
        let tint = SKShapeNode(rect: tintRect, cornerRadius: width * 0.22)
        tint.fillColor = UIColor(hex: 0xB6E8FF).withAlphaComponent(0.06)
        tint.strokeColor = .clear
        tint.zPosition = 0.5
        addChild(tint)
        emptyTint = tint
        // Foreground glass: unit ticks at the real band boundaries
        // (right side) + a soft left highlight + thin glint + the
        // curved glass floor + a warm bottom reflection + a faint
        // right-edge highlight. z 5, above the fill, so reflections
        // overlay the paint (§4.1). The three glass layers are: the
        // rear glass (the Batch 1 beaker texture, z 0), the liquid
        // (z 1), and this foreground glass (z 5).
        let glassLayer = SKNode()
        glassLayer.zPosition = 5
        for boundary in 1...6 {
            let rect = BatchOne.beakerBandRect(band: min(boundary, 5))
            let y = boundary <= 5 ? rect.minY * height : rect.maxY * height
            let tick = SKShapeNode(rect: CGRect(x: width * 0.36, y: y - 1,
                                                width: width * 0.09, height: 2),
                                   cornerRadius: 1)
            tick.fillColor = UIColor(white: 1, alpha: 0.5)
            tick.strokeColor = .clear
            glassLayer.addChild(tick)
        }
        let highlight = SKShapeNode(rect: CGRect(x: -width / 2 + 5, y: 14,
                                                 width: 6, height: height - 28),
                                    cornerRadius: 3)
        highlight.fillColor = UIColor(white: 1, alpha: 0.22)
        highlight.strokeColor = .clear
        glassLayer.addChild(highlight)
        let glint = SKShapeNode(rect: CGRect(x: -width / 2 + 14, y: 18,
                                             width: 2, height: height - 36),
                                cornerRadius: 1)
        glint.fillColor = UIColor(white: 1, alpha: 0.5)
        glint.strokeColor = .clear
        glassLayer.addChild(glint)
        // Curved glass floor: the front edge of the beaker's base, a
        // shallow arc across the bottom interior (upper-left light, so
        // the arc reads as glass, not as a band boundary).
        let floor = SKShapeNode(ellipseOf: CGSize(width: width * 0.62, height: height * 0.09))
        floor.position = CGPoint(x: 0, y: height * 0.055)
        floor.fillColor = .clear
        floor.strokeColor = UIColor(white: 1, alpha: 0.15)
        floor.lineWidth = 2
        glassLayer.addChild(floor)
        // Warm bottom reflection: the studio's warm light pooling at
        // the base of the glass.
        let warm = SKShapeNode(ellipseOf: CGSize(width: width * 0.5, height: height * 0.05))
        warm.position = CGPoint(x: 0, y: height * 0.05)
        warm.fillColor = UIColor(hex: 0xFFD9A0).withAlphaComponent(0.08)
        warm.strokeColor = .clear
        glassLayer.addChild(warm)
        // Faint right-edge highlight, balancing the left one.
        let rightHighlight = SKShapeNode(rect: CGRect(x: width / 2 - 11, y: 14,
                                                      width: 3, height: height - 28),
                                         cornerRadius: 1.5)
        rightHighlight.fillColor = UIColor(white: 1, alpha: 0.08)
        rightHighlight.strokeColor = .clear
        glassLayer.addChild(rightHighlight)
        addChild(glassLayer)
        bandLayer = SKNode()
        bandLayer.zPosition = 1
        addChild(bandLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Contiguous liquid volumes (V2 spec §4.2): full interior width,
    /// shared boundaries, one free top meniscus — the meniscus comes
    /// from addBand's isTop, and the gloss stripe unifies the column.
    override func render(_ bands: [Int], palette: [GameColor]) {
        bandLayer.removeAllChildren()
        emptyTint.isHidden = !bands.isEmpty
        for (j, colorId) in bands.enumerated() {
            let rect = BatchOne.beakerBandRect(band: j)
            BatchOneNodes.addBand(to: bandLayer, colorId: colorId, palette: palette,
                                  unitRect: rect, size: CGSize(width: width, height: height),
                                  finishID: finish.id, isTop: j == bands.count - 1)
        }
        if !bands.isEmpty {
            let column = bands.indices.map { BatchOne.beakerBandRect(band: $0) }
                .reduce(CGRect.null) { $0.union($1) }
            BatchOneNodes.addColumnGloss(to: bandLayer, columnUnitRect: column,
                                         size: CGSize(width: width, height: height))
        }
    }

    /// Land one band with a growth animation: the liquid rises from a thin
    /// layer to its full height, with a meniscus at the surface and a soft
    /// overshoot wobble as it settles. The caller renders the lower bands
    /// first (render with the new band dropped), so this only adds the top.
    /// The band is a procedural contiguous volume (V2 §4.2), not the
    /// delivered pill texture: it grows from the floor of its row, the
    /// meniscus rides on it as a child, and the old top's meniscus is
    /// dropped (its surface is now an internal boundary) with a hairline
    /// seam drawn in its place.
    func landBand(colorId: Int, palette: [GameColor], bandIndex: Int, duration: TimeInterval) {
        let rect = BatchOne.beakerBandRect(band: bandIndex)
        let size = CGSize(width: width, height: height)
        let frame = CGRect(x: -size.width / 2 + rect.minX * size.width,
                           y: rect.minY * size.height,
                           width: rect.width * size.width,
                           height: rect.height * size.height)
        let color = palette[colorId % palette.count]
        // The previous top band's meniscus is now an internal boundary:
        // remove it (recursively — the meniscus rides inside its band)
        // and draw the hairline seam in its place (not under the first
        // band: there is no boundary below it).
        bandLayer.enumerateChildNodes(withName: "//meniscus") { node, _ in node.removeFromParent() }
        if bandIndex > 0 {
            let seam = SKShapeNode(rect: CGRect(x: frame.minX, y: frame.minY - 1.5,
                                                width: frame.width, height: 1.5))
            seam.fillColor = UIColor(white: 0, alpha: 0.12)
            seam.strokeColor = .clear
            seam.zPosition = 2
            bandLayer.addChild(seam)
        }
        if finish.id == "finish-neon" {
            let glow = SKSpriteNode(texture: NodeTextures.softCircle, color: color.skColor,
                                    size: CGSize(width: frame.width * 1.15, height: frame.height * 2.2))
            glow.colorBlendFactor = 1
            glow.alpha = 0.45
            glow.position = CGPoint(x: frame.midX, y: frame.midY)
            glow.zPosition = 0
            bandLayer.addChild(glow)
        }
        let band = SKShapeNode(rect: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        band.fillColor = color.skColor
        band.strokeColor = .clear
        band.position = CGPoint(x: frame.minX, y: frame.minY)
        band.zPosition = 1
        if finish.id == "finish-matte" { band.alpha = 0.92 }
        band.yScale = 0.15
        bandLayer.addChild(band)
        if finish.id == "finish-glitter" {
            for (dx, dy) in [(-0.22, 0.3), (0.18, 0.55), (0.0, 0.75)] as [(CGFloat, CGFloat)] {
                let dot = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                       size: CGSize(width: 5, height: 5))
                dot.colorBlendFactor = 1
                dot.position = CGPoint(x: frame.width * (0.5 + dx), y: frame.height * dy)
                dot.zPosition = 2
                band.addChild(dot)
            }
        }
        let grow = SKAction.sequence([
            .scaleY(to: 1.08, duration: duration * 0.7),
            .scaleY(to: 1.0, duration: duration * 0.3),
        ])
        grow.timingMode = .easeOut
        band.run(grow)
        // Numerals only in color-ID accessibility mode (§4.2 default:
        // color-first, no digits in the liquid).
        if ProgressStore.shared.colorIDsEnabled {
            let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
            mark.text = String(colorId + 1)
            mark.fontSize = min(14, frame.height * 0.6)
            mark.fontColor = BatchOneNodes.luminanceTextColor(for: color)
            mark.verticalAlignmentMode = .center
            mark.position = CGPoint(x: frame.midX, y: frame.midY)
            mark.zPosition = 3
            mark.alpha = 0
            bandLayer.addChild(mark)
            mark.run(.fadeAlpha(to: 1, duration: duration))
        }
        // Meniscus: a pale rounded surface on the fresh band's top,
        // riding the band so it rises with the liquid instead of
        // floating at the final height while the band is still short.
        let meniscus = SKShapeNode(ellipseOf: CGSize(width: frame.width * 0.72,
                                                     height: max(4, frame.height * 0.2)))
        meniscus.name = "meniscus"
        meniscus.position = CGPoint(x: frame.width / 2, y: frame.height - 3)
        meniscus.fillColor = UIColor(white: 1, alpha: 0.45)
        meniscus.strokeColor = .clear
        meniscus.zPosition = 2
        band.addChild(meniscus)
    }

    override func popTop() {
        bandLayer.removeAction(forKey: "pop")
        bandLayer.setScale(1.0)
        let pop = SKAction.sequence([
            .scale(to: 1.06, duration: 0.10),
            .scale(to: 1.0, duration: 0.16),
        ])
        pop.timingMode = .easeInEaseOut
        bandLayer.run(pop, withKey: "pop")
    }
}

/// One corked supply tube, full of paint (the supply is bottomless).
/// The tube image is square, so the node is taller than the image: a
/// number pill below the tube names the color (color id + 1).
final class SupplyTubeNode: BoardTubeNode {
    private let imageSize: CGFloat
    private let colorId: Int
    private var glowNode: SKSpriteNode!

    /// - Parameters:
    ///   - imageSize: the square tube image's displayed size.
    ///   - pillH: the number pill's height below the image.
    init(index: Int, colorId: Int, imageSize: CGFloat, pillH: CGFloat = 14,
         finish: Cosmetic = Cosmetics.finishes[0]) {
        self.imageSize = imageSize
        self.colorId = colorId
        super.init(index: index, tubeW: imageSize, tubeH: imageSize + pillH)
        let color = Palette.color(id: colorId)

        glowNode = SKSpriteNode(texture: NodeTextures.glow, color: .white,
                                size: CGSize(width: imageSize * 2.2, height: imageSize * 1.6))
        glowNode.colorBlendFactor = 1
        glowNode.alpha = 0
        glowNode.position = CGPoint(x: 0, y: pillH + imageSize / 2)
        glowNode.zPosition = -1
        addChild(glowNode)

        if let tex = BatchOne.supplyTexture(for: colorId) {
            let tube = SKSpriteNode(texture: tex, size: CGSize(width: imageSize, height: imageSize))
            tube.position = CGPoint(x: 0, y: pillH + imageSize / 2)
            tube.zPosition = 0
            addChild(tube)
        } else {
            let tube = SKShapeNode(rect: CGRect(x: -imageSize / 2 + 6, y: pillH + 6,
                                                width: imageSize - 12, height: imageSize - 12),
                                   cornerRadius: 8)
            tube.fillColor = color.skColor
            tube.strokeColor = .clear
            tube.zPosition = 0
            addChild(tube)
        }

        // Pill: the color number in color-ID accessibility mode;
        // otherwise a solid swatch of the color with its distinct shape
        // symbol (§4.2: color-first default, no black numerals). Ladder
        // supplies are unlimited, so the pill also carries ∞ (V3 §3:
        // a color ID is never a quantity; unlimited shows ∞).
        // The pill is built once; toggling the setting rebuilds the
        // board on the next level / resize.
        let colorIDsOn = ProgressStore.shared.colorIDsEnabled
        let pill = SKShapeNode(rect: CGRect(x: -11, y: 0, width: 22, height: pillH),
                               cornerRadius: pillH / 2)
        pill.fillColor = colorIDsOn ? UIColor(white: 1, alpha: 0.92) : color.skColor
        pill.strokeColor = .clear
        pill.zPosition = 2
        addChild(pill)
        let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
        mark.text = colorIDsOn ? "\(colorId + 1)∞" : "\(color.symbol)∞"
        mark.fontSize = 9
        mark.fontColor = colorIDsOn ? .black : BatchOneNodes.luminanceTextColor(for: color)
        mark.verticalAlignmentMode = .center
        mark.position = CGPoint(x: 0, y: pillH / 2)
        mark.zPosition = 3
        addChild(mark)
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
                let rect = CGRect(x: -imageSize / 2 - 4, y: -4,
                                  width: imageSize + 8, height: tubeH + 8)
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

// MARK: - Shared band drawing

enum BatchOneNodes {
    /// One contiguous liquid volume (V2 spec §4.2): a flat full-width
    /// rect with square corners, placed in a unit rect of a node of the
    /// given size. The node's origin is its bottom-center; `layer` is
    /// the node's band layer.
    ///
    /// The delivered glossy band image is a beveled pill with
    /// transparent margins — drawing it per band is what read as
    /// separate rounded pills with dark gaps. The gloss now comes from
    /// the single column stripe (`addColumnGloss`, one per stack) and
    /// the single top meniscus (`isTop`), not per-band bevels.
    /// Internal boundaries get a hairline shade at the band's top edge
    /// so adjacent bands read as separate layers without a gap.
    static func addBand(to layer: SKNode, colorId: Int, palette: [GameColor],
                        unitRect: CGRect, size: CGSize, finishID: String,
                        isTop: Bool = false) {
        let color = palette[colorId % palette.count]
        let rect = CGRect(x: -size.width / 2 + unitRect.minX * size.width,
                          y: unitRect.minY * size.height,
                          width: unitRect.width * size.width,
                          height: unitRect.height * size.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if finishID == "finish-neon" {
            let glow = SKSpriteNode(texture: NodeTextures.softCircle, color: color.skColor,
                                    size: CGSize(width: rect.width * 1.15, height: rect.height * 2.2))
            glow.colorBlendFactor = 1
            glow.alpha = 0.45
            glow.position = center
            glow.zPosition = 0
            layer.addChild(glow)
        }
        let band = SKShapeNode(rect: rect)
        band.fillColor = color.skColor
        band.strokeColor = .clear
        band.zPosition = 1
        if finishID == "finish-matte" { band.alpha = 0.92 }
        layer.addChild(band)
        if !isTop {
            let seam = SKShapeNode(rect: CGRect(x: rect.minX, y: rect.maxY - 1.5,
                                                width: rect.width, height: 1.5))
            seam.fillColor = UIColor(white: 0, alpha: 0.12)
            seam.strokeColor = .clear
            seam.zPosition = 2
            layer.addChild(seam)
        }
        if isTop {
            // One free top meniscus on the settled stack (§4.2).
            // Internal boundaries get no exposed surface.
            let meniscus = SKShapeNode(ellipseOf: CGSize(width: rect.width * 0.72,
                                                         height: max(4, rect.height * 0.2)))
            meniscus.name = "meniscus"
            meniscus.position = CGPoint(x: rect.midX, y: rect.maxY - 3)
            meniscus.fillColor = UIColor(white: 1, alpha: 0.45)
            meniscus.strokeColor = .clear
            meniscus.zPosition = 2
            layer.addChild(meniscus)
        }
        if finishID == "finish-glitter" {
            for (dx, dy) in [(-0.22, 0.3), (0.18, 0.55), (0.0, 0.75)] as [(CGFloat, CGFloat)] {
                let dot = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                       size: CGSize(width: 5, height: 5))
                dot.colorBlendFactor = 1
                dot.position = CGPoint(x: center.x + rect.width * dx, y: rect.minY + rect.height * dy)
                dot.zPosition = 2
                layer.addChild(dot)
            }
        }
        // Numerals only in color-ID accessibility mode (§4.2 default:
        // color-first, no digits in the liquid).
        if ProgressStore.shared.colorIDsEnabled {
            let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
            mark.text = String(colorId + 1)
            mark.fontSize = min(14, rect.height * 0.6)
            mark.fontColor = luminanceTextColor(for: color)
            mark.verticalAlignmentMode = .center
            mark.position = center
            mark.zPosition = 3
            layer.addChild(mark)
        }
    }

    /// One soft vertical gloss stripe over a whole liquid column
    /// (upper-left light, §4.2): the gloss lives on the column, not
    /// per band, so the stack reads as one glossy volume. `columnUnitRect`
    /// is the union of the stack's band rects, in the node's unit coords.
    static func addColumnGloss(to layer: SKNode, columnUnitRect: CGRect, size: CGSize) {
        let rect = CGRect(x: -size.width / 2 + columnUnitRect.minX * size.width,
                          y: columnUnitRect.minY * size.height,
                          width: columnUnitRect.width * size.width,
                          height: columnUnitRect.height * size.height)
        let stripe = SKShapeNode(rect: CGRect(x: rect.minX + rect.width * 0.16,
                                              y: rect.minY, width: rect.width * 0.10,
                                              height: rect.height),
                                 cornerRadius: rect.width * 0.05)
        stripe.fillColor = UIColor(white: 1, alpha: 0.07)
        stripe.strokeColor = .clear
        stripe.zPosition = 2
        layer.addChild(stripe)
    }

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
