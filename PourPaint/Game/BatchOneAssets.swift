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

    static func targetCardTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "target-card") else { return nil }
        return SKTexture(cgImage: cg)
    }

    static func beakerTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "beaker-glass") else { return nil }
        return SKTexture(cgImage: cg)
    }

    // MARK: - Geometry (unit coordinates, origin bottom-left, 0...1)

    /// Target-card slots, top -> bottom, measured from the delivered
    /// 1024x1024 card: six pills, y [135,241] ... [765,886], x [88,936].
    /// Target band j (bottom -> top) sits in slot (5 - j).
    static func targetSlotRect(slotFromTop: Int) -> CGRect {
        let tops: [CGFloat] = [135, 249, 378, 507, 636, 765]
        let top = tops[slotFromTop % tops.count]
        return CGRect(x: 88 / 1024, y: (1024 - (top + 107)) / 1024,
                      width: (936 - 88) / 1024, height: 107 / 1024)
    }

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
        return CGRect(x: 88 / 1024, y: (1024 - (bandTop + row)) / 1024,
                      width: (936 - 88) / 1024, height: row / 1024)
    }

    /// Beaker band area, measured from the delivered 512x768 beaker:
    /// x [78,434], y [130,662] (image coords, y down). Band j
    /// (bottom -> top) is row j of six equal rows.
    static func beakerBandRect(band: Int) -> CGRect {
        let x: CGFloat = 78 / 512
        let width: CGFloat = (434 - 78) / 512
        let bottom: CGFloat = (768 - 662) / 768
        let rowHeight: CGFloat = ((768 - 130) - (768 - 662)) / 768 / 6
        return CGRect(x: x, y: bottom + CGFloat(band % 6) * rowHeight,
                      width: width, height: rowHeight)
    }

    /// Number-badge anchor on a supply tube (the liquid's center).
    static let supplyBadgeUnit = CGPoint(x: 0.5, y: 0.44)

    /// Tilted-tube mouth, in the FLIPPED (xScale = -1) image: the mouth
    /// sits at bottom-left after the flip, so the tube pours down-left
    /// into the beaker.
    static let tiltedMouthUnit = CGPoint(x: 0.238, y: 0.414)

    /// Pour-stream tip (source) and blob (landing), in the FLIPPED image:
    /// the stream enters at top-right and lands at bottom-left.
    static let streamTipUnit = CGPoint(x: 0.883, y: 0.844)
    static let streamBlobUnit = CGPoint(x: 0.414, y: 0.141)

    /// The stream's tip->blob vector as a fraction of its displayed size
    /// (measured from the delivered 256x512 stream, flipped).
    static let streamVectorUnit = CGVector(dx: -0.469, dy: -0.703)
}
