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
    /// All NodeTextures caches share one lock and a bound (r4 D6):
    /// they are mutated from the SpriteKit scene and SwiftUI view
    /// bodies, and Mix Lab custom blends reach them with arbitrary
    /// colors (~128 KB retained per blend, unbounded, before).
    /// Generation happens outside the lock; eviction is wholesale
    /// at capacity (working set ≪ cap).
    /// Lock-boxed bounded cache: the dictionary is only ever
    /// touched under the box's lock (a plain static var read at a
    /// call site would race the mutation it is meant to guard).
    private final class BoundedCache<T> {
        private let lock = NSLock()
        private var values: [String: T] = [:]
        func get(_ key: String) -> T? {
            lock.lock(); defer { lock.unlock() }
            return values[key]
        }
        func set(_ key: String, _ value: T) {
            lock.lock(); defer { lock.unlock() }
            if values.count >= 48 { values.removeAll() }
            values[key] = value
        }
    }

    private static let liquidFillCache = BoundedCache<SKTexture>()

    static func liquidFill(highlight: UIColor, body: UIColor, shadow: UIColor) -> SKTexture {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        highlight.getRed(&r, green: &g, blue: &b, alpha: &a)
        let hKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        body.getRed(&r, green: &g, blue: &b, alpha: &a)
        let bKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        shadow.getRed(&r, green: &g, blue: &b, alpha: &a)
        let sKey = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        let key = "\(hKey)|\(bKey)|\(sKey)"
        if let hit = liquidFillCache.get(key) { return hit }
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
        liquidFillCache.set(key, texture)
        return texture
    }

    /// Wet-paint band material (Dec 11 material code lane): the
    /// PaintMaterial field rendered per pixel — vertical value ramp
    /// (bright top → deep bottom), horizontal cylinder, gloss column
    /// at u≈0.20, chromatic hue drift. Replaces the flat-body texture
    /// whose gradient stops 0.14/0.80 were both the body, leaving
    /// 50–56% of every band one RGB value with zero vertical ramp
    /// (r3 reviews, sampled). The concept lights each band
    /// separately; the old "column lit once by a shared gloss stripe"
    /// model is retired — gloss is baked per band here, and
    /// LiquidNode no longer overlays a column stripe.
    /// 256×128, cached per body color; stretched to the run rect.
    private static let liquidBodyCache = BoundedCache<SKTexture>()
    private static let liquidImageCache = BoundedCache<UIImage>()

    /// Cache-only lookup (no generation): SwiftUI bodies use this
    /// so a cache miss never runs the 32,768-pixel field loop
    /// synchronously during layout (r4 D7).
    static func cachedLiquidMaterialImage(body: UIColor) -> UIImage? {
        liquidImageCache.get(colorKey(body))
    }

    /// The material as a UIImage (Mix Lab SwiftUI parity: the same
    /// pixels as the SpriteKit band, not a lookalike gradient).
    static func liquidMaterialImage(body: UIColor) -> UIImage {
        let key = colorKey(body)
        if let hit = liquidImageCache.get(key) { return hit }
        let base = bodyHSV(body)
        let img = fieldImage(width: 256, height: 128) { u, v in
            PaintMaterial.bandHSV(body: base, u: u, v: v)
        }
        liquidImageCache.set(key, img)
        return img
    }

    /// Off-main generation for SwiftUI: returns the cached image
    /// immediately on a hit, otherwise renders the field on a
    /// detached task and caches it.
    static func liquidMaterialImageAsync(body: UIColor) async -> UIImage {
        if let hit = cachedLiquidMaterialImage(body: body) { return hit }
        return await Task.detached(priority: .userInitiated) {
            liquidMaterialImage(body: body)
        }.value
    }

    static func liquidBody(body: UIColor, shadow: UIColor) -> SKTexture {
        // `shadow` is retained in the signature for call-site
        // stability; the field derives its own shadow side from the
        // body (the authored shadow hexes predate the saturation
        // re-grade and would grey the rim).
        let key = "material|\(colorKey(body))"
        if let hit = liquidBodyCache.get(key) { return hit }
        let texture = SKTexture(image: liquidMaterialImage(body: body))
        liquidBodyCache.set(key, texture)
        return texture
    }

    static func colorKey(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return "\(Int((r * 255).rounded()))-\(Int((g * 255).rounded()))-\(Int((b * 255).rounded()))"
    }

    static func bodyHSV(_ color: UIColor) -> PaintMaterial.HSV {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return PaintMaterial.rgbToHSV(r: Double(r), g: Double(g), b: Double(b))
    }

    /// Render an HSV field to an opaque sRGB image, row 0 = image
    /// top. `field(u, v)`: u left→right, v top→bottom.
    static func fieldImage(width: Int, height: Int,
                           field: (Double, Double) -> PaintMaterial.HSV) -> UIImage {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let v = (Double(y) + 0.5) / Double(height)
            for x in 0..<width {
                let u = (Double(x) + 0.5) / Double(width)
                let rgb = PaintMaterial.rgb255(from: field(u, v))
                let i = (y * width + x) * 4
                pixels[i] = UInt8(rgb.r); pixels[i + 1] = UInt8(rgb.g)
                pixels[i + 2] = UInt8(rgb.b); pixels[i + 3] = 255
            }
        }
        let cg = pixels.withUnsafeMutableBytes { buf -> CGImage? in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            return ctx.makeImage()
        }
        if let cg { return UIImage(cgImage: cg) }
        // Unreachable in practice; never crash the render path.
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
            .image { _ in }
    }

    /// Pour-stream material (Dec 11 material code lane): the
    /// PaintMaterial stream field rendered per pixel, 128 across ×
    /// 128 along. The texture's u axis runs along the sprite's width
    /// (u=1 on the screen-left / upper-left side once the quad
    /// rotates local +y along the flow); image top is downstream
    /// (t=1, at the splash), image bottom is at the bottle (t=0) —
    /// the quad's local +y lies along the flow. Each of the 28
    /// segment quads shows its own horizontal slice of this texture
    /// (PaintScene assigns SKTexture(rect:) slices), so the
    /// along-length shading is continuous instead of repeating per
    /// segment. Replaces the 1-D ramp whose 0.10…0.54 body plateau
    /// made 45% of the stream one RGB value (r3 reviews, sampled);
    /// the cross profile follows the locked concept's pale
    /// highlight on the LEFT third over a saturated darker right
    /// (see streamHSV). streamHSV u=0 is concept-left, but
    /// texture u=1 renders screen-left (quad rotation), so the
    /// field is fed 1 − u.
    private static let streamRampCache = BoundedCache<SKTexture>()

    static func streamRamp(body: UIColor) -> SKTexture {
        let key = "stream|\(colorKey(body))"
        if let hit = streamRampCache.get(key) { return hit }
        let base = bodyHSV(body)
        let img = fieldImage(width: 128, height: 128) { u, v in
            // v is image-top→bottom; downstream t is bottom→top.
            // u is flipped: texture u=1 renders screen-left, and
            // streamHSV u=0 is the concept-left highlight rim.
            PaintMaterial.streamHSV(body: base, u: 1 - u, t: 1 - v)
        }
        let texture = SKTexture(image: img)
        streamRampCache.set(key, texture)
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
            // Wet-paint material (Dec 11 material code lane): the
            // same PaintMaterial field texture as the landscape
            // column — vertical ramp, cylinder, gloss, hue drift.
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
