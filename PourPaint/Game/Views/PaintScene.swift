import SpriteKit
import UIKit

/// SpriteKit playfield: target artwork card, the player's canvas beaker,
/// the paint tray, and the pour-order hint strip. The PaintEngine owns
/// rules and state; this scene owns the juice (a real liquid pour:
/// lift -> tilt -> pour -> settle, with a growing band, a meniscus,
/// ripple, bubbles, and a narrowing stream).
final class PaintScene: SKScene {
    private weak var engine: PaintEngine?
    private var targetNode: BoardTubeNode!
    private var canvasNode: BoardTubeNode!
    private var supplyNodes: [BoardTubeNode] = []
    private var hintStrip: SKNode?
    private var visualCanvas: [Int] = []
    private var eventQueue: [PaintEvent] = []
    private var animating = false
    private let palette = Palette.all
    /// DEBUG smoke only (--smoke-pour): auto-pour the first three target
    /// bands and freeze the third mid-pour, so the smoke script can
    /// capture a still with liquid traveling from source to beaker.
    private var smokePourStepsRemaining = 0
    private var holdNextPour = false
    /// --smoke-settled / --smoke-solve auto-pour without the freeze.
    private var smokeHoldPour = false
    /// V2 pour presentation (§5.1): the dynamic Bézier stream, its
    /// nested strips, and the impact splash. Rebuilt every frame of a
    /// pour from the real nozzle marker and the moving surface — never a
    /// static ribbon asset. The stream is SEVEN nested strips: the
    /// pigment body, a lightened-pigment mid strip, a dark rim on EACH
    /// edge and a soft bright center column — radial shading across
    /// the width, so it reads as a wet 3D column, not a flat ribbon
    /// with one stripe — plus a broad bright highlight toward the
    /// upper-left third and a thin bright core line (§4.4). The rims
    /// sit INSIDE the body outline (offset ±0.30, half-width 0.13):
    /// the old shadow strip (offset +0.30, half-width 0.50, z39 under
    /// the body) protruded 0.30 widths past the dark edge and read as
    /// a separate dark fringe hanging off the ribbon.
    private var streamNode: SKShapeNode?
    private var streamMidNode: SKShapeNode?
    private var streamHighlightNode: SKShapeNode?
    private var streamCoreNode: SKShapeNode?
    private var streamLeftRimNode: SKShapeNode?
    private var streamRightRimNode: SKShapeNode?
    private var streamCenterNode: SKShapeNode?
    /// The pour pose (locked concept): the bottle rotates to
    /// PourLayout.tiltAngle (2.04 rad, 117°), body ~27° above
    /// horizontal, mouth at the nozzle. The tilted bottle is
    /// PourLayout.tiltedSize (144 DU) tall — the concept's bottle at
    /// our capture scale — not the old 96 DU, which read as a smaller
    /// bottle than the concept's. Both numbers live in PourLayout, the
    /// single source of truth, so the stream's closed end
    /// (mouth + axis × size) always matches the real bottle.
    private var splashNode: SKNode?
    /// The hint-revealed next color, shown dimmed in the history strip
    /// until the player pours (history shows ONLY committed moves plus
    /// this one requested hint — never the future solution, §2.1).
    /// The pour's presentation endpoints, captured at pour start so the
    /// stream and splash track the same geometry all the way through.
    private var pourStart: CGPoint = .zero
    private var pourEnd: CGPoint = .zero

    /// One pour's presentation context: the engine owns the committed
    /// state; this owns the animation. Cleared when the pour finishes
    /// (or the board rebuilds), which also breaks the completion
    /// closure's retain path.
    private struct PourContext {
        var supplyIndex: Int
        var color: Int
        var colorSK: SKColor
        var fromNode: BoardTubeNode
        var tilted: SKSpriteNode
        /// A4b — the drain overlay on the tilted sprite (nil in the
        /// fallback pour, which has no tilted sprite).
        var drain: SKShapeNode?
        var beforeCount: Int
        var afterCanvas: [Int]
        var beforeSurface: CGPoint
        var afterSurface: CGPoint
        var mouth: CGPoint
        var closedEnd: CGPoint
        var travelDur: TimeInterval
        var feedDur: TimeInterval
        var tailDur: TimeInterval
        var returnDur: TimeInterval
        var completion: () -> Void
    }

    private var pourCtx: PourContext?

    /// A3.7 — the pour phases are driven by one state machine in
    /// update(_:), not by three per-frame customAction closures. The
    /// stream is still rebuilt per frame (SKShapeNode.path), but the
    /// phase transitions, the presentation commit and the timing all
    /// live in one place, so a dropped frame can never double-fire a
    /// transition. Lift/tilt/return stay SKAction-driven (they move
    /// nodes, they do not rebuild paths). The sprite/SKShader stream
    /// the review sketches is NOT done here: a single stretched sprite
    /// would flatten the Bézier curve, and shader infra is explicitly
    /// out of scope — this is the hybrid the review allows.
    private enum PourPhase { case idle, travel, feed, tail }
    private var pourPhase: PourPhase = .idle
    private var pourPhaseStart: TimeInterval = 0
    private var lastUpdateTime: TimeInterval = 0

    override func update(_ currentTime: TimeInterval) {
        // Rebase across a hitch: if update() was not called for a
        // while (backgrounding, a long frame), the phase clock jumps
        // with it so the pour does not leap ahead on resume. Scene
        // time freezes while paused, so this only covers missed ticks.
        if lastUpdateTime > 0, currentTime - lastUpdateTime > 0.25 {
            pourPhaseStart += currentTime - lastUpdateTime
        }
        lastUpdateTime = currentTime
        guard let ctx = pourCtx, pourPhase != .idle else { return }
        if pourPhaseStart == 0 { pourPhaseStart = currentTime; return }
        let elapsed = currentTime - pourPhaseStart
        switch pourPhase {
        case .idle:
            break
        case .travel:
            let head = min(1, CGFloat(elapsed / ctx.travelDur))
            updateStream(head: head, tail: 0, time: CGFloat(elapsed), end: ctx.beforeSurface)
            if elapsed >= ctx.travelDur { enterFeed() }
        case .feed:
            let arrived = min(1, CGFloat(elapsed / ctx.feedDur))
            let end = CGPoint(
                x: ctx.beforeSurface.x + (ctx.afterSurface.x - ctx.beforeSurface.x) * arrived,
                y: ctx.beforeSurface.y + (ctx.afterSurface.y - ctx.beforeSurface.y) * arrived)
            pourEnd = end
            updateStream(head: 1, tail: 0, time: CGFloat(elapsed), end: end)
            splashNode?.position = end
            // A4b — the tilted bottle drains with the feed: the overlay
            // grows from the closed end toward the mouth as the paint
            // arrives in the beaker.
            if let drain = ctx.drain {
                drain.yScale = max(0.01, arrived)
            }
            if elapsed >= ctx.feedDur { commitFeed() }
        case .tail:
            let tail = min(1, CGFloat(elapsed / ctx.tailDur))
            updateStream(head: 1, tail: tail, time: CGFloat(elapsed), end: ctx.afterSurface)
            splashNode?.alpha = 1 - tail * 0.7
            if elapsed >= ctx.tailDur {
                pourPhase = .idle
                finishPour()
            }
        }
    }

    /// The spec §2.2 layout mapper for the current scene size.
    private var layout: PourLayout { PourLayout.make(for: size) }
    var reduceMotion = false {
        didSet {
            if reduceMotion != oldValue, view != nil { rebuildBoard() }
        }
    }

    init(size: CGSize, engine: PaintEngine) {
        self.engine = engine
        super.init(size: size)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func didMove(to view: SKView) {
        rebuildBoard()
        #if DEBUG
        // Fresh capture: restart before the smoke chain so a previous
        // run's saved canvas (e.g. the frozen 3/6 pour) cannot leak into
        // this capture. After rebuildBoard so the .stateRestored event
        // it emits has nodes to render into.
        if ProcessInfo.processInfo.arguments.contains("--smoke-fresh") {
            engine?.restart()
        }
        if ProcessInfo.processInfo.arguments.contains("--smoke-pour"),
           smokePourStepsRemaining == 0, !reduceMotion {
            // Mid-pour capture: pour the first three target bands and
            // freeze the third mid-pour (stream + splash visible).
            smokePourStepsRemaining = 3
            smokeHoldPour = true
            run(.sequence([.wait(forDuration: 0.6), .run { [weak self] in self?.smokePourNext() }]))
        }
        if ProcessInfo.processInfo.arguments.contains("--smoke-settled"),
           smokePourStepsRemaining == 0, !reduceMotion {
            // Settled capture: pour the first three bands and let them
            // land (3/6, no freeze, no stream in the final frame).
            smokePourStepsRemaining = 3
            smokeHoldPour = false
            run(.sequence([.wait(forDuration: 0.6), .run { [weak self] in self?.smokePourNext() }]))
        }
        if ProcessInfo.processInfo.arguments.contains("--smoke-solve"),
           smokePourStepsRemaining == 0, !reduceMotion {
            // Result capture: solve the level (all six bands) and let
            // the win overlay appear.
            smokePourStepsRemaining = engine?.level.target.count ?? 0
            smokeHoldPour = false
            run(.sequence([.wait(forDuration: 0.6), .run { [weak self] in self?.smokePourNext() }]))
        }
        if ProcessInfo.processInfo.arguments.contains("--scene-regression"), !regressionStarted {
            regressionStarted = true
            Task { @MainActor in await runSceneRegression() }
        }
        #endif
    }

    /// DEBUG smoke only: pour the next solution band. The third pour is
    /// held mid-pour so the screenshot catches liquid in flight — only
    /// when the launch asked for the freeze (--smoke-pour).
    private func smokePourNext() {
        guard let engine, smokePourStepsRemaining > 0, !engine.won, !engine.busy else { return }
        smokePourStepsRemaining -= 1
        if smokePourStepsRemaining == 0, smokeHoldPour { holdNextPour = true }
        let next = engine.level.target[min(engine.canvasUnitCount, engine.level.target.count - 1)]
        if let i = engine.level.supplyColors.firstIndex(of: next) {
            engine.tapSupply(i)
        }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard view != nil else { return }
        rebuildBoard()
    }

    private func rebuildBoard() {
        removeAllActions()
        removeAllChildren()
        supplyNodes.removeAll()
        eventQueue.removeAll()
        animating = false
        streamNode = nil
        streamMidNode = nil
        streamHighlightNode = nil
        streamCoreNode = nil
        streamLeftRimNode = nil
        streamRightRimNode = nil
        streamCenterNode = nil
        splashNode = nil
        pourCtx = nil
        pourPhase = .idle
        lessonRing = nil
        buildBackground()
        buildBoard()
        if let engine {
            visualCanvas = engine.canvasColors
            renderAll()
        }
        engine?.setBusy(false)
        engine?.setPourInFlight(false)
        if engine?.won == true { engine?.celebrationFinished() }
    }

    // MARK: - Background

    private func buildBackground() {
        // The delivered studio backdrop (violet wall + light pool +
        // wooden floor + warm reflections) is the base now — aspect-fill,
        // no distortion. Its 1672×941 is ≈16:9, the landscape scene's
        // own aspect, so the fit is nearly exact. The starfield is gone
        // from the play scene: this is a paint studio, not outer space.
        // The backdrop already carries the light pool, the floor line
        // and the warm floor reflections, so the code versions of those
        // are removed (they would double the art); the contact shadow
        // and the beaker's own floor reflection stay, grounding the
        // glass on the art's floor.
        if let tex = BatchOne.backdropTexture() {
            let imageAspect = tex.size().width / max(tex.size().height, 1)
            let sceneAspect = size.width / max(size.height, 1)
            let scale = sceneAspect > imageAspect
                ? size.width / tex.size().width
                : size.height / tex.size().height
            let backdrop = SKSpriteNode(texture: tex,
                                        size: CGSize(width: tex.size().width * scale,
                                                     height: tex.size().height * scale))
            backdrop.position = CGPoint(x: size.width / 2, y: size.height / 2)
            backdrop.zPosition = -11
            addChild(backdrop)
        }
        // Equipped background (Package A, MATCH 5) drives the gradient.
        // At 0.25 over the art: the cosmetic still tints the scene
        // without washing out the delivered backdrop.
        let bg = RetentionStore.shared.equippedBackground
        let tex = NodeTextures.verticalGradient(top: UIColor(hex: bg.primaryHex),
                                                bottom: UIColor(hex: bg.secondaryHex))
        let bgNode = SKSpriteNode(texture: tex, size: CGSize(width: size.width, height: size.height + 2))
        bgNode.position = CGPoint(x: size.width / 2, y: size.height / 2)
        bgNode.zPosition = -10
        bgNode.alpha = 0.25
        addChild(bgNode)

        let glows: [(CGFloat, CGFloat, CGFloat, UInt32)] = [
            (0.20, 0.78, 150, bg.accentHex),
            (0.85, 0.38, 170, 0x3AB6FF),
            (0.68, 0.88, 120, bg.accentHex),
        ]
        for (fx, fy, r, hex) in glows {
            let g = SKSpriteNode(texture: NodeTextures.glow, color: UIColor(hex: hex),
                                 size: CGSize(width: r * 2, height: r * 2))
            g.colorBlendFactor = 1
            g.alpha = 0.14
            g.position = CGPoint(x: size.width * fx, y: size.height * fy)
            g.zPosition = -9
            addChild(g)
        }
    }

    // MARK: - Board layout

    private func buildBoard() {
        guard let engine else { return }
        // Equipped cosmetics (Package A, MATCH 5) dress the tubes.
        let tubeStyle = RetentionStore.shared.equippedTubeStyle
        let paintFinish = RetentionStore.shared.equippedFinish
        // Landscape (Henry decision Dec 9): target + beaker + supply rail
        // side by side. Portrait keeps the original stacked layout — the
        // scene regression still exercises it at 320x480.
        if size.width >= size.height {
            buildBoardLandscape(tubeStyle: tubeStyle, paintFinish: paintFinish)
        } else {
            buildBoardPortrait(tubeStyle: tubeStyle, paintFinish: paintFinish)
        }
    }

    /// Landscape board (v2 spec §2.2, measured 800×450 DU stage): a
    /// compact target card top-left, the beaker as the hero in the
    /// center, the supply RACK on the right (3 cols × 2 rows; 4 cols at
    /// 7–8 sources, paged at 9–10), the pouring bay above-right of the
    /// beaker, and the history strip along the bottom. The SwiftUI HUD
    /// overlays the header band (DU y10–58); the side panel (quest,
    /// streak, coins, Gallery, Blobbi) is SwiftUI at the right. The
    /// scene's top is the stage top, so nothing here draws under the
    /// header — the pouring bay starts at DU y59, below it.
    ///
    /// Deviation, documented: the bottom-tray rule from Package B
    /// ("rows = n <= 5 ? 1 : 2") cannot hold in the right rack — five
    /// tiles at one row need 285 DU of a 172 DU rack — so the rack is
    /// 3 cols × 2 rows for 4–6 sources (5 sources occupy 3 + 2) and
    /// 4 cols × 2 rows for 7–8. Six supplies still render as two rows
    /// of three, so the level-47 2-row re-proof still applies.
    private func buildBoardLandscape(tubeStyle: Cosmetic, paintFinish: Cosmetic) {
        guard let engine else { return }
        let layout = self.layout
        let n = engine.level.supplyColors.count

        // Supply rack (right): persistent slots, one node per source.
        // Tiles are 56 DU wide on SE (46.7 pt) — see PourLayout.
        // The rack sits on a shared panel background (Studio panel),
        // so the tubes read as one rack, not loose bottles. The panel
        // is right-anchored (186 DU wide, ending 4 DU from the stage's
        // right edge), so it clears the enlarged beaker whatever the
        // stage width is.
        // The rack is glass shelves on the studio wall now, not a flat
        // panel: one delivered glass-shelf plank per row, its top edge
        // at the row's bottom so the bottles stand on it. No backing
        // panel — the backdrop wall shows through between the shelves.
        // (Rack rows: originY 175, pitchY 78, tileH 73 — see
        // PourLayout.rackGrid; row r's bottom is 175 + r*78 + 73.)
        let grid = layout.rackGrid(count: n)
        if let shelfTex = BatchOne.shelfTexture() {
            for row in 0..<grid.rows {
                let rowBottom = 175 + CGFloat(row) * 78 + 73
                let shelfRect = layout.rect(x: layout.stageWidth - 190, rowBottom, 186, 26)
                let shelf = SKSpriteNode(texture: shelfTex, size: shelfRect.size)
                shelf.position = CGPoint(x: shelfRect.midX, y: shelfRect.midY)
                shelf.zPosition = 28
                addChild(shelf)
            }
        }

        for (i, tile) in grid.tiles.enumerated() {
            guard i < n else { break }
            let rect = layout.rect(x: tile.minX, tile.minY, tile.width, tile.height)
            let imageSize = rect.width
            let pillH = rect.height - imageSize
            let color = engine.level.supplyColors[i]
            // Reflection smear on the shelf under this bottle.
            let bottleReflection = SKShapeNode(ellipseOf: CGSize(width: imageSize * 0.85,
                                                                 height: max(4, imageSize * 0.10)))
            bottleReflection.position = CGPoint(x: rect.midX, y: rect.minY + 3)
            bottleReflection.fillColor = UIColor(hex: Studio.stageGlow).withAlphaComponent(0.20)
            bottleReflection.strokeColor = .clear
            bottleReflection.zPosition = 30
            addChild(bottleReflection)
            let node = SupplyTubeNode(index: i, colorId: color,
                                      imageSize: imageSize, pillH: max(pillH, 8),
                                      finish: paintFinish, scale: layout.scale)
            node.homePosition = CGPoint(x: rect.midX, y: rect.minY)
            node.zPosition = 35
            addChild(node)
            supplyNodes.append(node)
        }
        addLabel("PAINT SUPPLY", at: layout.rackLabelCenter)

        // No code light pool, floor line or working surface here: the
        // delivered backdrop already carries all three (violet pool,
        // wall/floor junction line, wooden floor). The beaker grounds
        // itself on the art's floor with the contact shadow + warm
        // reflection below.

        // Contact shadow under the beaker, on the shared floor plane —
        // softened (alpha 0.30, wider, flatter) so it grounds the glass
        // without the hard black ellipse.
        let beakerRect = layout.beakerRect
        let shadow = SKShapeNode(ellipseOf: CGSize(width: beakerRect.width * 1.25,
                                                   height: 12 * layout.scale))
        shadow.position = CGPoint(x: beakerRect.midX, y: beakerRect.minY + 2)
        shadow.fillColor = UIColor(hex: 0x0A0719).withAlphaComponent(0.30)
        shadow.strokeColor = .clear
        shadow.zPosition = 5
        addChild(shadow)
        // Warm floor reflection: the beaker glass mirrored and squashed
        // flat under its base, warm-tinted, barely there (0.10) — the
        // floor catching the studio light. z 4: above the surface, below
        // the contact shadow.
        if let glassTex = BatchOne.beakerTexture() {
            let reflection = SKSpriteNode(texture: glassTex,
                                          size: CGSize(width: beakerRect.width,
                                                       height: beakerRect.height))
            reflection.color = UIColor(hex: Studio.warmAccent)
            reflection.colorBlendFactor = 0.35
            reflection.alpha = 0.10
            reflection.yScale = -0.07
            reflection.position = CGPoint(x: beakerRect.midX,
                                          y: beakerRect.minY - beakerRect.height * 0.07 / 2)
            reflection.zPosition = 4
            addChild(reflection)
        }

        // Target artwork card (left, compact, ~20% of screen width).
        let cardRect = layout.targetCardRect
        targetNode = TargetCardNode(side: cardRect.width, finish: paintFinish)
        targetNode.homePosition = CGPoint(x: cardRect.midX, y: cardRect.minY)
        targetNode.zPosition = 10
        addChild(targetNode)
        addLabel("TARGET", at: layout.targetLabelCenter)

        // Player canvas beaker (center, the hero). The capacity line
        // sits at the target's unit count, so the fill target is
        // visible from the first paint.
        canvasNode = BeakerNode(width: beakerRect.width, height: beakerRect.height,
                                finish: paintFinish, scale: layout.scale)
        (canvasNode as? BeakerNode)?.capacityLineUnits = engine.level.target.count
        canvasNode.homePosition = CGPoint(x: beakerRect.midX, y: beakerRect.minY)
        canvasNode.zPosition = 20
        addChild(canvasNode)
        // No "YOUR CANVAS" scene label: the taller beaker (top y63)
        // leaves no room above it outside the header band, and the
        // beaker is self-evident as the hero — the HUD title names the
        // level, and the first-time "Tap paint to start" caption lives
        // inside the glass.
    }

    /// V3 §4 — history-only strip ("YOUR POURS"): a record of actions
    /// ALREADY taken, never a recipe. Derived from one committed
    /// snapshot — the settled canvas (`visualCanvas`) and the committed
    /// pour count (`displayedPours`) — so the slots, the count and the
    /// matched progress always agree. Fresh: six empty neutral slots,
    /// "0/6 bands matched · 0 pours", no colored next slot, no pulsing
    /// answer, no highlight on a future source. A wrong committed pour
    /// shows the color actually poured, never the expected one.
    /// Refreshed at renderAll / done / feed-end commit — never at pour
    /// start, so the committed history is retained during a pour.
    private func renderHintStrip() {
        hintStrip?.removeFromParent()
        guard let engine else { return }
        let history = PourHistory(committed: visualCanvas,
                                  target: engine.level.target,
                                  pours: engine.displayedPours,
                                  par: engine.par, pourLimit: engine.pourLimit,
                                  hintsUsed: engine.hintsUsed,
                                  totalPours: engine.totalPours)
        let strip = SKNode()
        let layout = self.layout
        // A1.6 — the strip fonts scale with the layout (floored at 9pt).
        let stripFont = max(9, 10 * layout.scale)
        let title = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        title.text = history.title
        title.fontSize = stripFont
        title.fontColor = UIColor(white: 1, alpha: 0.6)
        title.horizontalAlignmentMode = .left
        title.verticalAlignmentMode = .center
        title.position = layout.historyTitlePoint
        strip.addChild(title)
        let status = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        status.text = history.status
        status.fontSize = stripFont
        status.fontColor = UIColor(white: 1, alpha: 0.6)
        status.horizontalAlignmentMode = .right
        status.verticalAlignmentMode = .center
        status.position = layout.historyStatusPoint
        strip.addChild(status)
        // A1.4 — the 3-star projection, visible during play: filled gold
        // stars for the tier the player is on track for, hollow for the
        // rest. Grouped immediately LEFT of the status text (the strip's
        // right side), sized from the status label's own left edge so it
        // never overlaps the status or the slot chips.
        let starSize = max(9, 10 * layout.scale)
        let statusLeft = layout.historyStatusPoint.x - status.frame.width
        for i in 0..<3 {
            let star = SKLabelNode(fontNamed: "AvenirNext-Bold")
            star.text = i < history.projectedStars ? "★" : "☆"
            star.fontSize = starSize
            star.fontColor = i < history.projectedStars
                ? UIColor(hex: 0xFFD60A) : UIColor(white: 1, alpha: 0.35)
            star.horizontalAlignmentMode = .center
            star.verticalAlignmentMode = .center
            star.position = CGPoint(x: statusLeft - 6 - starSize / 2
                                    - CGFloat(2 - i) * (starSize + 2),
                                    y: layout.historyStatusPoint.y)
            strip.addChild(star)
        }
        for (i, slot) in history.slots.enumerated() {
            let frame = layout.historySlot(i)
            if let colorId = slot {
                let chip = SKShapeNode(rect: frame, cornerRadius: 8)
                chip.fillColor = palette[colorId % palette.count].skColor
                chip.strokeColor = .clear
                chip.zPosition = 1
                strip.addChild(chip)
                // Color mark: shown ONLY in color-ID accessibility
                // mode. In default mode the chip is a clean paint dot —
                // no numeral or symbol pasted on the liquid.
                if ProgressStore.shared.colorIDsEnabled {
                    let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
                    mark.text = String(colorId + 1)
                    mark.fontSize = max(9, 9 * layout.scale)
                    mark.fontColor = BatchOneNodes.luminanceTextColor(for: palette[colorId % palette.count])
                    mark.verticalAlignmentMode = .center
                    mark.position = CGPoint(x: frame.midX, y: frame.midY)
                    mark.zPosition = 2
                    strip.addChild(mark)
                }
            } else {
                // Empty neutral slot: a quiet recess, never a dashed
                // outline (the mock's dashed empty slot was a flaw).
                let chip = SKShapeNode(rect: frame, cornerRadius: 8)
                chip.fillColor = UIColor(white: 1, alpha: 0.06)
                chip.strokeColor = UIColor(white: 1, alpha: 0.15)
                chip.lineWidth = 1
                chip.zPosition = 1
                strip.addChild(chip)
            }
        }
        strip.zPosition = 25
        addChild(strip)
        hintStrip = strip
    }

    private func buildBoardPortrait(tubeStyle: Cosmetic, paintFinish: Cosmetic) {
        guard let engine else { return }
        // Scale the whole board down on short screens (e.g. iPhone SE)
        // so the canvas tube, labels, and supply rack never overlap.
        let k = min(1.0, max(0.2, (size.height - 140) / 650))

        // Supply rack along the bottom: one full tube per color.
        let n = engine.level.supplyColors.count
        let spacing: CGFloat = 10
        // Keep the liquid interior and number wide enough on short screens.
        var w: CGFloat = 58
        let maxW = size.width - 32
        let rowW = CGFloat(n) * w + CGFloat(max(0, n - 1)) * spacing
        if rowW > maxW {
            w = (maxW - CGFloat(max(0, n - 1)) * spacing) / CGFloat(n)
        }
        let sSegH: CGFloat = 26 * k
        let supplyTubeH = sSegH * 4 + 30
        let supplyY: CGFloat = 170 * k + 20
        let totalW = CGFloat(n) * w + CGFloat(max(0, n - 1)) * spacing
        var x = size.width / 2 - totalW / 2 + w / 2
        for i in 0..<n {
            let node = TubeNode(index: i, tubeW: w, segH: sSegH, capacity: 4,
                                style: tubeStyle, finish: paintFinish)
            node.homePosition = CGPoint(x: x, y: supplyY)
            addChild(node)
            supplyNodes.append(node)
            x += w + spacing
        }
        addLabel("PAINT SUPPLY — TAP TO POUR",
                 at: CGPoint(x: size.width / 2, y: supplyY - 28 * k))

        // Canvas + target tubes sit above the supply rack.
        let baseY = supplyY + supplyTubeH + 24 * k

        // Target artwork tube (left, smaller, not tappable).
        targetNode = TubeNode(index: -1, tubeW: 62, segH: 38 * k, capacity: canvasCapacity,
                              style: tubeStyle, finish: paintFinish)
        targetNode.homePosition = CGPoint(x: size.width * 0.27, y: baseY)
        addChild(targetNode)
        addLabel("TARGET", above: targetNode)

        // Player canvas tube (right, larger).
        canvasNode = TubeNode(index: -2, tubeW: 86, segH: 48 * k, capacity: canvasCapacity,
                              style: tubeStyle, finish: paintFinish)
        canvasNode.homePosition = CGPoint(x: size.width * 0.71, y: baseY)
        addChild(canvasNode)
        addLabel("YOUR CANVAS", above: canvasNode)
    }

    private func addLabel(_ text: String, above node: BoardTubeNode) {
        addLabel(text, at: CGPoint(x: node.position.x, y: node.position.y + node.tubeH + 26))
    }

    private func addLabel(_ text: String, at pos: CGPoint) {
        let label = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        label.text = text
        // A1.6 — the label font scales with the layout (floored at 11pt
        // so it stays readable on the smallest screens).
        label.fontSize = max(11, 14 * layout.scale)
        label.fontColor = UIColor(white: 1, alpha: 0.65)
        label.position = pos
        label.zPosition = 60
        addChild(label)
    }

    private func renderAll() {
        guard let engine else { return }
        // A4a — the target card's match checks follow the live canvas:
        // each slot whose index is under the correct prefix gets a gold
        // check, so the target and the beaker can be compared at a glance.
        (targetNode as? TargetCardNode)?.matchedPrefix =
            correctPrefixLength(canvas: visualCanvas, target: engine.level.target)
        targetNode.render(engine.level.target, palette: palette)
        canvasNode.render(visualCanvas, palette: palette)
        for (i, node) in supplyNodes.enumerated() {
            let color = engine.level.supplyColors[i]
            node.render(Array(repeating: color, count: 4), palette: palette)
            (node as? SupplyTubeNode)?.setGhost(false)
        }
        renderHintStrip()
        updateLessonRing()
        updateBeakerCaption()
    }

    /// V3 §2 — while the first layering lesson is active, briefly
    /// illuminate the BOTTOM of the target as the starting direction
    /// (the bottom slot of the target card, pulsing yellow). Never a
    /// source, never the whole solution. Removed on the first pour.
    private var lessonRing: SKShapeNode?

    private func updateLessonRing() {
        // Landscape only: the ring is placed in the landscape target
        // card's local coords (portrait keeps the stacked layout).
        guard size.width >= size.height,
              let engine, engine.activeLessonID == "layer-first" else {
            lessonRing?.removeFromParent()
            lessonRing = nil
            return
        }
        guard lessonRing == nil else { return }
        let side = layout.targetCardRect.width
        // The ring circles the BOTTOM target band (the first pour) —
        // the contiguous row, not the delivered pill slot.
        let slot = BatchOne.targetContiguousRect(band: 0)
        let frame = CGRect(x: (slot.minX - 0.5) * side - 4, y: slot.minY * side - 4,
                           width: slot.width * side + 8, height: slot.height * side + 8)
        let ring = SKShapeNode(rect: frame, cornerRadius: 8)
        ring.fillColor = .clear
        ring.strokeColor = UIColor(hex: 0xFFD60A)
        ring.lineWidth = 2.5
        ring.zPosition = 3
        ring.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.5),
            .fadeAlpha(to: 1.0, duration: 0.5),
        ])))
        targetNode.addChild(ring)
        lessonRing = ring
    }

    /// V3 §3 — the first-time caption in the empty beaker: "Tap paint
    /// to start". Shown only while the canvas is empty and the first
    /// layering lesson was never completed; removed as the bottle lifts
    /// (animatePour hides it at pour start).
    private func updateBeakerCaption() {
        guard let engine, let beaker = canvasNode as? BeakerNode else { return }
        if visualCanvas.isEmpty && !engine.isLessonCompleted("layer-first") {
            beaker.setCaption("Tap paint to start")
        } else {
            beaker.setCaption(nil)
        }
    }

    // MARK: - Input

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let engine, let touch = touches.first else { return }
        let p = touch.location(in: self)
        var node: SKNode? = atPoint(p)
        while let n = node, !(n is BoardTubeNode) { node = n.parent }
        if let tube = node as? BoardTubeNode, tube.index >= 0 {
            engine.tapSupply(tube.index)
        }
    }

    // MARK: - Event queue

    /// Serializes animations so pour -> win always play in order.
    func handle(_ event: PaintEvent) {
        engine?.setBusy(true)
        if reduceMotion {
            switch event {
            case .poured: SoundManager.shared.play(.pour); Haptics.pour()
            case .illegal: SoundManager.shared.play(.error); Haptics.error()
            case .levelWon: SoundManager.shared.play(.win); Haptics.win()
            default: break
            }
            if let engine { visualCanvas = engine.canvasColors }
            renderAll()
            if case .levelWon = event { engine?.celebrationFinished() }
            engine?.setBusy(false)
            engine?.setPourInFlight(false)
            return
        }
        eventQueue.append(event)
        pump()
    }

    private func pump() {
        guard !animating, let event = eventQueue.first else { return }
        eventQueue.removeFirst()
        animating = true
        switch event {
        case .poured(let supplyIndex, let color):
            animatePour(supplyIndex: supplyIndex, color: color) { self.done() }
        case .illegal:
            animateIllegal { self.done() }
        case .stateRestored:
            if let engine { visualCanvas = engine.canvasColors }
            renderAll()
            done()
        case .hintRevealed(let color):
            animateHint(color: color) { self.done() }
        case .levelWon(let stars):
            animateWin(stars: stars) { self.done() }
        }
    }

    private func done() {
        animating = false
        // Keep the history strip honest after every event (undo,
        // hint, win) — the canvas may have changed without a pour.
        renderHintStrip()
        updateLessonRing()
        updateBeakerCaption()
        if eventQueue.isEmpty {
            engine?.setBusy(false)
            engine?.setPourInFlight(false)
            #if DEBUG
            // Smoke-pour chain: after each pour settles, pour the next.
            if smokePourStepsRemaining > 0 {
                run(.sequence([.wait(forDuration: 0.15),
                               .run { [weak self] in self?.smokePourNext() }]))
            }
            #endif
        } else {
            pump()
        }
    }

    // MARK: - Animations

    /// The pour (§5.1 timeline, fractions of the 0.88s standard):
    /// lift 0.00–0.12, tilt 0.12–0.22, stream travel 0.22–0.30, feed
    /// 0.30–0.62, tail/settle 0.62–0.70 (PRESENTATION COMMIT at 0.70:
    /// the displayed counts and history strip flip only here), return
    /// 0.70–0.88. The tilted bottle is the same fat corked supply bottle,
    /// enlarged in its pouring bay; the stream is a dynamic tapered Bézier from
    /// the real nozzle marker to the actual moving surface (§4.4); the
    /// splash sits at the real stream/surface intersection (§4.5). The
    /// source slot shows its ghost while pouring (§2.1). Fast pours
    /// scale the same timeline to ~0.4s.
    private func animatePour(supplyIndex: Int, color: Int, completion: @escaping () -> Void) {
        guard supplyIndex < supplyNodes.count,
              let engine else { completion(); return }
        let fromNode = supplyNodes[supplyIndex]
        let colorSK = palette[color % palette.count].skColor
        let total: TimeInterval = ProgressStore.shared.fastPour ? 0.4 : 0.8
        let liftDur = total * 0.14
        let tiltDur = total * 0.11
        let travelDur = total * 0.09
        let feedDur = total * 0.36
        let tailDur = total * 0.09
        let returnDur = total * 0.21

        // Presentation snapshot: the engine already committed once; the
        // scene shows the pre-pour canvas until the feed ends. The
        // history strip is NOT refreshed here (V3 §4): the committed
        // history is retained during the pour and flips only at the
        // feed-end presentation commit, with the displayed counts.
        let beforeCount = visualCanvas.count
        let afterCanvas = engine.canvasColors
        // The beaker caption is removed as the bottle lifts (V3 §3).
        (canvasNode as? BeakerNode)?.setCaption(nil)

        // Geometry, captured once: nozzle in the pouring bay, impact on
        // the moving surface (right of center, §4.4 default ~(352,238)).
        let layout = self.layout
        let mouth = layout.nozzleCenter
        // The closed end comes from the layout, computed from the REAL
        // rotation axis — mouth + axis × tiltedSize, axis = (sin θ,
        // −cos θ) in scene coords — never a hardcoded point. The old
        // hardcoded closed end pointed 19° below horizontal while the
        // mouth points 50° down, so the stream left at the wrong angle
        // ("doesn't fit the angles"). The stream direction below is
        // mouth − closedEnd, so it leaves along the bottle's axis.
        let closedEnd = layout.closedEndCenter
        let beforeSurface = surfacePoint(forCount: beforeCount)
        let afterSurface = surfacePoint(forCount: afterCanvas.count)
        pourStart = mouth
        pourEnd = afterSurface

        // Tilted pouring bottle (the same fat corked bottle as the
        // rack, enlarged in the bay). Its anchor is the mouth, so the
        // sprite's position IS the mouth.
        // A3.1 — the bottle genuinely rotates: it starts UPRIGHT with
        // the upright texture and zRotation 0, and rotates to +2.04 rad
        // (117°) during the tilt phase, so the body ends up ~27° above
        // horizontal — mouth at the nozzle, base up-right toward the
        // rack, the pose the locked concept shows (measured 27.3°).
        // No texture swap: the pre-rotated thin-tube art
        // (tube-tilted-pouring.png) is retired from the pour, so the
        // pouring vessel finally matches the rack. The tilt phase is
        // ~0.09s, so the rotation itself is not capturable in a still.
        guard let uprightTex = BatchOne.supplyTexture(for: color) else {
            animatePourFallback(supplyIndex: supplyIndex, color: color, completion: completion)
            return
        }
        let startMouth = CGPoint(x: fromNode.position.x,
                                 y: fromNode.position.y + fromNode.tubeH / 2)
        // A3.2 — the pouring bottle scales with the layout, at true
        // 2:3 aspect (the old square size squashed the fat bottle).
        // Hero size (see tiltAngle/tiltedSize above): 144 DU tall, so
        // the pourer reads as the big fat corked bottle from the
        // concept, not a miniature. The bay fits it: the visible base
        // lands at (center+153, 32) design and the visible top corner
        // ~1 DU inside the stage top — inside the header band's
        // vertical range (DU y10–58) but in the empty gap between the
        // Level pill and the gear, and clear of the rack.
        let tiltedSize = PourLayout.tiltedSize * layout.scale
        let tilted = SKSpriteNode(texture: uprightTex,
                                  size: CGSize(width: tiltedSize * 2 / 3, height: tiltedSize))
        tilted.anchorPoint = BatchOne.bottleMouthUnit
        tilted.zRotation = 0
        tilted.position = startMouth
        tilted.zPosition = 45
        tilted.alpha = 0

        // A4b — source depletion (D2): the TILTED bottle's liquid
        // drains during the pour only. The rack vial stays full (ladder
        // supplies are infinite by design). The drain is a darkened
        // band of the poured color over the bottle's liquid column, in
        // the bottle's own frame: the liquid spans local y [-0.50,
        // -0.03] x tiltedSize below the mouth anchor (unit y 0.167-0.635
        // of the 1024x1536 art, mouth at 0.67), so the rect's origin
        // sits at the bottle's base end and scaleY grows it upward
        // toward the mouth as the paint arrives. It is a child of
        // `tilted`, so it rotates with the bottle and leaves with it in
        // finishPour — nothing to restore.
        let drainW: CGFloat = 0.41 * tiltedSize
        let drainH: CGFloat = 0.47 * tiltedSize
        let drain = SKShapeNode(rect: CGRect(x: -drainW / 2, y: 0,
                                             width: drainW, height: drainH))
        // Follow-up (Package C pour.png): near-opaque deep indigo read
        // as a solid black censor bar across the tilted tube in a frozen
        // pour frame. The drain is the liquid receding, so tint it with
        // the poured color, darkened, at moderate alpha — a darker band
        // of liquid, not a black bar.
        drain.fillColor = colorSK.darkened(0.4).withAlphaComponent(0.55)
        drain.strokeColor = .clear
        drain.position = CGPoint(x: 0, y: -0.50 * tiltedSize)
        drain.zPosition = 1
        drain.yScale = 0.01
        tilted.addChild(drain)

        // The dynamic stream: the pigment body DOMINATES (the old
        // 0.68-wide lightened mid at 0.85 alpha washed the body out to
        // a pale ribbon — the "just lines" complaint), a narrower
        // lightened mid strip, dark rims on BOTH edges and a soft
        // bright center column — radial shading, so the stream reads
        // as a wet 3D column — a BROAD bright highlight toward the
        // upper-left third, and a thin bright core line. Seven nested
        // strips, rebuilt every frame — the locked concept's glossy
        // wet paint.
        //
        // Strip rebalance (measured against the locked concept):
        // the concept's stream is luminous end to end — no region
        // darker than v≈0.71, the pale cyan bulk covers the left
        // ~half and saturated BRIGHT teal (v≈0.95) the right half,
        // with only a thin darker edge at the far right. The old
        // strips gave the opposite: a DARK left rim, darkened(0.35),
        // at v=0.49 over ~30% of the width (measured in pour.png),
        // so the column read as a dark teal bar with a white stripe
        // instead of a luminous cyan pour. So: the body itself is
        // lifted +0.10 (lit falling paint, still the pigment's hue),
        // the rims are thin (±0.37, 0.06 half-width, 12% of the
        // width) and mild (darkened 0.18, v≈0.66 — never past the
        // outline: 0.37+0.06+0.06 wobble = 0.49), and the pale
        // bulk is lightened pigment (mid, lightened 0.35, 0.52 of
        // the width, offset toward the light) rather than white
        // overlay — the wide white is confined to the highlight
        // band, so the column stays cyan-tinted, not a white ribbon.
        let stream = SKShapeNode()
        stream.fillColor = colorSK.lightened(0.10)
        stream.strokeColor = .clear
        stream.zPosition = 40
        stream.alpha = 0
        let mid = SKShapeNode()
        mid.fillColor = colorSK.lightened(0.35)
        mid.strokeColor = .clear
        mid.zPosition = 40
        mid.alpha = 0
        // Thin mild rims, inside the body outline (offset ±0.37,
        // half-width 0.06 — never past the edge: 0.37 + 0.06 +
        // 0.06 wobble = 0.49 widths): the shaded edges of the
        // cylinder, on both sides so the column has roundness
        // from any angle, without the old wide dark band.
        let leftRim = SKShapeNode()
        leftRim.fillColor = colorSK.darkened(0.18)
        leftRim.strokeColor = .clear
        leftRim.zPosition = 40
        leftRim.alpha = 0
        let rightRim = SKShapeNode()
        rightRim.fillColor = colorSK.darkened(0.18)
        rightRim.strokeColor = .clear
        rightRim.zPosition = 40
        rightRim.alpha = 0
        // Soft bright center column: the light wrapping the front of
        // the cylinder, between the rims. Wide now (0.32 of the
        // width, offset toward the light) — the pale glossy bulk
        // the concept shows, still cyan-tinted white, not a stripe.
        let center = SKShapeNode()
        center.fillColor = UIColor(white: 1, alpha: 0.35)
        center.strokeColor = .clear
        center.zPosition = 41
        center.alpha = 0
        let highlight = SKShapeNode()
        highlight.fillColor = UIColor(white: 1, alpha: 0.55)
        highlight.strokeColor = .clear
        highlight.zPosition = 41
        highlight.alpha = 0
        let core = SKShapeNode()
        core.fillColor = UIColor(white: 1, alpha: 0.85)
        core.strokeColor = .clear
        core.zPosition = 41
        core.alpha = 0
        streamNode = stream
        streamMidNode = mid
        streamHighlightNode = highlight
        streamCoreNode = core
        streamLeftRimNode = leftRim
        streamRightRimNode = rightRim
        streamCenterNode = center

        pourCtx = PourContext(
            supplyIndex: supplyIndex, color: color, colorSK: colorSK,
            fromNode: fromNode, tilted: tilted, drain: drain,
            beforeCount: beforeCount, afterCanvas: afterCanvas,
            beforeSurface: beforeSurface, afterSurface: afterSurface,
            mouth: mouth, closedEnd: closedEnd,
            travelDur: travelDur, feedDur: feedDur, tailDur: tailDur, returnDur: returnDur,
            completion: completion)

        // A3.5 — the glug deepens as the beaker fills: 6% lower pitch
        // per settled band.
        SoundManager.shared.play(.pour, pitch: 1.0 - 0.06 * Double(beforeCount))
        Haptics.pour()
        (fromNode as? SupplyTubeNode)?.setGhost(true)

        // Lift + tilt: the tube rises from its rack slot into the bay.
        let lift = SKAction.sequence([
            .run { [weak self] in
                guard let self else { return }
                fromNode.run(.moveBy(x: 0, y: 10, duration: liftDur))
                self.addChild(tilted)
                tilted.run(.fadeAlpha(to: 1, duration: 0.08))
            },
            .wait(forDuration: liftDur),
            .run {
                // The bottle rotates about its mouth anchor to the
                // locked tiltAngle, body ~27° above horizontal, base
                // up-right toward the rack. No texture swap — the fat
                // bottle texture IS the pouring vessel now.
                tilted.run(.group([
                    .move(to: mouth, duration: tiltDur),
                    .rotate(toAngle: PourLayout.tiltAngle, duration: tiltDur),
                ]))
            },
            .wait(forDuration: tiltDur),
        ])
        run(lift) { [weak self] in
            guard let self, self.pourCtx != nil else { completion(); return }
            self.runTravel()
        }
    }

    /// Stream travel (0.22–0.30): the head advances nozzle → surface.
    /// A3.7 — hands the stream over to the update() state machine
    /// (phase .travel); no customAction closure.
    private func runTravel() {
        guard let ctx = pourCtx,
              let stream = streamNode,
              let mid = streamMidNode,
              let highlight = streamHighlightNode,
              let core = streamCoreNode,
              let leftRim = streamLeftRimNode,
              let rightRim = streamRightRimNode,
              let center = streamCenterNode else { return }
        addChild(stream)
        addChild(mid)
        addChild(leftRim)
        addChild(rightRim)
        addChild(center)
        addChild(highlight)
        addChild(core)
        stream.alpha = 1
        mid.alpha = 0.9
        leftRim.alpha = 1
        rightRim.alpha = 1
        center.alpha = 0.9
        highlight.alpha = 1
        core.alpha = 1
        pourPhase = .travel
        pourPhaseStart = 0
    }

    /// Feed (0.30–0.62): arrival adds volume continuously, the surface
    /// rises, the splash sits at the real impact. At the end of the
    /// feed the presentation commits (§5.1, 0.70s with the tail): the
    /// displayed counts flip to the new band. (The pour-order strip
    /// already refreshed at pour start, as before, and is untouched
    /// by this pass.)
    private func enterFeed() {
        guard let ctx = pourCtx else { return }
        // The fresh band grows in the beaker (never a whole-beaker
        // blend — layering only), from the pre-pour surface upward.
        visualCanvas = ctx.afterCanvas
        if let beaker = canvasNode as? BeakerNode {
            beaker.render(Array(visualCanvas.dropLast()), palette: palette)
            beaker.landBand(colorId: ctx.color, palette: palette,
                            bandIndex: visualCanvas.count - 1, duration: ctx.feedDur,
                            previousColorID: visualCanvas.dropLast().last)
        } else {
            canvasNode.render(visualCanvas, palette: palette)
            canvasNode.popTop()
        }
        SoundManager.shared.play(.pop)
        // Splash at the real stream/surface intersection (§4.5).
        let splash = makeSplash(at: ctx.beforeSurface, color: ctx.colorSK)
        addChild(splash)
        splashNode = splash
        pourPhase = .feed
        pourPhaseStart = 0
    }

    /// The feed-end transition, fired once by update() when the feed
    /// phase completes: the presentation commit (§5.1, 0.70s).
    private func commitFeed() {
        guard let ctx = pourCtx else { return }
        // The authoritative state committed once in tapSupply; only
        // now do the displayed counters — and the history strip —
        // show it (V3 §4: the strip flips at commit, never earlier).
        engine?.setPourInFlight(false)
        renderHintStrip()
        if holdNextPour {
            // Freeze mid-pour for the smoke screenshot: the tilted
            // tube, the stream, and the splash stay visible, the
            // band finished growing on its own. No completion — the
            // engine stays busy and the app is terminated after the
            // shot. This is the spec's just-before-cutoff moment:
            // the committed 3/6 and the connected stream coexist.
            // The phase stays .feed; update() keeps the stream at its
            // final state (arrived clamps at 1) and never re-fires.
            holdNextPour = false
            pourPhase = .idle
            return
        }
        enterTail()
    }

    /// Tail/settle (0.62–0.70): the feed is cut and the last liquid
    /// follows the same path to the surface. A3.7 — hands over to the
    /// update() state machine (phase .tail); no customAction closure.
    private func enterTail() {
        guard pourCtx != nil else { return }
        pourPhase = .tail
        pourPhaseStart = 0
    }

    /// Rebuild the stream outline + nested strips for the current
    /// head/tail interval and surface point (§4.4).
    private func updateStream(head: CGFloat, tail: CGFloat, time: CGFloat, end: CGPoint) {
        guard let ctx = pourCtx,
              let stream = streamNode,
              let mid = streamMidNode,
              let highlight = streamHighlightNode,
              let core = streamCoreNode,
              let leftRim = streamLeftRimNode,
              let rightRim = streamRightRimNode,
              let center = streamCenterNode else { return }
        let unit = layout.scale
        let dir = CGVector(dx: ctx.mouth.x - ctx.closedEnd.x,
                           dy: ctx.mouth.y - ctx.closedEnd.y)
        let (p1, p2) = PourStreamGeometry.controlPoints(from: ctx.mouth, nozzleDirection: dir,
                                                        to: end, unit: unit)
        stream.path = PourStreamGeometry.outlinePath(
            p0: ctx.mouth, p1: p1, p2: p2, p3: end,
            head: head, tail: tail, time: time, unit: unit)
        // Mid strip: offset toward the light (−0.10), 0.52 of the
        // stream width — the pale cyan bulk of the concept's stream
        // (left ~half pale, right half saturated-bright), lightened
        // pigment rather than white overlay, so the column stays
        // cyan-tinted. Narrower than the old 0.68-wide mid that
        // washed the body out to a white ribbon, wider than the
        // 0.44 of magnitude pass 2 that left the dark rims
        // dominating the read.
        mid.path = highlightPath(
            p0: ctx.mouth, p1: p1, p2: p2, p3: end,
            head: head, tail: tail, time: time, unit: unit,
            offsetFactor: -0.10, halfWidthFactor: 0.26)
        // Thin mild rims on both edges, inside the outline
        // (offset ±0.37, half-width 0.06 — the wobble is ±0.06,
        // so the outer edge never passes 0.49 widths): the
        // cylinder's shaded edges, not the old 0.26-wide dark
        // band at v=0.49.
        leftRim.path = highlightPath(
            p0: ctx.mouth, p1: p1, p2: p2, p3: end,
            head: head, tail: tail, time: time, unit: unit,
            offsetFactor: -0.37, halfWidthFactor: 0.06)
        rightRim.path = highlightPath(
            p0: ctx.mouth, p1: p1, p2: p2, p3: end,
            head: head, tail: tail, time: time, unit: unit,
            offsetFactor: 0.37, halfWidthFactor: 0.06)
        // Soft bright center column: the light wrapping the front of
        // the cylinder, between the rims. Wide now (0.32 of the
        // width, offset toward the light) — the concept's broad
        // pale glossy center, not a thin stripe down the middle.
        center.path = highlightPath(
            p0: ctx.mouth, p1: p1, p2: p2, p3: end,
            head: head, tail: tail, time: time, unit: unit,
            offsetFactor: -0.05, halfWidthFactor: 0.16)
        // Broad bright highlight toward the upper-left third (§4.4):
        // 0.20 of the width at 0.55 white, so the gloss reads as a
        // band of light, not a hairline — and not a white ribbon:
        // it sits inside the pale-cyan mid, and the saturated-bright
        // body still frames the column on the right.
        highlight.path = highlightPath(
            p0: ctx.mouth, p1: p1, p2: p2, p3: end,
            head: head, tail: tail, time: time, unit: unit,
            offsetFactor: 0.08, halfWidthFactor: 0.10)
        // Thin bright core line near the centerline: the wettest,
        // brightest thread of the flow.
        core.path = highlightPath(
            p0: ctx.mouth, p1: p1, p2: p2, p3: end,
            head: head, tail: tail, time: time, unit: unit,
            offsetFactor: 0.0, halfWidthFactor: 0.03)
    }

    /// The lit strip: a thin outline along the stream's upper-left
    /// third, offset toward the key light (§4.4). The same builder
    /// makes the centered mid strip (offset 0, half-width 0.26) and the
    /// core line (offset 0.05, half-width 0.04). The offset wobbles
    /// gently along the stream (0.06 widths at 3 cycles), so the gloss
    /// twists as it falls — liquid texture, not a painted stripe.
    private func highlightPath(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint,
                               head: CGFloat, tail: CGFloat, time: CGFloat,
                               unit: CGFloat,
                               offsetFactor: CGFloat = 0.22,
                               halfWidthFactor: CGFloat = 0.11) -> CGPath? {
        let samples = PourStreamGeometry.sample(
            p0: p0, p1: p1, p2: p2, p3: p3,
            head: head, tail: tail, time: time, unit: unit)
        guard samples.count >= 2 else { return nil }
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        var normal = CGVector(dx: 0, dy: 1)
        for (index, sample) in samples.enumerated() {
            let u = tail + (head - tail) * CGFloat(index) / CGFloat(max(samples.count - 1, 1))
            let d = PourStreamGeometry.derivative(p0: p0, p1: p1, p2: p2, p3: p3, at: u)
            let len = hypot(d.dx, d.dy)
            if len > 0.001 { normal = CGVector(dx: -d.dy / len, dy: d.dx / len) }
            let wobble = 0.06 * sin(2 * .pi * (3 * u - 2 * time))
            let center = CGPoint(x: sample.point.x + normal.dx * sample.width * (offsetFactor + wobble),
                                 y: sample.point.y + normal.dy * sample.width * (offsetFactor + wobble))
            let half = sample.width * halfWidthFactor
            left.append(CGPoint(x: center.x + normal.dx * half,
                                y: center.y + normal.dy * half))
            right.append(CGPoint(x: center.x - normal.dx * half,
                                 y: center.y - normal.dy * half))
        }
        let path = CGMutablePath()
        path.move(to: left[0])
        for point in left.dropFirst() { path.addLine(to: point) }
        for point in right.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }

    /// Impact splash (§4.5): a broad crown with lobes, airborne
    /// droplets and a bright top, built at the real stream/surface
    /// intersection — never a detached sticker over an unrelated band.
    /// The locked concept's splash is a crown ~1/3 of the beaker width
    /// with tall lobes reaching up the stream and flying droplets.
    /// The old 54-wide crown with 3–5px lobes read as a flat ellipse,
    /// and the 3 droplets (2.5–3.5 radius, same color as the stream,
    /// sitting on the stream) never read in the frozen frame — the new
    /// droplets are 4.5–6 radius, lightened so they read against the
    /// glass, spread wider than the stream, with white cores on the
    /// two highest.
    private func makeSplash(at point: CGPoint, color: SKColor) -> SKNode {
        let s = layout.scale
        let node = SKNode()
        node.position = point
        node.zPosition = 48
        let crown = SKShapeNode(ellipseOf: CGSize(width: 80 * s, height: 20 * s))
        crown.fillColor = color
        crown.strokeColor = .clear
        node.addChild(crown)
        // Five irregular lobes (§4.5: 3–5, never a symmetric row) —
        // varied offsets, radii and heights so the crown reads as a
        // splash, not a sticker. Tall now: the center lobe reaches
        // 18 up the stream. Scaled to the 34 DU stream (magnitude
        // pass 2): the old 72-wide crown belonged to the 28 DU stream.
        for (dx, r, dy) in [(-28, 8.0, 7.0), (-14, 10.5, 13.0), (0, 9.5, 18.0), (14, 10.5, 13.0), (28, 8.0, 7.0)] as [(CGFloat, CGFloat, CGFloat)] {
            let lobe = SKShapeNode(circleOfRadius: r * s)
            lobe.position = CGPoint(x: dx * s, y: dy * s)
            lobe.fillColor = color
            lobe.strokeColor = .clear
            node.addChild(lobe)
        }
        // Airborne droplets above the crown — five, spread wider than
        // the stream so they read as spray, not as part of the column.
        for (dx, r, dy, core) in [(-28, 5.5, 22.0, false), (-15, 6.0, 28.0, true), (2, 6.5, 32.0, true), (15, 5.5, 24.0, false), (28, 5.0, 20.0, false)] as [(CGFloat, CGFloat, CGFloat, Bool)] {
            let drop = SKShapeNode(circleOfRadius: r * s)
            drop.position = CGPoint(x: dx * s, y: dy * s)
            drop.fillColor = color.lightened(0.45)
            drop.strokeColor = .clear
            node.addChild(drop)
            if core {
                let glint = SKShapeNode(circleOfRadius: r * 0.4 * s)
                glint.position = CGPoint(x: dx * s, y: dy * s)
                glint.fillColor = UIColor(white: 1, alpha: 0.85)
                glint.strokeColor = .clear
                node.addChild(glint)
            }
        }
        let glint = SKShapeNode(ellipseOf: CGSize(width: 56 * s, height: 8 * s))
        glint.position = CGPoint(x: 0, y: 4 * s)
        glint.fillColor = UIColor(white: 1, alpha: 0.75)
        glint.strokeColor = .clear
        node.addChild(glint)
        return node
    }

    /// The fresh paint's landing point: the current liquid surface,
    /// slightly right of center (the spec's default impact point).
    /// Unit-based (fill model): the surface after `count` units is the
    /// interior floor plus count unit heights.
    private func surfacePoint(forCount count: Int) -> CGPoint {
        let cx = canvasNode.position.x
        let x = cx + canvasNode.tubeW * 0.12
        if let beaker = canvasNode as? BeakerNode {
            return CGPoint(x: x, y: canvasNode.position.y + beaker.liquidSurfaceY(forUnits: count))
        }
        // Portrait TubeNode fallback: top of the top band.
        let segH = (canvasNode as? TubeNode)?.segH ?? 40
        let y = 13 + CGFloat(max(0, count)) * segH - 4
        return CGPoint(x: x, y: canvasNode.position.y + max(y, 13))
    }

    /// Part B: the stream and tilted tube fade, the supply tube returns
    /// to its slot (the ghost clears), and the landing settles (ripple,
    /// bubbles, droplets, wobble). Return phase 0.70–0.88.
    private func finishPour() {
        guard let ctx = pourCtx else { return }
        let landing = ctx.afterSurface
        let colorSK = ctx.colorSK
        let fromNode = ctx.fromNode
        let tilted = ctx.tilted
        let completion = ctx.completion
        let returnDur = ctx.returnDur
        // A3.3 — settle effects scale with the layout: every size and
        // offset below is multiplied by `s` (only makeSplash already
        // scaled correctly before this pass).
        let s = layout.scale
        // Ripple on the fresh surface, damped (§4.5): a small ring that
        // expands only ~15% and fades — the old 56-wide ring scaling to
        // 1.6× read as a shockwave, not a ripple.
        let ripple = SKShapeNode(ellipseOf: CGSize(width: 48 * s, height: 8 * s))
        ripple.position = landing
        ripple.fillColor = .clear
        ripple.strokeColor = colorSK.withAlphaComponent(0.7)
        ripple.lineWidth = 2 * s
        ripple.zPosition = 27
        addChild(ripple)
        ripple.run(.sequence([
            .group([.scale(to: 1.15, duration: returnDur * 2),
                    .fadeAlpha(to: 0, duration: returnDur * 2)]),
            .removeFromParent(),
        ]))
        // Small bubbles that rise and disappear (2–5, §4.5).
        for k in 0..<3 {
            let bubble = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                      size: CGSize(width: 7 * s, height: 7 * s))
            bubble.colorBlendFactor = 1
            bubble.alpha = 0.7
            bubble.position = CGPoint(x: landing.x + CGFloat(k - 1) * 12 * s, y: landing.y + 4 * s)
            bubble.zPosition = 27
            addChild(bubble)
            bubble.run(.sequence([
                .group([.moveBy(x: CGFloat(k - 1) * 6 * s, y: 22 * s, duration: 0.55),
                        .fadeAlpha(to: 0, duration: 0.55)]),
                .removeFromParent(),
            ]))
        }
        // Droplets at impact (4–8 per pour, bounded inside the beaker):
        // five, with irregular spreads so they don't read as a row.
        for k in 0..<5 {
            let drop = SKSpriteNode(texture: NodeTextures.softCircle, color: colorSK,
                                    size: CGSize(width: 9 * s, height: 9 * s))
            drop.colorBlendFactor = 1
            drop.position = landing
            drop.zPosition = 48
            addChild(drop)
            let dx: CGFloat = [-14, -6, 3, 8, 14][k] * s
            drop.run(.sequence([
                .group([.moveBy(x: dx, y: 18 * s, duration: 0.18),
                        .fadeAlpha(to: 0.9, duration: 0.18)]),
                .group([.moveBy(x: dx * 0.5, y: -22 * s, duration: 0.22),
                        .fadeAlpha(to: 0, duration: 0.22)]),
                .removeFromParent(),
            ]))
        }
        // Soft wobble as the liquid settles; the beaker tilts slightly.
        canvasNode.run(.sequence([
            .rotate(toAngle: 0.02, duration: 0.09),
            .rotate(toAngle: -0.015, duration: 0.12),
            .rotate(toAngle: 0, duration: 0.12),
        ]))
        // The stream, splash and tilted tube leave; the supply tube
        // returns from its ghost to its slot, full.
        streamNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        streamMidNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        streamHighlightNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        streamCoreNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        streamLeftRimNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        streamRightRimNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        streamCenterNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        splashNode?.run(.sequence([.fadeAlpha(to: 0, duration: returnDur), .removeFromParent()]))
        // A3.1 (mirror) — the bottle rights itself before it leaves:
        // rotate back to upright over the first half of the return
        // while fading out. No texture swap: the bottle never changed
        // texture.
        tilted.run(.sequence([
            .group([.rotate(toAngle: 0, duration: returnDur * 0.5),
                    .fadeAlpha(to: 0, duration: returnDur)]),
            .removeFromParent(),
        ]))
        (fromNode as? SupplyTubeNode)?.setGhost(false)
        pourCtx = nil
        pourPhase = .idle
        streamNode = nil
        streamMidNode = nil
        streamHighlightNode = nil
        streamCoreNode = nil
        streamLeftRimNode = nil
        streamRightRimNode = nil
        streamCenterNode = nil
        splashNode = nil
        run(.sequence([
            .wait(forDuration: returnDur),
            .run { fromNode.run(.moveTo(y: fromNode.homePosition.y, duration: 0.12)) },
            .wait(forDuration: 0.05),
        ]), completion: completion)
    }

    /// Fallback pour (art missing): the old blob stream, so the game
    /// still pours visibly without the Batch 1 assets.
    private func animatePourFallback(supplyIndex: Int, color: Int, completion: @escaping () -> Void) {
        guard supplyIndex < supplyNodes.count,
              let engine else { completion(); return }
        let fromNode = supplyNodes[supplyIndex]
        let colorSK = palette[color % palette.count].skColor
        let start = fromNode.convert(CGPoint(x: 0, y: fromNode.tubeH + 6), to: self)
        let end = canvasNode.convert(CGPoint(x: 0, y: canvasNode.tubeH + 6), to: self)
        fromNode.tilt(angle: end.x > start.x ? -0.35 : 0.35)
        SoundManager.shared.play(.pour)
        Haptics.pour()
        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: end,
                          control: CGPoint(x: (start.x + end.x) / 2,
                                           y: max(start.y, end.y) + 70))
        for k in 0..<3 {
            let blob = SKSpriteNode(texture: NodeTextures.softCircle, color: colorSK,
                                    size: CGSize(width: 20, height: 20))
            blob.colorBlendFactor = 1
            blob.position = start
            blob.zPosition = 20
            addChild(blob)
            let follow = SKAction.follow(path, asOffset: false, orientToPath: false, duration: 0.36)
            follow.timingMode = .easeIn
            blob.run(.sequence([
                .wait(forDuration: 0.16 + Double(k) * 0.07),
                follow,
                .removeFromParent(),
            ]))
        }
        let arrive = SKAction.sequence([
            .wait(forDuration: 0.16 + 0.36 + 0.14),
            .run { [weak self] in
                guard let self else { return }
                self.visualCanvas = engine.canvasColors
                self.canvasNode.render(self.visualCanvas, palette: self.palette)
                self.canvasNode.popTop()
                self.burst(at: end, colors: [colorSK, .white], count: 14,
                           speed: 160, lifetime: 0.45, scale: 0.35)
                SoundManager.shared.play(.pop)
            },
            .wait(forDuration: 0.22),
            .run { fromNode.untilt() },
            .wait(forDuration: 0.18),
        ])
        run(arrive, completion: completion)
    }

    private func animateIllegal(completion: @escaping () -> Void) {
        SoundManager.shared.play(.error)
        Haptics.error()
        canvasNode.shake()
        run(.wait(forDuration: 0.32), completion: completion)
    }

    /// Hint reveal: the clue itself lives in the quest card's temporary
    /// hint line (the separate hint region, V3 §4) — the scene shows no
    /// solver output here. In particular the supply rack is never
    /// highlighted with the solver's answer, so the handler only keeps
    /// the event serialized for 0.6s.
    private func animateHint(color: Int, completion: @escaping () -> Void) {
        run(.wait(forDuration: 0.6), completion: completion)
    }

    private func animateWin(stars: Int, completion: @escaping () -> Void) {
        SoundManager.shared.play(.win)
        Haptics.win()
        // A3.6 — completion glow on the artwork: a gold glow sprite
        // behind the target card and the canvas beaker, fading
        // 0 → 0.7 → 0 over 0.9s, plus a pop on the target. The glow
        // lands before the confetti, so the artwork — not the particles
        // — is what lights up first.
        for node in [targetNode, canvasNode] as [BoardTubeNode] {
            let glow = SKSpriteNode(texture: NodeTextures.glow, color: UIColor(hex: 0xFFD60A),
                                    size: CGSize(width: node.tubeW * 1.4, height: node.tubeH * 1.4))
            glow.colorBlendFactor = 1
            glow.alpha = 0
            glow.position = node.position
            glow.zPosition = node.zPosition - 1
            addChild(glow)
            glow.run(.sequence([
                .fadeAlpha(to: 0.7, duration: 0.3),
                .fadeAlpha(to: 0, duration: 0.6),
                .removeFromParent(),
            ]))
        }
        targetNode.popTop()
        let e = SKEmitterNode()
        e.particleTexture = NodeTextures.softCircle
        e.numParticlesToEmit = 160
        e.particleBirthRate = 90
        e.particleLifetime = 2.6
        e.particleLifetimeRange = 0.8
        e.particlePositionRange = CGVector(dx: size.width, dy: 10)
        e.position = CGPoint(x: size.width / 2, y: size.height + 20)
        e.emissionAngle = -.pi / 2
        e.emissionAngleRange = 0.35
        e.particleSpeed = 240
        e.particleSpeedRange = 120
        e.yAcceleration = -260
        e.particleScale = 0.45
        e.particleScaleRange = 0.25
        e.particleAlpha = 1
        e.particleAlphaSpeed = -0.25
        e.particleRotationSpeed = 3
        e.particleRotationRange = 6
        let colors = palette.map { $0.skColor }
        e.particleColorSequence = SKKeyframeSequence(
            keyframeValues: colors,
            times: colors.indices.map { NSNumber(value: Double($0) / Double(max(colors.count - 1, 1))) })
        e.zPosition = 60
        addChild(e)
        run(.sequence([
            .wait(forDuration: 2.4),
            .run { e.removeFromParent() },
        ]), completion: { [weak self] in
            self?.engine?.celebrationFinished()
            completion()
        })
    }

    // MARK: - Particles

    private func burst(at pos: CGPoint, colors: [SKColor], count: Int,
                       speed: CGFloat, lifetime: CGFloat, scale: CGFloat) {
        let e = SKEmitterNode()
        e.particleTexture = NodeTextures.softCircle
        e.numParticlesToEmit = count
        e.particleBirthRate = CGFloat(count) / 0.15
        e.particleLifetime = lifetime
        e.particleLifetimeRange = lifetime * 0.4
        e.particleSpeed = speed
        e.particleSpeedRange = speed * 0.6
        e.emissionAngleRange = .pi * 2
        e.particleScale = scale
        e.particleScaleRange = scale * 0.5
        e.particleAlpha = 1
        e.particleAlphaSpeed = -1.2
        if colors.count == 1 {
            e.particleColor = colors[0]
        } else {
            e.particleColorSequence = SKKeyframeSequence(
                keyframeValues: colors,
                times: colors.indices.map { NSNumber(value: Double($0) / Double(max(colors.count - 1, 1))) })
        }
        e.particleBlendMode = .add
        e.position = pos
        e.zPosition = 50
        addChild(e)
        e.run(.sequence([.wait(forDuration: 1.4), .removeFromParent()]))
    }

    #if DEBUG
    private var regressionStarted = false

    var uiProbe: String {
        guard let engine, let view else { return "{}" }
        let centers = supplyNodes.map { node -> [Double] in
            let scenePoint = node.convert(CGPoint(x: 0, y: node.tubeH / 2), to: self)
            let point = view.convert(view.convert(scenePoint, from: self), to: nil)
            return [Double(point.x), Double(point.y)]
        }
        let values: [String: Any] = ["level": engine.levelNumber, "target": engine.level.target,
            "canvas": engine.canvasColors, "supply": engine.level.supplyColors,
            "centers": centers, "busy": engine.busy, "won": engine.won]
        guard let data = try? JSONSerialization.data(withJSONObject: values),
              let result = String(data: data, encoding: .utf8) else { return "{}" }
        return result
    }

    /// Drives the production engine and its real scene/animation queue. This
    /// validates integration, not UI tapping, live ads, purchases or a device.
    @MainActor
    private func runSceneRegression() async {
        struct Failure: Error { let message: String }
        var checks: [String] = []
        func check(_ condition: Bool, _ label: String) throws {
            guard condition else { throw Failure(message: label) }
            checks.append(label)
        }
        func settle() async throws {
            for _ in 0..<100 {
                if !animating && engine?.busy == false { return }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw Failure(message: "Animation queue did not settle")
        }
        var report: [String: Any] = [:]
        var liquidProbe: [String: Any] = [:]
        // DEBUG probe (liquid render diagnosis): describe a node subtree
        // (type, position, alpha, hidden, z, scale, shape fill + frame,
        // label text) three levels deep, so a missing liquid can be
        // distinguished from a misplaced or transparent one. Deliberately
        // avoids IUO access and exotic CGPath APIs: a probe must never
        // be the thing that kills the regression it is diagnosing.
        func describe(_ node: SKNode, depth: Int) -> [String: Any] {
            var d: [String: Any] = [
                "type": String(describing: type(of: node)),
                "name": node.name ?? "",
                "pos": [node.position.x, node.position.y],
                "alpha": node.alpha, "hidden": node.isHidden,
                "z": node.zPosition,
                "xScale": node.xScale, "yScale": node.yScale,
                "children": node.children.count,
            ]
            if let shape = node as? SKShapeNode {
                d["fill"] = shape.fillColor.description
                let f = shape.frame
                d["frame"] = [f.minX, f.minY, f.width, f.height]
            }
            if let label = node as? SKLabelNode { d["text"] = label.text ?? "" }
            if depth < 3 { d["kids"] = node.children.map { describe($0, depth: depth + 1) } }
            return d
        }
        func dumpLiquid() -> [String: Any] {
            var out: [String: Any] = [
                "visualCanvas": visualCanvas,
                "engineCanvas": engine?.canvasColors ?? [],
                "target": engine?.level.target ?? [],
            ]
            // Capture the IUO board nodes into plain optionals first:
            // touching a nil IUO traps, and a probe must not trap.
            let tNode: BoardTubeNode? = targetNode
            let cNode: BoardTubeNode? = canvasNode
            if let t = tNode as? TargetCardNode {
                out["targetNode"] = describe(t, depth: 0)
                out["targetBandLayer"] = describe(t.debugBandLayer(), depth: 0)
            }
            if let b = cNode as? BeakerNode {
                out["beakerNode"] = describe(b, depth: 0)
                out["beakerBandLayer"] = describe(b.debugBandLayer(), depth: 0)
                out["emptyTintHidden"] = b.debugEmptyTintHidden()
                let lf = b.debugLiquidFrame()
                out["liquidFrame"] = [lf.minX, lf.minY, lf.width, lf.height]
            }
            return out
        }
        do {
            guard let engine else { throw Failure(message: "Missing engine") }
            engine.restart()
            // Fill model (§B.1): unit-based fill — the interior height
            // is capacity unit heights, fills stack from the floor with
            // no gaps, and runs merge adjacent equal colors. (Epsilon,
            // not ==: the heights come from divisions, so adjacent
            // edges can differ by 1 ulp; a real gap is ~0.007+.)
            let interior = BatchOne.beakerInteriorRect()
            let unitH = interior.height / 6
            for j in 0..<6 {
                let fill = BatchOne.fillHeight(forUnits: j, capacity: 6)
                try check(abs(fill.height - CGFloat(j) * unitH) < 1e-9,
                          "Fill height is j unit heights")
                try check(abs(fill.minY - interior.minY) < 1e-9,
                          "Fill starts at the interior floor")
            }
            try check(abs(BatchOne.fillHeight(forUnits: 6, capacity: 6).height
                          - interior.height) < 1e-9,
                      "A full fill reaches the interior top")
            let merged = LiquidNode.runs(for: [3, 3, 2, 2, 2])
            try check(merged.count == 2 && merged[0].colorID == 3 && merged[0].units == 2
                      && merged[1].colorID == 2 && merged[1].units == 3,
                      "Adjacent equal colors merge into one run")
            try check(LiquidNode.runs(for: [0, 1, 0]).count == 3,
                      "Alternating colors stay separate runs")
            for j in 0..<5 {
                try check(abs(BatchOne.targetContiguousRect(band: j).maxY
                              - BatchOne.targetContiguousRect(band: j + 1).minY) < 1e-9,
                          "Target rows share boundaries")
            }
            try check(abs(BatchOne.targetContiguousRect(band: 0).minX - 88.0 / 1024.0) < 1e-9,
                      "Target rows span the full card width")
            try check(abs(BatchOne.targetContiguousRect(band: 0).width - (936.0 - 88.0) / 1024.0) < 1e-9,
                      "Target rows span the full card width")
            // Absolute non-degeneracy: the integer-division bug zeroed
            // both interior rects while every relative check above still
            // passed (0 == 0). These pin the real fractions, so a
            // zeroed rect can never pass again. The beaker values follow
            // the delivered 1122x1402 hero beaker (measured Dec 10):
            // interior x [95,1027], y [360,1075] in image coords.
            let beakerInterior = BatchOne.beakerInteriorRect()
            try check(beakerInterior.width > 0.5 && beakerInterior.height > 0.5,
                      "Beaker interior is non-degenerate")
            try check(abs(beakerInterior.minX - 95.0 / 1122.0) < 1e-9
                      && abs(beakerInterior.minY - (1402.0 - 1075.0) / 1402.0) < 1e-9,
                      "Beaker interior sits at the measured offset")
            let targetInterior = BatchOne.targetInteriorRect()
            try check(targetInterior.width > 0.5 && targetInterior.height > 0.5,
                      "Target interior is non-degenerate")
            try check(abs(targetInterior.minX - 88.0 / 1024.0) < 1e-9
                      && abs(targetInterior.minY - (1024.0 - 872.0) / 1024.0) < 1e-9,
                      "Target interior sits at the measured offset")
            let first = engine.level.target[0]
            engine.tapSupply(engine.level.supplyColors.firstIndex(of: first)!)
            try check(engine.busy, "Pour locks input during animation")
            engine.tapSupply(0)
            try check(engine.canvasUnitCount == 1, "Rapid second tap does not pour")
            try await settle()
            try check(visualCanvas == engine.canvasColors, "Animated canvas matches rules")
            liquidProbe = dumpLiquid()
            // Persist the probe on its own file immediately: if anything
            // later in the regression (or the final report's JSON write)
            // fails, the probe is still on disk for the smoke script to
            // collect, instead of vanishing with the whole run.
            if let probeData = try? JSONSerialization.data(withJSONObject: liquidProbe, options: .prettyPrinted) {
                let probeURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("liquid-probe.json")
                try? probeData.write(to: probeURL, options: .atomic)
            }
            engine.undo()
            try await settle()
            try check(visualCanvas.isEmpty && engine.canUndo == false, "Undo redraws empty canvas")
            let wrong = engine.level.supplyColors.first { $0 != first }!
            engine.tapSupply(engine.level.supplyColors.firstIndex(of: wrong)!)
            try await settle()
            _ = engine.revealHint()
            try await settle()
            try check(engine.hintText.contains("Undo"), "Wrong-band hint explains undo")
            let oldSize = size
            size = CGSize(width: 320, height: 480)
            try check(engine.canvasColors == [wrong] && visualCanvas == [wrong], "Resize preserves canvas")
            try check(canvasNode.position.y + canvasNode.tubeH + 26 < size.height - 50,
                      "Small-screen board clears header")
            try check(supplyNodes.count == engine.level.supplyColors.count, "Resize does not duplicate tubes")
            try check(supplyNodes.allSatisfy { $0.tubeW - 26 >= 12 }, "Small-screen supply paint remains visible")
            size = oldSize
            engine.restart()
            for color in engine.level.target {
                engine.tapSupply(engine.level.supplyColors.firstIndex(of: color)!)
                try await settle()
            }
            try check(engine.won && engine.showWinOverlay && engine.lastStars == 3,
                      "Animated solution reaches three-star win overlay")
            engine.restart()
            reduceMotion = true
            for color in engine.level.target {
                engine.tapSupply(engine.level.supplyColors.firstIndex(of: color)!)
            }
            try check(engine.won && engine.showWinOverlay && !engine.busy,
                      "Reduced-motion solution finishes without animation lock")
            report = ["status": "passed", "checks": checks, "liquidProbe": liquidProbe,
                      "scope": "production engine and SpriteKit integration; not UI taps or live commerce"]
        } catch {
            report = ["status": "failed", "checks": checks, "error": String(describing: error),
                      "liquidProbe": liquidProbe,
                      "scenePaused": isPaused, "viewPaused": view?.isPaused ?? true,
                      "applicationState": UIApplication.shared.applicationState.rawValue,
                      "hasWindow": view?.window != nil, "children": children.count,
                      "sceneSize": [size.width, size.height], "queueCount": eventQueue.count,
                      "animating": animating]
        }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("scene-regression.json")
        // Fallback: if the full report (with the probe) will not
        // serialize, write it without the probe rather than writing
        // nothing — a missing file fails the whole CI run.
        if let data = try? JSONSerialization.data(withJSONObject: report, options: .prettyPrinted) {
            try? data.write(to: url, options: .atomic)
        } else {
            var slim = report
            slim.removeValue(forKey: "liquidProbe")
            if let data = try? JSONSerialization.data(withJSONObject: slim, options: .prettyPrinted) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
    #endif
}
