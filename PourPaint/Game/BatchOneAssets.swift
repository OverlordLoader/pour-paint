import CoreImage
import SpriteKit
import SwiftUI
import UIKit

/// Batch 1 art (delivered Dec 8, 2026; wired Dec 9): the game's painted
/// artwork — starfield backdrop, glossy target card, glossy paint bands,
/// glass beaker, corked supply tubes, and the pour moment (tilted tube,
/// stream, splash).
///
/// The batch ships six hues, but the game palette has ten colors. A direct
/// file-per-color map would collide: Sky, Blueberry, and Lagoon would all
/// show the same blue band, and Mint would read as green. So the BAND,
/// STREAM, SPLASH, and TILTED TUBE are hue-rotated from the nearest base
/// hue to each game color's exact hue (CIHueAdjust, cached per color id):
/// the white gloss highlights have no saturation, so they stay white, and
/// every game color stays distinct. The SUPPLY TUBES are NOT rotated — the
/// rotation would recolor their tan corks — so they use the six named files
/// directly, and a number badge (the color id + 1, the same number the
/// bands carry) tells the colliding blues apart.
///
/// All accessors return nil when an asset is missing, so callers can fall
/// back to the procedural rendering instead of crashing.
enum BatchOne {
    // MARK: - Hue mapping

    /// Measured median hue (degrees) of each delivered band file.
    private static let baseHues: [String: CGFloat] = [
        "pink": 324, "blue": 195, "yellow": 53,
        "red": 357, "green": 109, "purple": 281,
    ]

    /// Nearest base hue file for each game color id (0-9), chosen by hue
    /// distance from the palette color. Blueberry (238) is equidistant
    /// from blue (195) and purple (281); it takes blue, the brighter base.
    private static let bandBase: [String] = [
        "red", "yellow", "yellow", "green", "blue",
        "blue", "blue", "purple", "pink", "blue",
    ]

    /// Hue (degrees) of a palette color, from its hex.
    private static func gameHue(for colorId: Int) -> CGFloat {
        let color = Palette.color(id: colorId)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(hex: color.hex).getHue(&hue, saturation: &saturation,
                                       brightness: &brightness, alpha: &alpha)
        return hue * 360
    }

    /// Shortest signed hue delta in degrees, in [-180, 180].
    private static func delta(from base: CGFloat, to target: CGFloat) -> CGFloat {
        var d = target - base
        while d > 180 { d -= 360 }
        while d < -180 { d += 360 }
        return d
    }

    /// Hue-rotation (radians) that turns a base-hue image into a game color.
    private static func rotation(for colorId: Int, base: String) -> CGFloat {
        let baseHue = baseHues[base] ?? 0
        return delta(from: baseHue, to: gameHue(for: colorId)) * .pi / 180
    }

    // MARK: - Hue rotation (cached)

    private static let context = CIContext(options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])

    private static var imageCache: [String: CGImage] = [:]

    /// Hue-rotated CGImage of a catalog image, or nil when it is missing.
    private static func rotatedCGImage(named name: String, angle: CGFloat) -> CGImage? {
        let key = "\(name):\(Int(angle * 1000))"
        if let cached = imageCache[key] { return cached }
        guard let uiImage = UIImage(named: name),
              let input = CIImage(image: uiImage) else { return nil }
        let filter = CIFilter(name: "CIHueAdjust")
        filter?.setValue(input, forKey: kCIInputImageKey)
        filter?.setValue(angle, forKey: kCIInputAngleKey)
        guard let output = filter?.outputImage else { return nil }
        let cropped = output.cropped(to: input.extent)
        guard let cg = context.createCGImage(cropped, from: cropped.extent) else { return nil }
        imageCache[key] = cg
        return cg
    }

    private static func plainCGImage(named name: String) -> CGImage? {
        let key = "plain:\(name)"
        if let cached = imageCache[key] { return cached }
        guard let uiImage = UIImage(named: name),
              let cg = uiImage.cgImage else { return nil }
        imageCache[key] = cg
        return cg
    }

    // MARK: - Bands (hue-rotated per game color)

    /// Glossy band image for a game color id, hue-rotated to its exact hue.
    static func bandImage(for colorId: Int) -> UIImage? {
        let base = bandBase[colorId % bandBase.count]
        let angle = rotation(for: colorId, base: base)
        guard let cg = rotatedCGImage(named: "band-glossy-\(base)", angle: angle) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func bandTexture(for colorId: Int) -> SKTexture? {
        let base = bandBase[colorId % bandBase.count]
        let angle = rotation(for: colorId, base: base)
        guard let cg = rotatedCGImage(named: "band-glossy-\(base)", angle: angle) else { return nil }
        return SKTexture(cgImage: cg)
    }

    // MARK: - Supply tubes (named files only, no rotation — the cork stays tan)

    /// Supply-tube file for a game color id. Colliding colors share a file;
    /// the number badge on the tube tells them apart.
    static func supplyImageName(for colorId: Int) -> String {
        "supply-tube-\(bandBase[colorId % bandBase.count])"
    }

    static func supplyTexture(for colorId: Int) -> SKTexture? {
        SKTexture(imageNamed: supplyImageName(for: colorId))
    }

    // MARK: - Pour moment (blue-based images, rotated to the game color)

    /// Hue-rotation (radians) that turns a blue-based effect image
    /// (tilted tube, stream, splash) into a game color.
    private static func effectRotation(for colorId: Int) -> CGFloat {
        delta(from: baseHues["blue"] ?? 195, to: gameHue(for: colorId)) * .pi / 180
    }

    static func tiltedTubeTexture(for colorId: Int) -> SKTexture? {
        guard let cg = rotatedCGImage(named: "tube-tilted-pouring",
                                      angle: effectRotation(for: colorId)) else { return nil }
        return SKTexture(cgImage: cg)
    }

    static func streamTexture(for colorId: Int) -> SKTexture? {
        guard let cg = rotatedCGImage(named: "pour-stream-blue",
                                      angle: effectRotation(for: colorId)) else { return nil }
        return SKTexture(cgImage: cg)
    }

    static func splashTexture(for colorId: Int) -> SKTexture? {
        guard let cg = rotatedCGImage(named: "splash-bubbles",
                                      angle: effectRotation(for: colorId)) else { return nil }
        return SKTexture(cgImage: cg)
    }

    // MARK: - Static art (no rotation)

    static func starfieldTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "background-starfield") else { return nil }
        return SKTexture(cgImage: cg)
    }

    /// The delivered studio backdrop (violet wall + light pool + wooden
    /// floor + warm reflections, 1672×941 ≈ 16:9 — the landscape scene's
    /// own aspect). Replaces the starfield as the play scene's base.
    static func backdropTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "backdrop-studio") else { return nil }
        return SKTexture(cgImage: cg)
    }

    /// The delivered glass shelf, cropped at the asset level to the
    /// plank + end brackets (y 280–580 of the 2172×724 source: the top
    /// noise band is alpha 0 and the bottom soft shadow is excluded).
    /// 2172×300 ≈ 7.2:1 — one plank per rack row.
    static func shelfTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "glass-shelf") else { return nil }
        return SKTexture(cgImage: cg)
    }

    static func targetCardTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "target-card") else { return nil }
        return SKTexture(cgImage: cg)
    }

    static func beakerTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "beaker-glass") else { return nil }
        return SKTexture(cgImage: cg)
    }

    // MARK: - Geometry (unit coordinates, origin bottom-left, 0...1)

    /// Contiguous target slots (V2 spec §4.2): the same band area
    /// x [88,936], y [135,872] split into six equal rows with NO gaps —
    /// the delivered pills have 7–22px gaps between them, which is the
    /// pill look. Band j (bottom -> top) is row j of six; adjacent rows
    /// share a boundary, and only the top band gets a meniscus.
    static func targetContiguousRect(band: Int) -> CGRect {
        let top: CGFloat = 135
        let total: CGFloat = 872 - 135
        let row = total / 6
        // Band j (0 = bottom) starts row (5 - j) from the top.
        let bandTop = top + CGFloat(5 - (band % 6)) * row
        // NOTE: the x/width divisions MUST be floating-point literals
        // (88.0 / 1024.0): bare `88 / 1024` is integer division in Swift
        // and evaluates to 0, which zeroed the whole liquid column —
        // the target card and beaker rendered empty while every
        // self-consistent regression check still passed (they compared
        // the same zero against itself). The y/height terms are safe
        // because bandTop/row are already CGFloat.
        return CGRect(x: 88.0 / 1024.0, y: (1024.0 - (bandTop + row)) / 1024.0,
                      width: (936.0 - 88.0) / 1024.0, height: row / 1024.0)
    }

    /// Target-card interior, in card-unit coords (0...1, origin
    /// bottom-left): x [88,936], y [135,872] of the 1024 card. The
    /// liquid column (LiquidNode) fills this rect; the six fixed rows
    /// above are the same area split per band.
    static func targetInteriorRect() -> CGRect {
        // Floating-point literals throughout: bare `88 / 1024` is
        // integer division (= 0) and zeroed the liquid column.
        CGRect(x: 88.0 / 1024.0, y: (1024.0 - 872.0) / 1024.0,
               width: (936.0 - 88.0) / 1024.0, height: (872.0 - 135.0) / 1024.0)
    }

    /// Delivered hero beaker art (10-beaker-wide, clean re-render):
    /// 1122×1402, aspect 0.80 — wider than the old 2:3 glass, so the
    /// vessel fills the layout box instead of letterboxing narrow.
    static let beakerImageSize = CGSize(width: 1122, height: 1402)

    /// Beaker interior, in sprite-unit coords (0...1, origin
    /// bottom-left), measured from the delivered 1122×1402 hero beaker
    /// (alpha profile, Dec 10): the body walls run x 80–1042, so the
    /// interior insets 15px to x [95,1027]; the rim's far inner edge
    /// fades out at y 360 (image coords, y down) and the curved floor's
    /// top edge is y 1075. The liquid interior is therefore
    /// x [95,1027], y [360,1075] — wider than the old 2:3 glass's
    /// interior (which was 70% of its width), matching the wider hero
    /// vessel. The liquid column is ~199 DU wide on SE (was ~139).
    /// The liquid is drawn over the frosted side columns where it
    /// fills (same mechanism as the old glass); the baked ticks and
    /// edge highlights stay visible above the fill line and in the
    /// empty glass.
    static func beakerInteriorRect() -> CGRect {
        // Floating-point literals throughout: bare `95 / 1122` is
        // integer division (= 0) and zeroed the liquid column.
        CGRect(x: 95.0 / 1122.0, y: (1402.0 - 1075.0) / 1402.0,
               width: (1027.0 - 95.0) / 1122.0, height: (1075.0 - 360.0) / 1402.0)
    }

    /// Vertical extent of the liquid occupying `units` of `capacity` —
    /// the decided fill model (Claude review §B.1 / D6): UNIT-BASED
    /// with a visible capacity line. Bands are a fixed unit height
    /// (interior height / capacity); the beaker shows a target line at
    /// `target.count` units. This keeps target comparison, kills the
    /// dead space above short targets visually, and is the only model
    /// that survives Mix Lab's 12-unit canvas — the old
    /// `beakerBandRect(band:)` hardcoded six equal rows and `band % 6`,
    /// so a 12-unit canvas wrapped band 6 onto band 0. Returns
    /// (minY, height) in the same unit space as beakerInteriorRect();
    /// the fill always starts at the interior floor.
    static func fillHeight(forUnits units: Int, capacity: Int) -> (minY: CGFloat, height: CGFloat) {
        let interior = beakerInteriorRect()
        let unitH = interior.height / CGFloat(max(capacity, 1))
        return (interior.minY, CGFloat(max(units, 0)) * unitH)
    }

    /// Number-badge anchor on a supply tube (the liquid's center).
    static let supplyBadgeUnit = CGPoint(x: 0.5, y: 0.44)

    /// Fat-bottle mouth (the pour pivot), in bottle-unit coords (0...1,
    /// origin bottom-left): the neck opening just below the cork,
    /// measured from the delivered 1024x1536 bottle art - the cork
    /// spans image y 178-503 (y down), so the neck top is y 503 and
    /// unit y = 1 - 503/1536 = 0.67. Centered horizontally (the bottle
    /// is symmetric, x 0.5). The pouring bottle rotates about this
    /// point, so its mouth stays on the nozzle while the body swings
    /// up-right toward the rack.
    static let bottleMouthUnit = CGPoint(x: 0.5, y: 0.67)

    /// Pour-stream tip (source) and blob (landing), in the FLIPPED image:
    /// the stream enters at top-right and lands at bottom-left.
    static let streamTipUnit = CGPoint(x: 0.883, y: 0.844)
    static let streamBlobUnit = CGPoint(x: 0.414, y: 0.141)

    /// The stream's tip->blob vector as a fraction of its displayed size
    /// (measured from the delivered 256x512 stream, flipped).
    static let streamVectorUnit = CGVector(dx: -0.469, dy: -0.703)
}
