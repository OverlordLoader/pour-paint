import SpriteKit
import SwiftUI
import UIKit

/// Batch 1 art (delivered Dec 8, 2026; wired Dec 9): the game's painted
/// artwork — starfield backdrop, glossy target card, glossy paint bands,
/// glass beaker, corked supply tubes, and the pour moment (tilted tube,
/// stream, splash).
///
/// The batch ships six hues, but the game palette has ten colors, so
/// the band pills and supply bottles are RE-GRADED per game color in
/// HSV space (Dec 11 material code lane). The previous mechanism —
/// CIHueAdjust rotated by a hardcoded base-hue table shared by both
/// art sets — was wrong twice over: `supply-tube-blue`'s real modal
/// hue is ≈231°, not the table's 195° (that was `band-glossy-blue`),
/// so Mint/Sky/Grape rendered as three indistinguishable blues
/// (222°/240°/243°, Mint's bottle 44° from its paint, r3 reviews);
/// and CIHueAdjust does not rotate HSV hue 1:1 for saturated pixels,
/// so even a correct table would land off-target.
///
/// Now each art file's base is DERIVED from its own pixels at runtime
/// (modal hue + median S/V of saturated body pixels), and every
/// saturated pixel is remapped: hue to the palette hue plus half its
/// offset from the file's modal hue (modeling preserved, modal lands
/// exactly on the pigment), saturation/value scaled so the file's
/// median body reads as the palette body. A re-rendered bottle or
/// pill therefore re-derives its own base — no table to go stale.
/// Dark far-hue pixels (the band art's baked crimson ink line,
/// RGB≈(101,1,33) at Mix Lab scale) snap to the pigment hue at their
/// own S/V: a dark pigment outline, not a maroon halo. Near-neutral
/// pixels (gloss, glass) and the supply cork (masked region) keep
/// their original color.
///
/// All accessors return nil when an asset is missing, so callers can
/// fall back to the procedural rendering instead of crashing.
enum BatchOne {
    // MARK: - Pigment re-grade (derived base, per art file)

    /// Nearest base hue file for each game color id (0-9), chosen by
    /// hue distance from the palette color. Blueberry (238) is
    /// equidistant from blue and purple; it takes blue, the brighter
    /// base. Only the FILE choice is tabled — its base hue/S/V are
    /// measured from the file itself (see `derivedStats`).
    private static let bandBase: [String] = [
        "red", "yellow", "yellow", "green", "blue",
        "blue", "blue", "purple", "pink", "blue",
    ]

    /// Measured body statistics of one art file: modal hue (degrees,
    /// 1° bins smoothed ±2°) and median saturation/value over
    /// saturated opaque pixels (S>0.5, V>0.25, alpha>200).
    struct ArtStats {
        let modalHue: Double
        let medianS: Double
        let medianV: Double
    }

    // Caches are read/written from the SpriteKit scene and SwiftUI
    // bodies on different queues (r4 D6): every access goes through
    // this lock, generation happens outside it (a duplicate generate
    // is benign), and both caches are bounded — Mix Lab custom
    // blends reach the material caches with arbitrary colors, so an
    // unbounded dictionary retained ~128 KB per blend for the
    // process lifetime. Eviction is wholesale (clear at capacity):
    // the working set is ten pigments × a few files, far under cap.
    private static let cacheLock = NSLock()
    private static var statsCache: [String: ArtStats] = [:]
    private static var imageCache: [String: CGImage] = [:]
    private static var baseGapCache: [String: Double] = [:]

    private static func cachedStats(_ key: String) -> ArtStats? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return statsCache[key]
    }

    private static func storeStats(_ stats: ArtStats, _ key: String) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if statsCache.count >= 32 { statsCache.removeAll() }
        statsCache[key] = stats
    }

    private static func cachedImage(_ key: String) -> CGImage? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return imageCache[key]
    }

    private static func storeImage(_ image: CGImage, _ key: String) {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if imageCache.count >= 64 { imageCache.removeAll() }
        imageCache[key] = image
    }

    /// Draw an asset into an sRGB premultiplied pixel buffer at most
    /// `maxWidth` wide. Returns (pixels, width, height).
    private static func pixelBuffer(named name: String, maxWidth: Int)
        -> (pixels: [UInt8], width: Int, height: Int)? {
        guard let uiImage = UIImage(named: name), let cg = uiImage.cgImage
        else { return nil }
        let scale = min(1, Double(maxWidth) / Double(cg.width))
        let width = max(1, Int((Double(cg.width) * scale).rounded()))
        let height = max(1, Int((Double(cg.height) * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? (pixels, width, height) : nil
    }

    /// Un-premultiplied HSV of one buffer pixel, or nil when the
    /// pixel's alpha is at or below `minAlpha` (0–255 scale).
    /// Body statistics keep the opaque-only default; the re-grade
    /// passes 0 so the antialiased ink line at alpha ≤200 is seen
    /// (r4 D1: the shared `a > 200` guard hid 794 far-hue pixels
    /// per pill from both the re-grade and its CI check, and the
    /// seam rendered as a magenta line under each Lime pill).
    private static func pixelHSV(_ pixels: [UInt8], _ i: Int,
                                 minAlpha: Double = 200)
        -> (hsv: PaintMaterial.HSV, alpha: Double)? {
        let a = Double(pixels[i + 3])
        guard a > minAlpha else { return nil }
        let un = { (c: UInt8) in min(1, Double(c) / a) }
        return (PaintMaterial.rgbToHSV(r: un(pixels[i]), g: un(pixels[i + 1]),
                                       b: un(pixels[i + 2])), a / 255)
    }

    /// Derive an art file's base statistics from its own pixels.
    /// `excludeTopFraction` skips the cork region of supply art.
    /// Cached per (file, exclusion); a new render of the file is
    /// measured fresh on next launch.
    static func derivedStats(named name: String, excludeTopFraction: Double = 0,
                             maxWidth: Int = 256) -> ArtStats? {
        let key = "stats:\(name):\(excludeTopFraction):\(maxWidth)"
        if let cached = cachedStats(key) { return cached }
        guard let (pixels, width, height) = pixelBuffer(named: name, maxWidth: maxWidth)
        else { return nil }
        let y0 = Int(Double(height) * excludeTopFraction)
        var hueBins = [Int](repeating: 0, count: 360)
        var sats: [Double] = []
        var vals: [Double] = []
        for y in y0..<height {
            for x in 0..<width {
                guard let (hsv, _) = pixelHSV(pixels, (y * width + x) * 4),
                      hsv.s > 0.5, hsv.v > 0.25 else { continue }
                hueBins[Int(hsv.h) % 360] += 1
                sats.append(hsv.s)
                vals.append(hsv.v)
            }
        }
        guard !sats.isEmpty else { return nil }
        // Modal hue: the 1° bin with the most mass in a ±2° window.
        var modal = 0, best = -1
        for bin in 0..<360 {
            var mass = 0
            for d in -2...2 { mass += hueBins[(bin + d + 360) % 360] }
            if mass > best { best = mass; modal = bin }
        }
        sats.sort(); vals.sort()
        let stats = ArtStats(modalHue: Double(modal),
                             medianS: sats[sats.count / 2],
                             medianV: vals[vals.count / 2])
        storeStats(stats, key)
        return stats
    }

    /// Re-grade an art file to a game color. `preserveTopFraction`
    /// keeps the top of the image pixel-identical (the supply cork:
    /// image y<503 of 1536). Cached per (file, color, preserve).
    private static func regradedCGImage(named name: String, colorId: Int,
                                        preserveTopFraction: Double = 0,
                                        maxWidth: Int = 256) -> CGImage? {
        let key = "regrade:\(name):\(colorId):\(preserveTopFraction):\(maxWidth)"
        if let cached = cachedImage(key) { return cached }
        guard let stats = derivedStats(
                named: name,
                excludeTopFraction: preserveTopFraction > 0 ? 0.35 : 0,
                maxWidth: maxWidth),
              var (pixels, width, height) = pixelBuffer(named: name, maxWidth: maxWidth)
        else { return nil }
        let target = PaintMaterial.hsv(ofHex: Palette.color(id: colorId).hex)
        let sScale = min(1.15, max(0.75, target.s / max(stats.medianS, 0.01)))
        let vScale = min(1.20, max(0.75, target.v / max(stats.medianV, 0.01)))
        let preserveRows = Int(Double(height) * preserveTopFraction)
        for y in preserveRows..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                guard let (hsv, alpha) = pixelHSV(pixels, i, minAlpha: 0),
                      hsv.s >= 0.18
                else { continue }
                var offset = PaintMaterial.hueDelta(from: stats.modalHue, to: hsv.h)
                // Ink-line test: far from the art's own modal hue,
                // OR dark/saturated and far from the PIGMENT hue.
                // The second arm catches bases whose ink sits near
                // the modal (pink art: crimson ink ~7° from modal
                // 323° but ~30° from Bubblegum) — simulated on the
                // source art, modal-only left 77 halo px there (r5 recount; an earlier 411 figure did not reproduce).
                // Bright modeling pixels far from the pigment only
                // because the base file is a neighbour hue (blue
                // art for Lagoon) are NOT ink: they re-grade by
                // offset below and land on the pigment.
                let inkLine = hsv.s > 0.5
                    && (abs(offset) > 40
                        || (hsv.v < 0.65
                            && abs(PaintMaterial.hueDelta(
                                from: target.h, to: hsv.h)) > 25))
                if alpha <= 200.0 / 255.0 {
                    // Translucent edge pixel (r4 D1): the baked ink
                    // line lives here, antialiased to alpha ≤200,
                    // and the old opaque-only guard left it crimson
                    // — a magenta seam under every Lime pill. Snap
                    // ink edge pixels to the pigment at their own
                    // S/V/alpha; other edge pixels (gloss, glass
                    // fringe) keep their color, so the antialiasing
                    // itself is not tinted. Any saturated edge pixel
                    // far from the pigment hue snaps too — at
                    // alpha ≤200 it is fringe, and pigment-tinted
                    // fringe is the correct antialiasing (this also
                    // catches alpha≈1 quantization specks in the
                    // purple art that read as pure blue).
                    guard inkLine
                        || (hsv.s > 0.5
                            && abs(PaintMaterial.hueDelta(
                                from: target.h, to: hsv.h)) > 25)
                    else { continue }
                    offset = 0
                } else if inkLine {
                    // Opaque ink / foreign reflection: snap to the
                    // pigment (dark outline, no crimson halo).
                    // Brighter far-hue pixels are cork/label material
                    // outside the mask; the v<0.65 arm above leaves
                    // them to the offset re-grade or untouched.
                    guard hsv.v < 0.65 else { continue }
                    offset = 0
                } else {
                    offset *= 0.5
                }
                var h = target.h + offset
                h = h.truncatingRemainder(dividingBy: 360)
                if h < 0 { h += 360 }
                let out = PaintMaterial.rgb(from: PaintMaterial.HSV(
                    h: h,
                    s: min(1, hsv.s * sScale),
                    v: min(1, hsv.v * vScale)))
                pixels[i] = UInt8((out.r * alpha * 255).rounded())
                pixels[i + 1] = UInt8((out.g * alpha * 255).rounded())
                pixels[i + 2] = UInt8((out.b * alpha * 255).rounded())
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
        if let cg { storeImage(cg, key) }
        return cg
    }

    private static func plainCGImage(named name: String) -> CGImage? {
        let key = "plain:\(name)"
        if let cached = cachedImage(key) { return cached }
        guard let uiImage = UIImage(named: name),
              let cg = uiImage.cgImage else { return nil }
        storeImage(cg, key)
        return cg
    }

    /// Transparent margin under the supply bottle's opaque base, as
    /// a fraction of image height, measured from the art itself
    /// (alpha > 128). The delivered bottles carry 221–281px of
    /// empty canvas under the base (of 1536, varying per file), so
    /// a sprite bottom-anchored to its tile floated 16–34px above
    /// the shelf, by a different amount per bottle (r4 D3). The
    /// rack node offsets by this fraction so the opaque base sits
    /// on the shelf; a re-rendered bottle re-derives its own gap.
    static func supplyBaseGapFraction(for colorId: Int) -> Double {
        let base = bandBase[colorId % bandBase.count]
        let name = "supply-tube-\(base)"
        cacheLock.lock()
        let cached = baseGapCache[name]
        cacheLock.unlock()
        if let cached { return cached }
        var gap = 0.0
        if let (pixels, width, height) = pixelBuffer(named: name, maxWidth: 256) {
            var lastOpaqueRow = -1
            for y in 0..<height {
                for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 128 {
                    lastOpaqueRow = y
                    break
                }
            }
            if lastOpaqueRow >= 0 {
                gap = Double(height - 1 - lastOpaqueRow) / Double(height)
            }
        }
        cacheLock.lock()
        if baseGapCache.count >= 32 { baseGapCache.removeAll() }
        baseGapCache[name] = gap
        cacheLock.unlock()
        return gap
    }

    // MARK: - Bands (target pills, re-graded per game color)

    /// Glossy band image for a game color id, re-graded so its modal
    /// hue and median body read as the palette pigment (pill↔band
    /// ΔE76 ≤ 5 gate, r3 reviews).
    static func bandImage(for colorId: Int) -> UIImage? {
        let base = bandBase[colorId % bandBase.count]
        guard let cg = regradedCGImage(named: "band-glossy-\(base)",
                                       colorId: colorId, maxWidth: 512)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    static func bandTexture(for colorId: Int) -> SKTexture? {
        let base = bandBase[colorId % bandBase.count]
        guard let cg = regradedCGImage(named: "band-glossy-\(base)",
                                       colorId: colorId, maxWidth: 512)
        else { return nil }
        return SKTexture(cgImage: cg)
    }

    // MARK: - Supply tubes (re-graded, cork preserved)

    /// Supply-tube file for a game color id. Colliding colors share a
    /// file as the BASE — the texture below re-grades it to the exact
    /// game pigment, so Mint/Sky/Blueberry/Lagoon read as four
    /// different bottles (the Dec 10 hue rotation left them three
    /// near-identical blues; see the header note).
    static func supplyImageName(for colorId: Int) -> String {
        "supply-tube-\(bandBase[colorId % bandBase.count])"
    }

    /// Re-graded supply bottle image (cork region preserved).
    static func supplyImage(for colorId: Int) -> UIImage? {
        let base = bandBase[colorId % bandBase.count]
        guard let cg = regradedCGImage(
                named: "supply-tube-\(base)", colorId: colorId,
                preserveTopFraction: 503.0 / 1536.0, maxWidth: 256)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Re-graded supply-tube texture. The cork spans image y178–503
    /// of the 1024×1536 art; that region is preserved pixel-identical
    /// so the tan cork never takes the pigment. Rendered at 256 wide
    /// (display size is ~80pt) — the re-grade is per-pixel CPU work
    /// and the modal hue is identical at this size (verified in the
    /// evidence sampler).
    static func supplyTexture(for colorId: Int) -> SKTexture? {
        guard let image = supplyImage(for: colorId),
              let cg = image.cgImage else { return nil }
        return SKTexture(cgImage: cg)
    }

    // MARK: - Pour moment (blue-based images, re-graded per game color)
    // Not wired into the scene (the pouring bottle is the supply
    // texture; the stream/splash are procedural) — kept correct so a
    // future wiring lane inherits derived bases, not the old table.

    static func tiltedTubeTexture(for colorId: Int) -> SKTexture? {
        guard let cg = regradedCGImage(named: "tube-tilted-pouring",
                                       colorId: colorId) else { return nil }
        return SKTexture(cgImage: cg)
    }

    static func streamTexture(for colorId: Int) -> SKTexture? {
        guard let cg = regradedCGImage(named: "pour-stream-blue",
                                       colorId: colorId) else { return nil }
        return SKTexture(cgImage: cg)
    }

    static func splashTexture(for colorId: Int) -> SKTexture? {
        guard let cg = regradedCGImage(named: "splash-bubbles",
                                       colorId: colorId) else { return nil }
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

    /// Beaker v9 (released Dec 11, Henry attractiveness pending):
    /// rear glass behind bands, front glass over bands, interior
    /// mask clipping bands/splash. Wired as-is, 1392x1632.
    static func beakerTexture() -> SKTexture? { beakerRearTexture() }
    static func beakerRearTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "beaker-v9-rear") else { return nil }
        return SKTexture(cgImage: cg)
    }
    static func beakerFrontTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "beaker-v9-front") else { return nil }
        return SKTexture(cgImage: cg)
    }
    static func beakerMaskTexture() -> SKTexture? {
        guard let cg = plainCGImage(named: "beaker-v9-mask") else { return nil }
        return SKTexture(cgImage: cg)
    }

    // MARK: - Geometry (unit coordinates, origin bottom-left, 0...1)

    /// Contiguous target slots (V2 spec §4.2): the same band area
    /// x [88,936], y [135,872] split into `rows` equal rows with NO
    /// gaps — the delivered pills have 7–22px gaps between them,
    /// which is the pill look. Band j (bottom -> top) is row j of
    /// `rows`; adjacent rows share a boundary, and only the top band
    /// gets a meniscus. Default 6 (the campaign capacity); a
    /// three-band level passes rows: 3 so the card shows three rows,
    /// not six slots for three bands (Dec 10 Codex+Claude pass).
    static func targetContiguousRect(band: Int, rows: Int = 6) -> CGRect {
        let rows = max(rows, 1)
        let top: CGFloat = 135
        let total: CGFloat = 872 - 135
        let row = total / CGFloat(rows)
        // Band j (0 = bottom) starts row (rows - 1 - j) from the top.
        let bandTop = top + CGFloat(rows - 1 - (band % rows)) * row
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
    static let beakerImageSize = CGSize(width: 1392, height: 1632)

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
        // v9 interior mask half-alpha limits x 165-1223, y 105-1532
        // (image coords, y down) of 1392x1632.
        // Fill frame bottom y1424.76 (r10 Claude): bbox floor 1532
        // put surfaces 140-173px below delivered proofs and the
        // 0-unit aim below the glass. This frame + headroom 0.7524
        // reproduces both proof surfaces exactly.
        CGRect(x: 165.0 / 1392.0, y: (1632.0 - 1424.76) / 1632.0,
               width: (1223.0 - 165.0) / 1392.0, height: (1424.76 - 105.0) / 1632.0)
    }

    /// Fill headroom (Codex+Claude coordinated geometry, Dec 10):
    /// the liquid fills only the bottom 0.65 of the beaker interior.
    /// The old model filled the full interior, so a 6-band vessel
    /// ended at the rim and the climax pour fell 127 px with the
    /// splash eating 42% of the frame — the worst frame was the
    /// endgame. At 0.65 the 6/6 surface sits at ~352 px (SE capture)
    /// and the fall is ~202 px; the 3-band surface is at ~420 px,
    /// the fall ~240 px = 32% of the frame vs the concept's ~30.7%.
    /// Claude's 0.80 was derived against the OLD beaker (interior
    /// 255 px, floor 488 px); Codex's vessel resize lowers the
    /// surface too, so doing both fully overshoots — 0.65 is the
    /// reconciled value WITH the resized vessel (interior 126.5 DU
    /// tall, floor design y293.2, unitH 13.7 DU). Must move together
    /// with the vessel resize in PourLayout and the Mix Lab unitH in
    /// BlendLabView — never change one alone.
    static let fillHeadroom: CGFloat = 0.7524

    /// Vertical extent of the liquid occupying `units` of `capacity` —
    /// the decided fill model (Claude review §B.1 / D6): UNIT-BASED
    /// with a visible capacity line. Bands are a fixed unit height
    /// (interior height × fillHeadroom / capacity); the beaker shows
    /// a target line at `target.count` units. This keeps target
    /// comparison, kills the dead space above short targets visually,
    /// and is the only model that survives Mix Lab's 12-unit canvas —
    /// the old `beakerBandRect(band:)` hardcoded six equal rows and
    /// `band % 6`, so a 12-unit canvas wrapped band 6 onto band 0.
    /// Returns (minY, height) in the same unit space as
    /// beakerInteriorRect(); the fill always starts at the interior
    /// floor.
    static func fillHeight(forUnits units: Int, capacity: Int) -> (minY: CGFloat, height: CGFloat) {
        let interior = beakerInteriorRect()
        let unitH = interior.height * fillHeadroom / CGFloat(max(capacity, 1))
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
    ///
    /// KEPT at 0.67 ONLY as the documented neck anchor (the cork's
    /// bottom edge) — do NOT move it. The POUR anchor is
    /// `pourMouthUnit` below: the old 0.67 anchor sat at the cork's
    /// BOTTOM edge, 27.5 DU inside the cork at the old size, so the
    /// bottle poured "through" its cork. (The rack "∞" badges use
    /// hardcoded offsets in SupplyTubeNode, not this constant — it is
    /// retained so the neck anchor stays legible in one place.)
    static let bottleMouthUnit = CGPoint(x: 0.5, y: 0.67)

    /// Pour anchor (the LIP), in bottle-unit coords (0...1, origin
    /// bottom-left): the top of the cork, image y 178, unit y =
    /// 1 - 178/1536 = 0.884. The tilted pouring bottle anchors HERE,
    /// so the stream leaves the bottle's open mouth — the concept's
    /// bottle pours from its lip, not from inside its cork. Pour-only:
    /// the rack bottles and their badges keep `bottleMouthUnit`. The
    /// fraction is `PourLayout.pourAnchorUnit` — one source of truth,
    /// defined in PourLayout where the engine test can see it.
    static let pourMouthUnit = CGPoint(x: 0.5, y: PourLayout.pourAnchorUnit)

    /// Pour-stream tip (source) and blob (landing), in the FLIPPED image:
    /// the stream enters at top-right and lands at bottom-left.
    static let streamTipUnit = CGPoint(x: 0.883, y: 0.844)
    static let streamBlobUnit = CGPoint(x: 0.414, y: 0.141)

    /// The stream's tip->blob vector as a fraction of its displayed size
    /// (measured from the delivered 256x512 stream, flipped).
    static let streamVectorUnit = CGVector(dx: -0.469, dy: -0.703)
}
