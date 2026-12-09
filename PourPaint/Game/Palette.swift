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
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0)
    }
}

// MARK: - Game palette

/// One liquid color. Candy-bright so every pour reads instantly.
struct GameColor: Identifiable, Equatable, Hashable {
    let id: Int
    let name: String
    let hex: UInt32
    /// Distinct shape per color (v2 spec §4.2): color-independent
    /// identification without numerals. Default mode shows the symbol on
    /// supply pills; numerals appear only in color-ID accessibility mode.
    let symbol: String

    var swiftUIColor: Color { Color(hex: hex) }
    var skColor: SKColor { SKColor(hex: hex) }
    var darkSK: SKColor { SKColor(hex: hex).darkened(0.30) }
    var lightSK: SKColor { SKColor(hex: hex).lightened(0.38) }
}

enum Palette {
    static let all: [GameColor] = [
        GameColor(id: 0, name: "Cherry", hex: 0xFF3B5C, symbol: "●"),
        GameColor(id: 1, name: "Tangerine", hex: 0xFF8A00, symbol: "▲"),
        GameColor(id: 2, name: "Lemon", hex: 0xFFD60A, symbol: "■"),
        GameColor(id: 3, name: "Lime", hex: 0x7ED957, symbol: "◆"),
        GameColor(id: 4, name: "Mint", hex: 0x00C2A8, symbol: "★"),
        GameColor(id: 5, name: "Sky", hex: 0x3AB6FF, symbol: "♥"),
        GameColor(id: 6, name: "Blueberry", hex: 0x5B5FE9, symbol: "♦"),
        GameColor(id: 7, name: "Grape", hex: 0xA259FF, symbol: "♣"),
        GameColor(id: 8, name: "Bubblegum", hex: 0xFF5FD2, symbol: "♠"),
        GameColor(id: 9, name: "Lagoon", hex: 0x00B4D8, symbol: "✚"),
    ]

    static func color(id: Int) -> GameColor {
        all[id % all.count]
    }

    /// Distinct shape for a color id (see GameColor.symbol).
    static func symbol(id: Int) -> String {
        color(id: id).symbol
    }
}

// MARK: - Studio tokens (V2 spec §2.1)
//
// The premium paint-studio surfaces, used consistently for structural
// chrome — backgrounds, panels, raised cards, the gold accent. The
// functional gold 0xFFD60A (stars, lessons, progress) stays where it
// is: it is the legible call-to-action gold, while the token gold
// 0xF0D384 is the softer decorative accent. Pigments keep their V2
// hexes (e.g. Lime highlight 0x9FF081 / body 0x35BC48 / shadow
// 0x116A35); no extra neon is introduced.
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
}
