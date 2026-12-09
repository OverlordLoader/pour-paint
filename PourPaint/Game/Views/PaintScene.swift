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
        if ProcessInfo.processInfo.arguments.contains("--smoke-pour"),
           smokePourStepsRemaining == 0, !reduceMotion {
            // Mid-pour capture: pour the first three target bands and
            // freeze the third mid-pour (stream + splash visible).
            smokePourStepsRemaining = 3
            run(.sequence([.wait(forDuration: 0.6), .run { [weak self] in self?.smokePourNext() }]))
        }
        if ProcessInfo.processInfo.arguments.contains("--scene-regression"), !regressionStarted {
            regressionStarted = true
            Task { @MainActor in await runSceneRegression() }
        }
        #endif
    }

    /// DEBUG smoke only: pour the next solution band. The third pour is
    /// held mid-pour so the screenshot catches liquid in flight.
    private func smokePourNext() {
        guard let engine, smokePourStepsRemaining > 0, !engine.won, !engine.busy else { return }
        smokePourStepsRemaining -= 1
        if smokePourStepsRemaining == 0 { holdNextPour = true }
        let next = engine.level.target[min(engine.canvas.count, engine.level.target.count - 1)]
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
        buildBackground()
        buildBoard()
        if let engine {
            visualCanvas = engine.canvas
            renderAll()
        }
        if !reduceMotion { startAmbientBubbles() }
        engine?.setBusy(false)
        if engine?.won == true { engine?.celebrationFinished() }
    }

    // MARK: - Background

    private func buildBackground() {
        // Batch 1 starfield as the base (aspect-fill, no distortion),
        // with the equipped background's gradient over it at half
        // strength — the review's "lower its contrast" — so the bright
        // nebula stays visible but never fights the paint.
        if let tex = BatchOne.starfieldTexture() {
            let imageAspect = tex.size().width / max(tex.size().height, 1)
            let sceneAspect = size.width / max(size.height, 1)
            let scale = sceneAspect > imageAspect
                ? size.width / tex.size().width
                : size.height / tex.size().height
            let field = SKSpriteNode(texture: tex,
                                     size: CGSize(width: tex.size().width * scale,
                                                  height: tex.size().height * scale))
            field.position = CGPoint(x: size.width / 2, y: size.height / 2)
            field.zPosition = -11
            addChild(field)
        }
        // Equipped background (Package A, MATCH 5) drives the gradient.
        let bg = RetentionStore.shared.equippedBackground
        let tex = NodeTextures.verticalGradient(top: UIColor(hex: bg.primaryHex),
                                                bottom: UIColor(hex: bg.secondaryHex))
        let bgNode = SKSpriteNode(texture: tex, size: CGSize(width: size.width, height: size.height + 2))
        bgNode.position = CGPoint(x: size.width / 2, y: size.height / 2)
        bgNode.zPosition = -10
        bgNode.alpha = 0.5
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

    private func startAmbientBubbles() {
        for _ in 0..<10 {
            let b = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                 size: CGSize(width: 26, height: 26))
            b.colorBlendFactor = 1
            b.alpha = 0.10
            b.position = CGPoint(x: CGFloat.random(in: 0...size.width),
                                 y: CGFloat.random(in: 0...size.height))
            b.zPosition = -8
            addChild(b)
            let drift = SKAction.sequence([
                .moveBy(x: CGFloat.random(in: -40...40),
                        y: CGFloat.random(in: 60...140),
                        duration: Double.random(in: 6...10)),
                .fadeAlpha(to: 0, duration: 1.0),
                .run { [weak b, weak self] in
                    b?.position = CGPoint(x: CGFloat.random(in: 0...(self?.size.width ?? 300)), y: -30)
                    b?.alpha = 0.10
                },
            ])
            b.run(.repeatForever(drift))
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

    /// Landscape board (design review, Dec 9): a compact target card at
    /// the top-left (~20% of width), the beaker as the hero in the center
    /// (~40-50% of screen height), and the paint palette in a bottom tray
    /// (one row to six supplies, two rows beyond). The pour-order hint
    /// strip sits above the tray; the side panel (quest, streak, coins)
    /// stays, per Henry's Dec 9 decision. The SwiftUI HUD covers the top
    /// ~58pt, so art stays below it.
    private func buildBoardLandscape(tubeStyle: Cosmetic, paintFinish: Cosmetic) {
        guard let engine else { return }
        let topLimit = size.height - 58
        let n = engine.level.supplyColors.count
        let rows = n <= 5 ? 1 : 2
        let cols = (n + rows - 1) / rows
        // Tray: one row to five supplies, two rows at six and beyond
        // (six supplies = two rows of three, per the design review's
        // advanced layout).
        let imageSize: CGFloat = rows == 1 ? 56 : 44
        let pillH: CGFloat = rows == 1 ? 14 : 12
        let nodeH = imageSize + pillH
        let trayH: CGFloat = rows == 1 ? nodeH : nodeH * 2 + 8
        let trayGap: CGFloat = 8
        let trayW = CGFloat(cols) * imageSize + CGFloat(max(0, cols - 1)) * trayGap
        var x = (size.width - trayW) / 2 + imageSize / 2
        var y: CGFloat = 0
        for row in 0..<rows {
            for col in 0..<cols {
                let i = row * cols + col
                guard i < n else { break }
                let color = engine.level.supplyColors[i]
                let node = SupplyTubeNode(index: i, colorId: color,
                                          imageSize: imageSize, pillH: pillH,
                                          finish: paintFinish)
                node.homePosition = CGPoint(x: x, y: y)
                addChild(node)
                supplyNodes.append(node)
                x += imageSize + trayGap
            }
            x = (size.width - trayW) / 2 + imageSize / 2
            y += nodeH + 8
        }

        // Board area: above the hint strip, below the HUD. The beaker and
        // the target card sit on the same baseline, labels above them.
        let boardBottom = trayH + 36
        let boardH = topLimit - boardBottom
        let labelOffset: CGFloat = 22

        // Target artwork card (left, compact, ~20% of screen width).
        let cardSide = min(130, max(80, boardH - 31))
        targetNode = TargetCardNode(side: cardSide, finish: paintFinish)
        targetNode.homePosition = CGPoint(x: 12 + cardSide / 2, y: boardBottom)
        addChild(targetNode)
        addLabel("TARGET", at: CGPoint(x: targetNode.position.x,
                                       y: targetNode.position.y + targetNode.tubeH + labelOffset))

        // Player canvas beaker (center, the hero: ~40-50% of height).
        let beakerH = min(180, max(90, boardH - 31))
        let beakerW = beakerH * 512 / 768
        canvasNode = BeakerNode(width: beakerW, height: beakerH, finish: paintFinish)
        canvasNode.homePosition = CGPoint(x: size.width * 0.54, y: boardBottom)
        addChild(canvasNode)
        addLabel("YOUR CANVAS", at: CGPoint(x: canvasNode.position.x,
                                            y: canvasNode.position.y + canvasNode.tubeH + labelOffset))
    }

    /// Pour-order hint strip above the tray: the target bands in pour
    /// order (left -> right = bottom -> top), the next band ringed in
    /// yellow, completed bands dimmed. Rebuilt on every state change so
    /// it always agrees with the target, the canvas, and the evaluator.
    private func renderHintStrip() {
        hintStrip?.removeFromParent()
        guard let engine else { return }
        let strip = SKNode()
        let n = engine.level.supplyColors.count
        let rows = n <= 5 ? 1 : 2
        let imageSize: CGFloat = rows == 1 ? 56 : 44
        let pillH: CGFloat = rows == 1 ? 14 : 12
        let trayH: CGFloat = rows == 1 ? imageSize + pillH : (imageSize + pillH) * 2 + 8
        let y = trayH + 4
        let target = engine.level.target
        let prefix = correctPrefixLength(canvas: engine.canvas, target: target)
        let chipW: CGFloat = 30
        let chipH: CGFloat = 16
        let gap: CGFloat = 4
        let label = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        label.text = "POUR ORDER"
        label.fontSize = 10
        label.fontColor = UIColor(white: 1, alpha: 0.6)
        label.horizontalAlignmentMode = .left
        label.verticalAlignmentMode = .center
        let labelW: CGFloat = 72
        let totalW = labelW + CGFloat(target.count) * chipW + CGFloat(max(0, target.count - 1)) * gap
        var cx = (size.width - totalW) / 2
        label.position = CGPoint(x: cx, y: y + 13)
        strip.addChild(label)
        cx += labelW
        for (j, colorId) in target.enumerated() {
            let center = CGPoint(x: cx + chipW / 2, y: y + 13)
            if let tex = BatchOne.bandTexture(for: colorId) {
                let chip = SKSpriteNode(texture: tex, size: CGSize(width: chipW, height: chipH))
                chip.position = center
                chip.zPosition = 1
                if j < prefix { chip.alpha = 0.35 }
                strip.addChild(chip)
            } else {
                let chip = SKShapeNode(rect: CGRect(x: center.x - chipW / 2, y: center.y - chipH / 2,
                                                    width: chipW, height: chipH), cornerRadius: 6)
                chip.fillColor = palette[colorId % palette.count].skColor
                chip.strokeColor = .clear
                chip.zPosition = 1
                if j < prefix { chip.alpha = 0.35 }
                strip.addChild(chip)
            }
            if j == prefix {
                let ring = SKShapeNode(rect: CGRect(x: center.x - chipW / 2 - 3, y: center.y - chipH / 2 - 3,
                                                    width: chipW + 6, height: chipH + 6), cornerRadius: 9)
                ring.fillColor = .clear
                ring.strokeColor = UIColor(hex: 0xFFD60A)
                ring.lineWidth = 2.5
                ring.zPosition = 2
                strip.addChild(ring)
            }
            let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
            mark.text = String(colorId + 1)
            mark.fontSize = 9
            mark.fontColor = BatchOneNodes.luminanceTextColor(for: palette[colorId % palette.count])
            mark.verticalAlignmentMode = .center
            mark.position = center
            mark.zPosition = 3
            if j < prefix { mark.alpha = 0.35 }
            strip.addChild(mark)
            cx += chipW + gap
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
        label.fontSize = 14
        label.fontColor = UIColor(white: 1, alpha: 0.65)
        label.position = pos
        label.zPosition = 30
        addChild(label)
    }

    private func renderAll() {
        guard let engine else { return }
        targetNode.render(engine.level.target, palette: palette)
        canvasNode.render(visualCanvas, palette: palette)
        for (i, node) in supplyNodes.enumerated() {
            let color = engine.level.supplyColors[i]
            node.render(Array(repeating: color, count: 4), palette: palette)
        }
        renderHintStrip()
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
            if let engine { visualCanvas = engine.canvas }
            renderAll()
            if case .levelWon = event { engine?.celebrationFinished() }
            engine?.setBusy(false)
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
            if let engine { visualCanvas = engine.canvas }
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
        // Keep the pour-order strip honest after every event (undo,
        // hint, win) — the canvas may have changed without a pour.
        renderHintStrip()
        if eventQueue.isEmpty {
            engine?.setBusy(false)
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

    /// The pour: Lift -> Tilt -> Pour -> Settle. The supply tube rises
    /// from the tray, moves toward the beaker as the tilted pouring tube,
    /// and a thick curved stream connects it to the beaker. The fresh
    /// band grows in the beaker (never a whole-beaker blend — layering
    /// only), with a meniscus, ripple, bubbles, and a soft wobble as it
    /// settles. The stream narrows as the pour finishes. Pour timing is
    /// ~0.8s, or ~0.4s with the fast-pour setting. Calm, no sparks.
    private func animatePour(supplyIndex: Int, color: Int, completion: @escaping () -> Void) {
        guard supplyIndex < supplyNodes.count,
              let engine else { completion(); return }
        let fromNode = supplyNodes[supplyIndex]
        let colorSK = palette[color % palette.count].skColor
        let total: TimeInterval = ProgressStore.shared.fastPour ? 0.4 : 0.8
        let liftDur = total * 0.15
        let moveDur = total * 0.22
        let pourDur = total * 0.45
        let settleDur = total * 0.18

        // The supply tube is bottomless: it tips, streams, and stays full.
        // During the pour the tray tube hides and the tilted pouring tube
        // (the same tube, tipped, liquid pooled at its mouth) takes its
        // place; the tray tube returns full when the pour settles.
        let startMouth = CGPoint(x: fromNode.position.x,
                                 y: fromNode.position.y + fromNode.tubeH / 2)
        let mouth = pourMouth()
        let landing = landingPoint()
        SoundManager.shared.play(.pour)
        Haptics.pour()

        // Tilted pouring tube (flipped so its mouth points down-left into
        // the beaker). Its anchor is the mouth, so the sprite's position
        // IS the mouth.
        guard let tiltedTex = BatchOne.tiltedTubeTexture(for: color) else {
            // Art missing: fall back to the old blob stream.
            animatePourFallback(supplyIndex: supplyIndex, color: color, completion: completion)
            return
        }
        let tilted = SKSpriteNode(texture: tiltedTex, size: CGSize(width: 64, height: 64))
        tilted.anchorPoint = BatchOne.tiltedMouthUnit
        tilted.xScale = -1
        tilted.position = startMouth
        tilted.zPosition = 25
        tilted.alpha = 0

        // Curved stream (flipped so it flows down-left). Its anchor is
        // the tip, so the sprite's position IS the source; it is sized
        // and rotated to reach the landing point.
        let stream: SKSpriteNode?
        if let streamTex = BatchOne.streamTexture(for: color) {
            let dx = landing.x - mouth.x
            let dy = landing.y - mouth.y
            let distance = max(40, hypot(dx, dy))
            let w = distance / 1.48
            let s = SKSpriteNode(texture: streamTex, size: CGSize(width: w, height: w * 2))
            s.anchorPoint = BatchOne.streamTipUnit
            s.xScale = -1
            s.position = mouth
            s.zPosition = 24
            let natural = atan2(BatchOne.streamVectorUnit.dy, BatchOne.streamVectorUnit.dx)
            let desired = atan2(dy, dx)
            s.zRotation = desired - natural
            s.alpha = 0
            stream = s
        } else {
            stream = nil
        }

        // Splash at the landing point.
        let splash: SKSpriteNode?
        if let splashTex = BatchOne.splashTexture(for: color) {
            let s = SKSpriteNode(texture: splashTex, size: CGSize(width: 90, height: 45))
            s.position = landing
            s.zPosition = 26
            s.alpha = 0
            splash = s
        } else {
            splash = nil
        }

        // Part A: lift, move to the beaker, stream + splash appear, the
        // band starts growing. The hold freezes here (DEBUG --smoke-pour):
        // tilted tube + stream + splash visible, band mid-rise.
        let lift = SKAction.sequence([
            .run { [weak self] in
                guard let self else { return }
                fromNode.run(.moveBy(x: 0, y: 10, duration: liftDur))
            },
            .wait(forDuration: liftDur),
            .run { [weak self] in
                guard let self else { return }
                fromNode.isHidden = true
                self.addChild(tilted)
                tilted.run(.fadeAlpha(to: 1, duration: 0.08))
            },
            .run { [weak self] in
                guard let self else { return }
                tilted.run(.move(to: mouth, duration: moveDur))
            },
            .wait(forDuration: moveDur),
            .run { [weak self] in
                guard let self else { return }
                if let stream { self.addChild(stream) }
                if let splash { self.addChild(splash) }
                stream?.run(.fadeAlpha(to: 1, duration: 0.08))
                splash?.run(.sequence([
                    .fadeAlpha(to: 1, duration: 0.08),
                    .scale(to: 1.08, duration: 0.12),
                    .scale(to: 1.0, duration: 0.12),
                ]))
                // The stream narrows as the pour finishes.
                stream?.run(.scaleX(to: -0.4, duration: pourDur))
                // The fresh band grows in the beaker.
                self.visualCanvas = engine.canvas
                // The pour-order strip tracks the canvas from the moment
                // the pour starts (the band counts as in), not only after
                // it settles — otherwise the ring never moves and the
                // completed bands never dim.
                self.renderHintStrip()
                if let beaker = self.canvasNode as? BeakerNode {
                    beaker.render(Array(self.visualCanvas.dropLast()), palette: self.palette)
                    beaker.landBand(colorId: color, palette: self.palette,
                                    bandIndex: self.visualCanvas.count - 1, duration: pourDur)
                } else {
                    self.canvasNode.render(self.visualCanvas, palette: self.palette)
                    self.canvasNode.popTop()
                }
                SoundManager.shared.play(.pop)
            },
            .wait(forDuration: pourDur * 0.55),
        ])
        run(lift) { [weak self] in
            guard let self else { completion(); return }
            if self.holdNextPour {
                // Freeze mid-pour for the smoke screenshot: the tilted
                // tube, the stream, and the splash stay visible, the band
                // finishes growing on its own. No completion — the engine
                // stays busy and the app is terminated after the shot.
                self.holdNextPour = false
                return
            }
            self.finishPour(stream: stream, splash: splash, fromNode: fromNode,
                            tilted: tilted, landing: landing, colorSK: colorSK,
                            settleDur: settleDur, completion: completion)
        }
    }

    /// Part B: the stream and tilted tube fade, the supply tube returns,
    /// and the landing settles (ripple, bubbles, droplets, wobble).
    private func finishPour(stream: SKSpriteNode?, splash: SKSpriteNode?,
                            fromNode: BoardTubeNode, tilted: SKSpriteNode,
                            landing: CGPoint, colorSK: SKColor,
                            settleDur: TimeInterval, completion: @escaping () -> Void) {
        // Ripple on the fresh surface.
        let ripple = SKShapeNode(ellipseOf: CGSize(width: 56, height: 12))
        ripple.position = landing
        ripple.fillColor = .clear
        ripple.strokeColor = colorSK.withAlphaComponent(0.7)
        ripple.lineWidth = 2
        ripple.zPosition = 27
        addChild(ripple)
        ripple.run(.sequence([
            .group([.scale(to: 1.6, duration: settleDur * 2),
                    .fadeAlpha(to: 0, duration: settleDur * 2)]),
            .removeFromParent(),
        ]))
        // Small bubbles that rise and disappear.
        for k in 0..<3 {
            let bubble = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                      size: CGSize(width: 7, height: 7))
            bubble.colorBlendFactor = 1
            bubble.alpha = 0.7
            bubble.position = CGPoint(x: landing.x + CGFloat(k - 1) * 12, y: landing.y + 4)
            bubble.zPosition = 27
            addChild(bubble)
            bubble.run(.sequence([
                .group([.moveBy(x: CGFloat(k - 1) * 6, y: 22, duration: 0.55),
                        .fadeAlpha(to: 0, duration: 0.55)]),
                .removeFromParent(),
            ]))
        }
        // Droplets splash at impact.
        for k in 0..<3 {
            let drop = SKSpriteNode(texture: NodeTextures.softCircle, color: colorSK,
                                    size: CGSize(width: 9, height: 9))
            drop.colorBlendFactor = 1
            drop.position = landing
            drop.zPosition = 27
            addChild(drop)
            let dx = CGFloat(k - 1) * 14
            drop.run(.sequence([
                .group([.moveBy(x: dx, y: 18, duration: 0.18),
                        .fadeAlpha(to: 0.9, duration: 0.18)]),
                .group([.moveBy(x: dx * 0.5, y: -22, duration: 0.22),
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
        // The stream and tilted tube leave; the supply tube returns full.
        stream?.run(.sequence([.fadeAlpha(to: 0, duration: settleDur), .removeFromParent()]))
        splash?.run(.sequence([.fadeAlpha(to: 0, duration: settleDur), .removeFromParent()]))
        tilted.run(.sequence([.fadeAlpha(to: 0, duration: settleDur), .removeFromParent()]))
        run(.sequence([
            .wait(forDuration: settleDur),
            .run { [weak fromNode] in
                fromNode?.isHidden = false
                fromNode?.run(.moveTo(y: fromNode?.homePosition.y ?? 0, duration: 0.12))
            },
            .wait(forDuration: 0.05),
        ]), completion: completion)
    }

    /// The tilted tube's mouth: just above the beaker's rim, slightly
    /// toward the tray, so the stream is visible in the air.
    private func pourMouth() -> CGPoint {
        CGPoint(x: canvasNode.position.x + 12,
                y: canvasNode.position.y + canvasNode.tubeH + 10)
    }

    /// The fresh paint's landing point: the current liquid surface.
    private func landingPoint() -> CGPoint {
        let cx = canvasNode.position.x
        if canvasNode is BeakerNode {
            let h = canvasNode.tubeH
            let count = visualCanvas.count
            let rect = BatchOne.beakerBandRect(band: max(0, count - 1))
            let unitY = count == 0 ? rect.minY : rect.maxY
            return CGPoint(x: cx, y: canvasNode.position.y + unitY * h)
        }
        // Portrait TubeNode fallback: top of the top band.
        let segH = (canvasNode as? TubeNode)?.segH ?? 40
        let y = 13 + CGFloat(max(0, visualCanvas.count)) * segH - 4
        return CGPoint(x: cx, y: canvasNode.position.y + max(y, 13))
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
                self.visualCanvas = engine.canvas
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

    private func animateHint(color: Int, completion: @escaping () -> Void) {
        guard let engine else { completion(); return }
        if let i = engine.level.supplyColors.firstIndex(of: color),
           i < supplyNodes.count {
            supplyNodes[i].flash()
        }
        run(.wait(forDuration: 0.6), completion: completion)
    }

    private func animateWin(stars: Int, completion: @escaping () -> Void) {
        SoundManager.shared.play(.win)
        Haptics.win()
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
            "canvas": engine.canvas, "supply": engine.level.supplyColors,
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
        do {
            guard let engine else { throw Failure(message: "Missing engine") }
            engine.restart()
            let first = engine.level.target[0]
            engine.tapSupply(engine.level.supplyColors.firstIndex(of: first)!)
            try check(engine.busy, "Pour locks input during animation")
            engine.tapSupply(0)
            try check(engine.canvas.count == 1, "Rapid second tap does not pour")
            try await settle()
            try check(visualCanvas == engine.canvas, "Animated canvas matches rules")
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
            try check(engine.canvas == [wrong] && visualCanvas == [wrong], "Resize preserves canvas")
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
            report = ["status": "passed", "checks": checks,
                      "scope": "production engine and SpriteKit integration; not UI taps or live commerce"]
        } catch {
            report = ["status": "failed", "checks": checks, "error": String(describing: error),
                      "scenePaused": isPaused, "viewPaused": view?.isPaused ?? true,
                      "applicationState": UIApplication.shared.applicationState.rawValue,
                      "hasWindow": view?.window != nil, "children": children.count,
                      "sceneSize": [size.width, size.height], "queueCount": eventQueue.count,
                      "animating": animating]
        }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("scene-regression.json")
        if let data = try? JSONSerialization.data(withJSONObject: report, options: .prettyPrinted) {
            try? data.write(to: url, options: .atomic)
        }
    }
    #endif
}
