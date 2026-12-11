import Foundation
import SwiftUI
import SpriteKit

// MARK: - Color helpers

// The helpers live on SKColor (UIColor on iOS, NSColor on macOS) rather
// than UIColor so this file also compiles under the macOS SDK, which the
// engine-regression swiftc step targets. Both platforms provide
// init(red:green:blue:alpha:) and getRed(_:green:blue:alpha:).
extension SKColor {
    convenience init(hex: UInt32) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }

    func darkened(_ amount: CGFloat) -> SKColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return SKColor(red: max(r - amount, 0), green: max(g - amount, 0),
                       blue: max(b - amount, 0), alpha: a)
    }

    func lightened(_ amount: CGFloat) -> SKColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return SKColor(red: min(r + amount, 1), green: min(g + amount, 1),
                       blue: min(b + amount, 1), alpha: a)
    }

    /// HSV-space adjustment (Dec 10 color lane): scale saturation and
    /// value while keeping hue. The additive lightened/darkened steps
    /// above move every channel equally, which is exactly how the old
    /// material washed out — lightening a saturated pigment by +0.38
    /// per channel collapses its saturation toward white. Material
    /// shades (stream rim, meniscus surface, splash) derive through
    /// this instead, so a darker shade stays saturated and a brighter
    /// surface stays pigmented.
    func adjusted(saturationScale: CGFloat = 1, valueScale: CGFloat = 1) -> SKColor {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return SKColor(hue: h,
                       saturation: min(max(s * saturationScale, 0), 1),
                       brightness: min(max(v * valueScale, 0), 1),
                       alpha: a)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0)
    }
}

// MARK: - Game palette

/// One liquid color. Three-tone wet pigment (V2 spec §2.4): a
/// highlight, a mid body and a deep shadow per color, so settled paint
/// renders as lit material instead of a flat fill. `hex` is the body —
/// the identity every recipe, target and blend output references, so
/// changing a body's hex never changes puzzle data. Triples marked
/// "(spec)" are the V2 §2.4 authored values; the rest are derived from
/// the body with the same lightened (+0.38) / darkened (−0.30) steps
/// the old `lightSK` / `darkSK` used.
struct GameColor: Identifiable, Equatable, Hashable {
    let id: Int
    let name: String
    /// Body — the color's identity hex.
    let hex: UInt32
    /// Highlight — the top of the wet-paint ramp.
    let highlightHex: UInt32
    /// Deep shadow — the bottom of the ramp / the darkened right rim.
    let shadowHex: UInt32
    /// Distinct shape per color (v2 spec §4.2): color-independent
    /// identification without numerals. Default mode shows the symbol on
    /// supply pills; numerals appear only in color-ID accessibility mode.
    let symbol: String

    var swiftUIColor: Color { Color(hex: hex) }
    var skColor: SKColor { SKColor(hex: hex) }
    var highlightSK: SKColor { SKColor(hex: highlightHex) }
    var shadowSK: SKColor { SKColor(hex: shadowHex) }
    var darkSK: SKColor { SKColor(hex: hex).darkened(0.30) }
    var lightSK: SKColor { SKColor(hex: hex).lightened(0.38) }
    /// The liquid surface (meniscus cap, splash): brighter than the
    /// body but still pigmented — saturation scaled to 0.8, value
    /// lifted 1.12×. The old cap was lightSK (+0.38 per channel),
    /// which for Mint was (159,255,255), a near-white lens over a
    /// saturated band; the concept's surface is a bright teal
    /// ellipse. Derived in HSV so every pigment keeps its identity.
    var surfaceSK: SKColor { skColor.adjusted(saturationScale: 0.8, valueScale: 1.12) }
}

enum Palette {
    /// Body saturation re-graded Dec 10 (color lane) against the
    /// locked concept's sampled bands: cyan ~100% saturation, red
    /// 98%, green 98% (Codex pixel samples), where the old bodies
    /// measured 71–77% — Henry's "liquid colors is still off" was
    /// in the hexes themselves, not only in overlays. Hues are
    /// preserved exactly (identity, supply hue-rotation and puzzle
    /// data unchanged); saturation goes to 95–97% for the
    /// cyan/red/green class, value nudged up where the concept is
    /// brighter. Pink/yellow/purple stay a step softer so they keep
    /// their identity against Cherry/Lemon/Grape neighbours.
    /// Highlights are the same hue at 48% saturation, full value —
    /// pale but pigmented, not the old near-white stops.
    ///
    /// Palette re-spacing (Dec 11, Henry approved, Claude r3
    /// spacing): Lagoon 190→168, Mint 178.3→198, Sky 202.3→216,
    /// Grape 255.6→282. Cool-chain neighbour ΔE76 now
    /// 62.7/67.7/56.0/41.9/33.7 (Lime→Lagoon→Mint→Sky→Blueberry→
    /// Grape) against a worst pair of 12.1 before. Everything
    /// downstream (material field, pill/bottle re-grade, Mix Lab)
    /// derives from these hexes, so this was a constants-only
    /// change; puzzle data references ids, never hexes.
    static let all: [GameColor] = [
        // Cherry — red, S 77→97 (concept red sample S 98).
        GameColor(id: 0, name: "Cherry", hex: 0xF50732, highlightHex: 0xFF859B, shadowHex: 0x8E163C, symbol: "●"),
        GameColor(id: 1, name: "Tangerine", hex: 0xFF8A00, highlightHex: 0xFFC785, shadowHex: 0xB23D00, symbol: "▲"),
        // Lemon — yellow, S 75→92.
        GameColor(id: 2, name: "Lemon", hex: 0xFFC314, highlightHex: 0xFFE085, shadowHex: 0xAA7018, symbol: "■"),
        // Lime — green, S 72→96 (concept green sample S 98).
        // Green is never the dominant screen color; the hero is teal.
        GameColor(id: 3, name: "Lime", hex: 0x09D626, highlightHex: 0x85FF96, shadowHex: 0x116A35, symbol: "◆"),
        // Mint — the hero cyan. Re-spaced Dec 11 (Henry approved:
        // "Re-space the palette, Lagoon becomes teal"): hue
        // 178.3°→198°, the locked concept's hero cyan (concept
        // stream/band/bottle sample H185–201; old Mint was ΔE 60.8
        // from it, a different color family). S97 V87 held.
        GameColor(id: 4, name: "Mint", hex: 0x079DDE, highlightHex: 0x85DAFF, shadowHex: 0x01567A, symbol: "★"),
        // Sky — re-spaced Dec 11: 202.3°→216° so Mint's move does
        // not collide with it (Mint↔Sky neighbour ΔE 56.0).
        GameColor(id: 5, name: "Sky", hex: 0x0D6EFF, highlightHex: 0x85B6FF, shadowHex: 0x043B8C, symbol: "♥"),
        GameColor(id: 6, name: "Blueberry", hex: 0x2127ED, highlightHex: 0x8588FF, shadowHex: 0x0F139C, symbol: "♦"),
        // Grape — the secondary purple. Re-spaced Dec 11:
        // 255.6°→282°, S89→80, V100. Blueberry↔Grape was the
        // palette's tightest pair (ΔE 12.1 — two colors a player
        // could not tell apart in 33% of late levels); now ΔE 33.7.
        GameColor(id: 7, name: "Grape", hex: 0xC233FF, highlightHex: 0xDA85FF, shadowHex: 0x6A1A8C, symbol: "♣"),
        // Bubblegum — the accent pink, S 58→78 (kept softer than
        // Cherry so the pair stays separable by saturation).
        GameColor(id: 8, name: "Bubblegum", hex: 0xFF387B, highlightHex: 0xFF85AE, shadowHex: 0xB21F51, symbol: "♠"),
        // Lagoon — now the teal. Re-spaced Dec 11: 190°→168°,
        // S97, V87→84. It takes the turquoise role Mint vacated;
        // Lime↔Lagoon ΔE 62.7, Lagoon↔Mint ΔE 67.7 (was Mint↔Lagoon
        // ΔE 28.8 at identical S/V, 11.7° apart).
        GameColor(id: 9, name: "Lagoon", hex: 0x06D6AD, highlightHex: 0x85FFE7, shadowHex: 0x01765E, symbol: "✚"),
    ]

    static func color(id: Int) -> GameColor {
        all[id % all.count]
    }

    /// Distinct shape for a color id (see GameColor.symbol).
    static func symbol(id: Int) -> String {
        color(id: id).symbol
    }

    /// Pigment ramp for an arbitrary body hex (custom blends): the same
    /// additive lightened (+0.38) / darkened (-0.30) the authored
    /// triples use, per channel, clamped and rounded.
    static func rampHexes(bodyHex: UInt32) -> (highlight: UInt32, body: UInt32, shadow: UInt32) {
        func shifted(_ channel: UInt32, _ amount: Double) -> UInt32 {
            let v = min(max(Double(channel) / 255.0 + amount, 0), 1) * 255.0
            return UInt32(v.rounded())
        }
        let r = (bodyHex >> 16) & 0xFF, g = (bodyHex >> 8) & 0xFF, b = bodyHex & 0xFF
        let hi = (shifted(r, 0.38) << 16) | (shifted(g, 0.38) << 8) | shifted(b, 0.38)
        let lo = (shifted(r, -0.30) << 16) | (shifted(g, -0.30) << 8) | shifted(b, -0.30)
        return (hi, bodyHex, lo)
    }
}

// MARK: - Studio tokens (V2 spec §2.1)
//
// The premium paint-studio surfaces, used consistently for structural
// chrome — backgrounds, panels, raised cards, the gold accent. The
// functional gold 0xFFD60A (stars, lessons, progress) stays where it
// is: it is the legible call-to-action gold, while the token gold
// 0xF0D384 is the softer decorative accent. Pigments keep their V2
// ramp hexes (see GameColor); no extra neon is introduced.
//
// ONE PURPLE: the old inline 0x2B1B4D (34 uses) is gone — every
// play-screen fill routes through Studio.panel (0x2B1E43, the spec
// token; the parent's #2D1B4E dark violet is the same color within
// 2 LSB). Do not reintroduce inline purples.
enum Studio {
    /// Deep indigo — the app's darkest background.
    static let deepIndigo: UInt32 = 0x100D2A
    /// Studio violet — navigation bars, secondary surfaces.
    static let studioViolet: UInt32 = 0x28154B
    /// Ground violet — the working surface behind the beaker.
    static let groundViolet: UInt32 = 0x160E35
    /// Panel — side panel, rack and card backgrounds.
    static let panel: UInt32 = 0x2B1E43
    /// Raised panel — cards sitting on a panel.
    static let raised: UInt32 = 0x35244F
    /// Gold accent — the soft decorative gold (see note above).
    static let goldAccent: UInt32 = 0xF0D384
    /// Plum — the primary button purple (was 0x9865C2 inline in
    /// LabButtonStyle; now named so Mix Lab and the main stage share
    /// the same button color).
    static let plum: UInt32 = 0x9865C2
    /// Panel edge — 1 DU strokes on panels and cards (V2 spec §2.4).
    static let panelEdge: UInt32 = 0x76598E
    /// Button normal — the quieter button purple (V2 spec §2.4).
    static let button: UInt32 = 0x73518C
    /// Pill gradient — the glossy pill chrome's top (raised) and
    /// bottom (panel) stops.
    static let pillTop: UInt32 = 0x35244F
    static let pillBottom: UInt32 = 0x2B1E43
    /// Stage glow — the broad violet light pool behind the paint
    /// (V2 spec §2.4, 7–13% for a full-screen glow; the local pool
    /// behind the beaker runs stronger).
    static let stageGlow: UInt32 = 0x8152AD
    /// Warm amber accent — the studio's warm light (floor reflection,
    /// warm pool). Accent only, never a pigment body or a background.
    static let warmAccent: UInt32 = 0xFFB347
    /// Text — primary / secondary on purple (V2 spec §2.4).
    static let textPrimary: UInt32 = 0xF5ECFF
    static let textSecondary: UInt32 = 0xD9C8EF
}

// MARK: - Wet-paint material field (Dec 11 material code lane)

/// The paint material as a pure HSV field over a band/stream, derived
/// from the body hex alone — so a palette re-spacing (hex changes in
/// `Palette.all`) is a constants-only change: bands, stream, pills,
/// bottles and Mix Lab all re-derive from the new hexes.
///
/// Why a field, not stops: at d393a1b the band texture's gradient
/// stops 0.14 and 0.80 were both the flat body, so 50–56% of every
/// band (and 45% of the stream) was literally one RGB value with
/// zero vertical ramp, against the locked concept's S range 47–66,
/// V range 27–45 and no flat region at all (r3 reviews). This field
/// lights each band the way the concept does:
/// - vertical value ramp: bright top (1.26×) falling to a deep
///   bottom (0.64×), nonlinear so the median stays at the body
///   (the first tuning's median sat ΔE 5.5 from the pill for Lime
///   in the scene check; this center holds pill↔band ΔE ≤ ~3.5);
/// - horizontal cylinder: lit center-left, dark right rim;
/// - a gloss column at u≈0.20 plus a top-edge highlight that cut
///   saturation locally (that minority of pale pixels is what gives
///   the S distribution its range while the median S holds at the
///   body's 96–97);
/// - chromatic modeling: hue drifts +9° toward the shadow side and
///   +7° toward the bottom (the concept's cyan shifts 181°→196°
///   across its stream; a flat hue reads as plastic).
/// Gates (asserted in tests/EngineRegression.swift on this field and
/// sampled from captures in evidence): per band S p5→p95 range ≥ 40,
/// V range ≥ 27, modal-RGB share < 5%, median S within 2 of body.
enum PaintMaterial {
    struct HSV: Equatable {
        var h: Double  // degrees 0..<360
        var s: Double  // 0...1
        var v: Double  // 0...1
    }

    static func hsv(ofHex hex: UInt32) -> HSV {
        rgbToHSV(r: Double((hex >> 16) & 0xFF) / 255,
                 g: Double((hex >> 8) & 0xFF) / 255,
                 b: Double(hex & 0xFF) / 255)
    }

    static func rgbToHSV(r: Double, g: Double, b: Double) -> HSV {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = 60 * ((b - r) / d + 2) }
            else { h = 60 * ((r - g) / d + 4) }
        }
        if h < 0 { h += 360 }
        return HSV(h: h, s: mx == 0 ? 0 : d / mx, v: mx)
    }

    /// RGB channels 0...1.
    static func rgb(from hsv: HSV) -> (r: Double, g: Double, b: Double) {
        let h = hsv.h.truncatingRemainder(dividingBy: 360)
        let c = hsv.v * hsv.s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = hsv.v - c
        let (r, g, b): (Double, Double, Double)
        switch h {
        case ..<60: (r, g, b) = (c, x, 0)
        case ..<120: (r, g, b) = (x, c, 0)
        case ..<180: (r, g, b) = (0, c, x)
        case ..<240: (r, g, b) = (0, x, c)
        case ..<300: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return (r + m, g + m, b + m)
    }

    static func rgb255(from hsv: HSV) -> (r: Int, g: Int, b: Int) {
        let c = rgb(from: hsv)
        return (Int((c.r * 255).rounded()), Int((c.g * 255).rounded()),
                Int((c.b * 255).rounded()))
    }

    /// Shortest signed hue delta in degrees, in [-180, 180].
    static func hueDelta(from: Double, to: Double) -> Double {
        var d = (to - from).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    /// CIELAB (D65) ΔE76 between two sRGB triples (0...255) — the
    /// pill↔band same-pigment gate (≤ 5) is measured in this unit.
    static func deltaE76(_ a: (r: Int, g: Int, b: Int),
                         _ b: (r: Int, g: Int, b: Int)) -> Double {
        func lab(_ c: (r: Int, g: Int, b: Int)) -> (Double, Double, Double) {
            func lin(_ v: Int) -> Double {
                let x = Double(v) / 255
                return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            let r = lin(c.r), g = lin(c.g), bl = lin(c.b)
            let x = (r * 0.4124 + g * 0.3576 + bl * 0.1805) / 0.95047
            let y = r * 0.2126 + g * 0.7152 + bl * 0.0722
            let z = (r * 0.0193 + g * 0.1192 + bl * 0.9505) / 1.08883
            func f(_ t: Double) -> Double {
                t > 0.008856 ? pow(t, 1.0 / 3.0) : 7.787 * t + 16.0 / 116.0
            }
            return (116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
        }
        let la = lab(a), lb = lab(b)
        return sqrt(pow(la.0 - lb.0, 2) + pow(la.1 - lb.1, 2) + pow(la.2 - lb.2, 2))
    }

    /// Band material at (u, v): u 0=left wall … 1=right wall,
    /// v 0=top surface … 1=bottom of the run.
    static func bandHSV(body: HSV, u: Double, v: Double) -> HSV {
        let verticalValue = 1.26 - 0.62 * pow(v, 1.6)
        let cylinder = 0.90 + 0.14 * exp(-pow((u - 0.30) / 0.38, 2))
            - 0.20 * pow(max(0, (u - 0.72) / 0.28), 2)
            - 0.06 * pow(max(0, (0.10 - u) / 0.10), 2)
        let gloss = exp(-pow((u - 0.20) / 0.085, 2)) * (1 - 0.45 * v)
        let s = min(1, body.s * (1.01 + 0.03 * v)
                    * (1 - 0.72 * gloss)
                    * (1 - 0.30 * exp(-v / 0.10)))
        let value = min(1, body.v * verticalValue * cylinder * (1 + 0.10 * gloss))
        var h = body.h + 9 * (u - 0.35) + 7 * (v - 0.5)
        h = h.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        return HSV(h: h, s: s, v: value)
    }

    /// Stream material at (u, t): u 0=far rim … 1=light rim across
    /// the flow, t 0=at the bottle … 1=at the splash along it.
    /// Profile aimed at the locked concept transect (r4/r5): darkest
    /// pixel V≈71, body V 90–100, pale core ~40% of width, hue span
    /// 42°. Rims sit at value scale 0.80/0.84 (darkest rendered
    /// V≈61–73 across the palette, p05 V ≥ 71), the pale core spans
    /// u≈0.50–0.85, hue drift is ±21° (the concept's 42° span; the
    /// previous ±10° measured 20°), and saturation carries a small
    /// along-length modulation so V-clipped core columns are not
    /// exactly one RGB down the whole shaft (r5 N2: modal share was
    /// 4.76% against a <5% gate purely from clipped columns).
    ///
    /// Stream gates are derived FROM THE CONCEPT, not fitted to this
    /// output (r5: the previous recalibration passed the old plastic-
    /// hose profile 10/10 and failed a concept-faithful profile
    /// 10/10). Derivation, from the concept transect numbers above:
    /// - darkness floor p05 V ≥ 62: concept darkest ≈71; 62 allows
    ///   the rim falloff + lower-V bodies (Lime/Lagoon V84) while
    ///   rejecting the hose profile's p05 V 51–61 and any globally
    ///   dark stream. (Replaces V-range ≥18, which a bright ribbon
    ///   legitimately fails — concept V span is only ~29 total.)
    /// - pale share (S<60, V>90) bracketed 28–45%: concept core
    ///   ~40% of width; the floor rejects the hose's 5–26%, the
    ///   ceiling rejects a washed-out stream. The old ≤35% cap
    ///   rejected the concept itself.
    /// - S p5→p95 range ≥ 40: anti-flat, concept band S range 47–66.
    /// - modal-RGB share < 2.5%: anti-flat with real headroom (this
    ///   profile measures ≤0.91%; flat paint is ~100%).
    /// - median V ≥ 88: concept body V 90–100; 88 admits V84 bodies
    ///   lifted by the field (measured 91.4) and rejects dark paint.
    /// - hue span (p95−p05 of hue offset) ≥ 34°: concept 42°.
    /// Median-S gate dropped: a 40% pale core necessarily costs
    /// 12–18 median-S points, so `medS ≥ body−7` structurally
    /// forbade the concept core it claimed to target. Saturation is
    /// still bounded by the pale ceiling + S range.
    /// EngineRegression proves this gate set passes a concept-
    /// faithful profile and fails flat / dark / hose profiles.
    static func streamHSV(body: HSV, u: Double, t: Double) -> HSV {
        // (u, saturationScale, valueScale) — no two adjacent stops equal.
        let stops: [(Double, Double, Double)] = [
            (0.00, 1.00, 0.80), (0.07, 1.00, 0.92), (0.18, 1.00, 1.02),
            (0.36, 0.95, 1.10), (0.50, 0.70, 1.18), (0.60, 0.47, 1.24),
            (0.75, 0.45, 1.24), (0.85, 0.64, 1.14), (0.95, 0.94, 1.00),
            (1.00, 1.00, 0.84),
        ]
        var sScale = stops[stops.count - 1].1
        var vScale = stops[stops.count - 1].2
        for i in 0..<(stops.count - 1) where u >= stops[i].0 && u <= stops[i + 1].0 {
            let f = (u - stops[i].0) / (stops[i + 1].0 - stops[i].0)
            sScale = stops[i].1 + (stops[i + 1].1 - stops[i].1) * f
            vScale = stops[i].2 + (stops[i + 1].2 - stops[i].2) * f
            break
        }
        vScale *= 1.08 - 0.20 * t + 0.02 * sin(t * 9)
        sScale *= 1 + 0.03 * sin(t * 7 + u * 3)
        var h = body.h + 42 * (u - 0.5)
        h = h.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        return HSV(h: h, s: min(1, body.s * sScale), v: min(1, body.v * vScale))
    }

    /// Distribution stats of a stream field sampled on the 42×120
    /// shaft grid, and the concept-derived gate predicate above.
    /// Shared by EngineRegression so the shipped profile and the
    /// synthetic concept/flat/dark/hose profiles are judged by
    /// exactly one gate definition.
    struct StreamStats {
        var sRange: Double
        var modalShare: Double
        var paleShare: Double
        var p05Value: Double
        var medianValue: Double
        var hueSpan: Double
    }

    static func streamStats(body: HSV,
                            sample: (Double, Double) -> HSV) -> StreamStats {
        var sats: [Double] = [], vals: [Double] = [], hues: [Double] = []
        var counts: [Int: Int] = [:]
        var pale = 0
        for row in 0..<120 {
            for col in 0..<42 {
                let hsv = sample((Double(col) + 0.5) / 42,
                                 (Double(row) + 0.5) / 120)
                sats.append(hsv.s * 100); vals.append(hsv.v * 100)
                hues.append(hueDelta(from: body.h, to: hsv.h))
                if hsv.s < 0.60 && hsv.v > 0.90 { pale += 1 }
                let rgb = rgb255(from: hsv)
                counts[rgb.r << 16 | rgb.g << 8 | rgb.b, default: 0] += 1
            }
        }
        sats.sort(); vals.sort(); hues.sort()
        func pct(_ a: [Double], _ q: Double) -> Double {
            a[Int(q * Double(a.count - 1))]
        }
        return StreamStats(
            sRange: pct(sats, 0.95) - pct(sats, 0.05),
            modalShare: Double(counts.values.max() ?? 0) / Double(sats.count),
            paleShare: Double(pale) / Double(sats.count),
            p05Value: pct(vals, 0.05),
            medianValue: pct(vals, 0.5),
            hueSpan: pct(hues, 0.95) - pct(hues, 0.05))
    }

    static func streamGatePasses(_ stats: StreamStats) -> Bool {
        stats.sRange >= 40
            && stats.modalShare < 0.025
            && stats.paleShare >= 0.28 && stats.paleShare <= 0.45
            && stats.p05Value >= 62
            && stats.medianValue >= 88
            && stats.hueSpan >= 34
    }
}
