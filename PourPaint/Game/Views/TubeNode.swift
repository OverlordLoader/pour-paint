import SpriteKit
import UIKit

// MARK: - Procedural textures

/// All textures are generated in code: no image assets needed.
enum NodeTextures {
    /// Soft radial white circle: glows, droplets, particles, ambient bubbles.
    static let softCircle: SKTexture = {
        let s: CGFloat = 64
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: s, height: s))
        let img = renderer.image { ctx in
            let c = ctx.cgContext
            let colors = [UIColor(white: 1, alpha: 1).cgColor,
                          UIColor(white: 1, alpha: 0).cgColor]
            guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors as CFArray,
                                        locations: [0, 1]) else { return }
            c.drawRadialGradient(grad,
                                 startCenter: CGPoint(x: s / 2, y: s / 2), startRadius: 0,
                                 endCenter: CGPoint(x: s / 2, y: s / 2), endRadius: s / 2,
                                 options: [])
        }
        return SKTexture(image: img)
    }()

    static let glow: SKTexture = softCircle

    /// Vertical gradient texture, stretched to fill the background.
    static func verticalGradient(top: UIColor, bottom: UIColor, height: Int = 64) -> SKTexture {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2, height: height))
        let img = renderer.image { ctx in
            let c = ctx.cgContext
            let colors = [top.cgColor, bottom.cgColor]
            guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors as CFArray,
                                        locations: [0, 1]) else { return }
            c.drawLinearGradient(grad,
                                 start: CGPoint(x: 0, y: 0),
                                 end: CGPoint(x: 0, y: CGFloat(height)),
                                 options: [])
        }
        return SKTexture(image: img)
    }

    /// Wet-paint material (V2 spec §4.2): a cached 3-stop vertical ramp
    /// (highlight top → body → shadow bottom) with horizontal cylinder
    /// shading (edges darker, right rim darkest) and a soft inner-left
    /// specular. Stretched to the run's rect, so the ramp spans the
    /// whole contiguous volume instead of one flat fill per band.
    /// Cached per triple — never re-rendered per frame.
    private static var liquidFillCache: [String: SKTexture] = [:]

    static func liquidFill(highlight: UIColor, body: UIColor, shadow: UIColor) -> SKTexture {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        highlight.getRed(&r, green: &g, blue: &b, alpha: &a)
        let hKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        body.getRed(&r, green: &g, blue: &b, alpha: &a)
        let bKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        shadow.getRed(&r, green: &g, blue: &b, alpha: &a)
        let sKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        let key = "\(hKey)|\(bKey)|\(sKey)"
        if let cached = liquidFillCache[key] { return cached }
        let s: CGFloat = 64
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: s, height: s))
        let img = renderer.image { ctx in
            let c = ctx.cgContext
            // Vertical 3-stop ramp: highlight → body → shadow.
            let vColors = [highlight.cgColor, body.cgColor, shadow.cgColor]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: vColors as CFArray,
                                     locations: [0, 0.45, 1]) {
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0),
                                     end: CGPoint(x: 0, y: s), options: [])
            }
            // Horizontal cylinder shading: left edge slightly dark,
            // bright center, right rim darkest.
            let hColors = [UIColor(white: 0, alpha: 0.16).cgColor,
                           UIColor(white: 0, alpha: 0).cgColor,
                           UIColor(white: 0, alpha: 0).cgColor,
                           UIColor(white: 0, alpha: 0.30).cgColor]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: hColors as CFArray,
                                     locations: [0, 0.25, 0.65, 1]) {
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0),
                                     end: CGPoint(x: s, y: 0), options: [])
            }
            // Soft inner-left specular: a vertical white streak with
            // a falloff top and bottom, not a hard rectangle.
            let specRect = CGRect(x: s * 0.14, y: s * 0.12, width: s * 0.09, height: s * 0.76)
            c.saveGState()
            c.addPath(CGPath(roundedRect: specRect, cornerWidth: specRect.width / 2,
                             cornerHeight: specRect.width / 2, transform: nil))
            c.clip()
            let specColors = [UIColor(white: 1, alpha: 0.05).cgColor,
                              UIColor(white: 1, alpha: 0.28).cgColor,
                              UIColor(white: 1, alpha: 0.05).cgColor]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: specColors as CFArray,
                                     locations: [0, 0.5, 1]) {
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: specRect.minY),
                                     end: CGPoint(x: 0, y: specRect.maxY), options: [])
            }
            c.restoreGState()
        }
        let texture = SKTexture(image: img)
        liquidFillCache[key] = texture
        return texture
    }

    /// Flat-body liquid texture (Dec 10 Codex+Claude pass): horizontal
    /// cylinder shading ONLY — soft dark edges, plain body center —
    /// with NO vertical ramp. The old liquidFill's 3-stop vertical
    /// ramp lit every run separately, so the stack read as separate
    /// pills with a dark hairline between them. The column is now lit
    /// ONCE by the shared gloss stripe in LiquidNode.column, and each
    /// run is a flat body. The portrait TubeNode keeps liquidFill.
    ///
    /// Dec 10 color lane: the edge shading is COLORED, not black.
    /// The old texture darkened the edges with black alpha (the
    /// shadow argument only fed the cache key — its RGB was never
    /// drawn), so band edges greyed toward the glass. Now the left
    /// edge is the body at 0.88× value, the center ~66% is the pure
    /// body (a center sample reads the palette hex exactly), and
    /// the right rim rolls into the authored shadow color — the
    /// concept's bands keep saturated color to their edges.
    private static var liquidBodyCache: [String: SKTexture] = [:]

    static func liquidBody(body: UIColor, shadow: UIColor) -> SKTexture {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        body.getRed(&r, green: &g, blue: &b, alpha: &a)
        let bKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        shadow.getRed(&r, green: &g, blue: &b, alpha: &a)
        let sKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        let key = "body|\(bKey)|\(sKey)"
        if let cached = liquidBodyCache[key] { return cached }
        let s: CGFloat = 64
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: s, height: s))
        let img = renderer.image { ctx in
            let c = ctx.cgContext
            let stops: [(CGFloat, UIColor)] = [
                (0.00, body.adjusted(valueScale: 0.88)),
                (0.14, body),
                (0.80, body),
                (1.00, shadow),
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: stops.map { $0.1.cgColor } as CFArray,
                                     locations: stops.map { $0.0 }) {
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0),
                                     end: CGPoint(x: s, y: 0), options: [])
            }
        }
        let texture = SKTexture(image: img)
        liquidBodyCache[key] = texture
        return texture
    }

    /// Soft-edged column gloss (Dec 10 color lane): white with
    /// HORIZONTAL falloff (alpha 0 at both edges, peak center) and
    /// a vertical fade (bright top, 0.35× at the bottom). The old
    /// gloss was a verticalGradient sprite — it faded top-to-bottom
    /// only, so its left and right edges were hard lines cutting
    /// through every band (measured x 439.8–474.6 in the settled
    /// capture, visible as a rectangle through the paint). The
    /// concept's gloss is a soft spindle on the glass.
    static let glossStripe: SKTexture = {
        let s: CGFloat = 64
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: s, height: s))
        let img = renderer.image { ctx in
            let c = ctx.cgContext
            // Horizontal profile: 0 → peak → 0.
            let hColors = [UIColor(white: 1, alpha: 0).cgColor,
                           UIColor(white: 1, alpha: 0.30).cgColor,
                           UIColor(white: 1, alpha: 0).cgColor]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: hColors as CFArray,
                                     locations: [0, 0.5, 1]) {
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0),
                                     end: CGPoint(x: s, y: 0), options: [])
            }
            // Vertical fade multiplied in: full at the image top
            // (the liquid surface), 0.35× at the bottom.
            c.setBlendMode(.destinationIn)
            let vColors = [UIColor(white: 1, alpha: 1).cgColor,
                           UIColor(white: 1, alpha: 0.35).cgColor]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: vColors as CFArray,
                                     locations: [0, 1]) {
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0),
                                     end: CGPoint(x: 0, y: s), options: [])
            }
        }
        return SKTexture(image: img)
    }()

    /// 1-D cross-stream gradient ramp for the pour stream: ONE smooth
    /// gradient across the flow, replacing the seven hard-edged
    /// nested strips, which could never read as a gradient no matter
    /// how they were rebalanced. The texture's u axis runs along the
    /// sprite's width; the sprite is rotated so its width lies across
    /// the flow, u=1 on the light (upper-left) side. Cached per body
    /// color; the image is 128×8, stretched along the quad's length,
    /// constant there.
    ///
    /// Dec 10 color lane — profile rebuilt to the concept's measured
    /// transect (median saturation 95%, pale coverage ~16% where
    /// pale = S<60% and V>90%; the old ramp measured median 63%,
    /// pale 46%, with 58% of its width at S≤0.53 and nothing darker
    /// than V≈0.69 — pale by construction, no saturated edge to
    /// give the ribbon volume). Now: saturated dark rims at both
    /// edges (body at 0.55–0.65× value, saturation kept), broad
    /// body, and a NARROW pale core left of center (~17% of width
    /// under the pale definition). All stops derive from the body
    /// in HSV, so every pigment keeps its identity across the flow.
    private static var streamRampCache: [String: SKTexture] = [:]

    static func streamRamp(body: UIColor) -> SKTexture {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        body.getRed(&r, green: &g, blue: &b, alpha: &a)
        let key = "ramp|\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        if let cached = streamRampCache[key] { return cached }
        let rimFar = body.adjusted(valueScale: 0.55)
        let rimLight = body.adjusted(valueScale: 0.65)
        // Bright shoulder into the core: still saturated (S≈0.73 for
        // a 0.97 body), value lifted toward the surface light.
        let bright = body.adjusted(saturationScale: 0.75, valueScale: 1.12)
        // Pale core: the narrow specular thread. S 0.42 at full
        // value, hue kept — pale cyan, never white.
        var h: CGFloat = 0, s0: CGFloat = 0, v0: CGFloat = 0, a0: CGFloat = 0
        body.getHue(&h, saturation: &s0, brightness: &v0, alpha: &a0)
        let core = UIColor(hue: h, saturation: 0.42, brightness: 1, alpha: 1)
        let stops: [(CGFloat, UIColor)] = [
            (0.00, rimFar), (0.10, body), (0.54, body),
            (0.62, bright), (0.70, core), (0.78, core),
            (0.86, bright), (0.93, body), (1.00, rimLight),
        ]
        let s: CGFloat = 128
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: s, height: 8))
        let img = renderer.image { ctx in
            let c = ctx.cgContext
            let colors = stops.map { $0.1.cgColor }
            let locations = stops.map { $0.0 }
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: colors as CFArray,
                                     locations: locations) {
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0),
                                     end: CGPoint(x: s, y: 0), options: [])
            }
        }
        let texture = SKTexture(image: img)
        streamRampCache[key] = texture
        return texture
    }
}

// MARK: - Board tube base

/// Common board-tube interface: origin at the bottom-center, a fixed size,
/// and the render/juice methods the scene drives. TubeNode (procedural
/// glass) and the Batch 1 art nodes (target card, beaker, supply tube)
/// share it, so the scene, the regression probe, and the UI tests treat
/// them alike. Subclasses override render/popTop/flash/tilt as needed;
/// the defaults are no-ops except shake, which works for any node.
class BoardTubeNode: SKNode {
    let index: Int
    let tubeW: CGFloat
    let tubeH: CGFloat
    private var home: CGPoint = .zero

    init(index: Int, tubeW: CGFloat, tubeH: CGFloat) {
        self.index = index
        self.tubeW = tubeW
        self.tubeH = tubeH
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    var homePosition: CGPoint {
        get { home }
        set { home = newValue; position = newValue }
    }

    /// Rebuild the liquid bands from model state (color ids, bottom -> top).
    func render(_ bands: [Int], palette: [GameColor]) {}

    /// Juicy pop when new liquid lands.
    func popTop() {}

    /// Flash the tube to draw attention (used for the "reveal next band" hint).
    func flash(duration: TimeInterval = 1.4) {}

    /// Tip toward the destination tube while pouring.
    func tilt(angle: CGFloat) {}

    func untilt() { tilt(angle: 0) }

    /// Wiggle for an illegal move. Net displacement is zero.
    func shake() {
        removeAction(forKey: "shake")
        let shake = SKAction.sequence([
            .moveBy(x: -10, y: 0, duration: 0.05),
            .moveBy(x: 20, y: 0, duration: 0.08),
            .moveBy(x: -14, y: 0, duration: 0.06),
            .moveBy(x: 4, y: 0, duration: 0.05),
        ])
        run(shake, withKey: "shake")
    }
}

// MARK: - Tube node

/// One paint tube. Origin is at the bottom-center of the tube.
/// Renders a stack of color-id bands, bottom -> top.
final class TubeNode: BoardTubeNode {
    let segH: CGFloat
    let capacity: Int
    /// Equipped cosmetics (Package A, MATCH 5). Defaults keep the classic look.
    let style: Cosmetic
    let finish: Cosmetic

    private var liquidLayer: SKNode!
    private var glowNode: SKSpriteNode!
    private var stripeNode: SKShapeNode!

    init(index: Int, tubeW: CGFloat, segH: CGFloat, capacity: Int,
         style: Cosmetic = Cosmetics.tubeStyles[0],
         finish: Cosmetic = Cosmetics.finishes[0]) {
        self.segH = segH
        self.capacity = capacity
        self.style = style
        self.finish = finish
        super.init(index: index, tubeW: tubeW, tubeH: segH * CGFloat(capacity) + 30)
        buildGlass()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func buildGlass() {
        let w = tubeW
        let h = tubeH

        // Selection glow, hidden by default.
        glowNode = SKSpriteNode(texture: NodeTextures.glow, color: .white,
                                size: CGSize(width: w * 2.4, height: h * 1.2))
        glowNode.colorBlendFactor = 1
        glowNode.alpha = 0
        glowNode.position = CGPoint(x: 0, y: h / 2)
        glowNode.zPosition = -1
        addChild(glowNode)

        // Glass body. The stroke follows the equipped tube style.
        let glass = SKShapeNode(rect: CGRect(x: -w / 2, y: 0, width: w, height: h),
                                cornerRadius: w * 0.28)
        glass.fillColor = UIColor(white: 1, alpha: style.id == "tube-frosted" ? 0.22 : 0.08)
        glass.strokeColor = UIColor(hex: style.primaryHex)
            .withAlphaComponent(style.id == "tube-classic" ? 0.55 : 0.85)
        glass.lineWidth = style.id == "tube-neon" ? 8 : 6
        glass.zPosition = 10
        addChild(glass)

        // Decorative rim in the style's accent color (gold, galaxy, rainbow).
        if style.id == "tube-golden" || style.id == "tube-galaxy" || style.id == "tube-rainbow" {
            let rim = SKShapeNode(ellipseOf: CGSize(width: w, height: 12))
            rim.position = CGPoint(x: 0, y: h)
            rim.fillColor = UIColor(hex: style.secondaryHex)
            rim.strokeColor = .clear
            rim.zPosition = 12
            addChild(rim)
        }

        // Specular stripe on the glass (hidden for the matte finish).
        let stripe = SKShapeNode(rect: CGRect(x: -w / 2 + 10, y: 16, width: 8, height: h - 32),
                                 cornerRadius: 4)
        stripe.fillColor = UIColor(white: 1, alpha: 0.20)
        stripe.strokeColor = .clear
        stripe.zPosition = 11
        stripe.isHidden = finish.id == "finish-matte"
        stripeNode = stripe
        addChild(stripe)

        // Liquids, clipped to the tube interior.
        let crop = SKCropNode()
        let mask = SKShapeNode(rect: CGRect(x: -w / 2 + 11, y: 11, width: w - 22, height: h - 22),
                               cornerRadius: w * 0.22)
        mask.fillColor = .white
        mask.strokeColor = .clear
        crop.maskNode = mask
        crop.zPosition = 5
        liquidLayer = SKNode()
        crop.addChild(liquidLayer)
        addChild(crop)
    }

    /// Rebuild the liquid bands from model state (color ids, bottom -> top).
    /// Contiguous volumes (V2 spec §4.2): each band fills its full row
    /// height with square corners — the tube's rounded mask clips the
    /// outer corners — so adjacent bands share a boundary instead of
    /// reading as separate pills with gaps. One free top meniscus.
    override func render(_ bands: [Int], palette: [GameColor]) {
        liquidLayer.removeAllChildren()
        let w = tubeW
        for (i, colorId) in bands.enumerated() {
            let color = palette[colorId % palette.count]
            let y = 13 + CGFloat(i) * segH
            // Wet-paint material (Dec 10 color lane): the same
            // liquidBody texture as the landscape column — pure body
            // center, colored cylinder edges. The old liquidFill
            // vertical highlight ramp washed every portrait band.
            let seg = SKSpriteNode(texture: NodeTextures.liquidBody(body: color.skColor,
                                                                     shadow: color.shadowSK),
                                   size: CGSize(width: w - 26, height: segH))
            seg.position = CGPoint(x: 0, y: y + segH / 2)
            if finish.id == "finish-matte" { seg.alpha = 0.92 }
            if finish.id == "finish-neon" {
                let glow = SKSpriteNode(texture: NodeTextures.softCircle, color: color.skColor,
                                        size: CGSize(width: (w - 26) * 1.15, height: segH * 2.2))
                glow.colorBlendFactor = 1
                glow.alpha = 0.45
                glow.position = CGPoint(x: 0, y: y + segH / 2)
                glow.zPosition = -1
                liquidLayer.addChild(glow)
            }
            liquidLayer.addChild(seg)
            if finish.id == "finish-glitter" {
                let sparkles: [(CGFloat, CGFloat)] = [(-0.22, 0.3), (0.18, 0.55), (0.0, 0.75)]
                for (dx, dy) in sparkles {
                    let dot = SKSpriteNode(texture: NodeTextures.softCircle, color: .white,
                                           size: CGSize(width: 7, height: 7))
                    dot.colorBlendFactor = 1
                    dot.position = CGPoint(x: w * dx, y: y + segH * dy)
                    dot.zPosition = 2
                    liquidLayer.addChild(dot)
                }
            }
            let mark = SKLabelNode(fontNamed: "AvenirNext-Bold")
            mark.text = String(colorId + 1)
            mark.fontSize = min(16, segH * 0.55)
            let channels = [16, 8, 0].map { shift -> Double in
                let value = Double((color.hex >> shift) & 0xFF) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let luminance = 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
            mark.fontColor = luminance > 0.179 ? .black : .white
            mark.verticalAlignmentMode = .center
            mark.position = CGPoint(x: 0, y: y + segH / 2)
            mark.zPosition = 2
            // Numerals only in color-ID accessibility mode (§4.2 default:
            // color-first). The portrait TubeNode path is the same rule.
            if ProgressStore.shared.colorIDsEnabled {
                liquidLayer.addChild(mark)
            }
            if i == bands.count - 1 && finish.id != "finish-matte" {
                // Pigmented liquid surface on the top band (Dec 10
                // color lane — surfaceSK, not the near-white lightSK).
                let surface = SKShapeNode(ellipseOf: CGSize(width: w - 32, height: 15))
                surface.position = CGPoint(x: 0, y: y + segH - 5)
                surface.fillColor = color.surfaceSK
                surface.strokeColor = .clear
                surface.alpha = 0.95
                liquidLayer.addChild(surface)
            }
        }
    }

    func setSelected(_ selected: Bool) {
        removeAction(forKey: "lift")
        let lift = SKAction.moveTo(y: homePosition.y + (selected ? 16 : 0), duration: 0.18)
        lift.timingMode = .easeInEaseOut
        run(lift, withKey: "lift")
        glowNode.removeAction(forKey: "glowfade")
        glowNode.run(.fadeAlpha(to: selected ? 0.45 : 0, duration: 0.2), withKey: "glowfade")
    }

    /// Flash the tube to draw attention (used for the "reveal next band" hint).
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

    /// Juicy pop when new liquid lands.
    override func popTop() {
        liquidLayer.removeAction(forKey: "pop")
        liquidLayer.setScale(1.0)
        let pop = SKAction.sequence([
            .scale(to: 1.08, duration: 0.10),
            .scale(to: 1.0, duration: 0.16),
        ])
        pop.timingMode = .easeInEaseOut
        liquidLayer.run(pop, withKey: "pop")
    }

    /// Tip toward the destination tube while pouring.
    override func tilt(angle: CGFloat) {
        removeAction(forKey: "tilt")
        let a = SKAction.rotate(toAngle: angle, duration: 0.18)
        a.timingMode = .easeInEaseOut
        run(a, withKey: "tilt")
    }
}
