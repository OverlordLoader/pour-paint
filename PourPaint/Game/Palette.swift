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
    static let all: [GameColor] = [
        // Cherry — red, S 77→97 (concept red sample S 98).
        GameColor(id: 0, name: "Cherry", hex: 0xF50732, highlightHex: 0xFF859B, shadowHex: 0x8E163C, symbol: "●"),
        GameColor(id: 1, name: "Tangerine", hex: 0xFF8A00, highlightHex: 0xFFC785, shadowHex: 0xB23D00, symbol: "▲"),
        // Lemon — yellow, S 75→92.
        GameColor(id: 2, name: "Lemon", hex: 0xFFC314, highlightHex: 0xFFE085, shadowHex: 0xAA7018, symbol: "■"),
        // Lime — green, S 72→96 (concept green sample S 98).
        // Green is never the dominant screen color; the hero is teal.
        GameColor(id: 3, name: "Lime", hex: 0x09D626, highlightHex: 0x85FF96, shadowHex: 0x116A35, symbol: "◆"),
        // Mint — the hero teal, S 71→97 (concept cyan sample S 100;
        // hue stays the V2 teal 178°, the concept's cyan reads
        // bluer at ~195° — a hue call, not made here).
        GameColor(id: 4, name: "Mint", hex: 0x07DED8, highlightHex: 0x85FFFC, shadowHex: 0x008A85, symbol: "★"),
        GameColor(id: 5, name: "Sky", hex: 0x0DA5FF, highlightHex: 0x85D2FF, shadowHex: 0x006AB2, symbol: "♥"),
        GameColor(id: 6, name: "Blueberry", hex: 0x2127ED, highlightHex: 0x8588FF, shadowHex: 0x0F139C, symbol: "♦"),
        // Grape — the secondary purple, S 70→89.
        GameColor(id: 7, name: "Grape", hex: 0x571CFF, highlightHex: 0xA485FF, shadowHex: 0x49248F, symbol: "♣"),
        // Bubblegum — the accent pink, S 58→78 (kept softer than
        // Cherry so the pair stays separable by saturation).
        GameColor(id: 8, name: "Bubblegum", hex: 0xFF387B, highlightHex: 0xFF85AE, shadowHex: 0xB21F51, symbol: "♠"),
        // Lagoon — cyan, S 91→97.
        GameColor(id: 9, name: "Lagoon", hex: 0x07BADE, highlightHex: 0x85EBFF, shadowHex: 0x086CAA, symbol: "✚"),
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
