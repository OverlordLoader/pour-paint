import Foundation

/// MATCH 5 — Cosmetic unlock shop catalog.
///
/// All items are bought with earned coins only, switchable anytime, and
/// owned state persists in RetentionStore. Styles are CODE-DRAWN (colors,
/// shapes, finishes) — no Batch 1 art assets are used or referenced.
///
/// Catalog sizes: 10 tube styles, 7 backgrounds, 4 paint finishes.
/// `primaryHex` / `secondaryHex` / `accentHex` mean, per kind:
/// - tube style: stroke color / rim color / glow or deco color
/// - background: gradient top / gradient bottom / glow accent
/// - finish: band highlight / band edge / sparkle color
enum CosmeticKind: String, Codable, CaseIterable {
    case tubeStyle
    case background
    case finish
}

struct Cosmetic: Identifiable, Equatable, Hashable, Codable {
    let id: String
    let kind: CosmeticKind
    let name: String
    let price: Int
    let blurb: String
    let primaryHex: UInt32
    let secondaryHex: UInt32
    let accentHex: UInt32
}

enum Cosmetics {
    static let tubeStyles: [Cosmetic] = [
        Cosmetic(id: "tube-classic", kind: .tubeStyle, name: "Classic Glass", price: 0,
                 blurb: "The original clear tube. Clean and bright.",
                 primaryHex: 0xFFFFFF, secondaryHex: 0xFFFFFF, accentHex: 0xFFFFFF),
        Cosmetic(id: "tube-test", kind: .tubeStyle, name: "Test Tube", price: 60,
                 blurb: "Slim lab glass with a sky-blue rim.",
                 primaryHex: 0xBFE8FF, secondaryHex: 0x3AB6FF, accentHex: 0x3AB6FF),
        Cosmetic(id: "tube-vintage", kind: .tubeStyle, name: "Vintage Glass", price: 80,
                 blurb: "Warm amber glass, like an old apothecary jar.",
                 primaryHex: 0xFFC46B, secondaryHex: 0xFF8A00, accentHex: 0xFFD60A),
        Cosmetic(id: "tube-tall", kind: .tubeStyle, name: "Tall Neck", price: 100,
                 blurb: "A long elegant neck in soft mint.",
                 primaryHex: 0xBFF5E3, secondaryHex: 0x00C2A8, accentHex: 0x00C2A8),
        Cosmetic(id: "tube-candy", kind: .tubeStyle, name: "Candy Stripe", price: 120,
                 blurb: "Bubblegum pink stripes all the way down.",
                 primaryHex: 0xFF5FD2, secondaryHex: 0xFF8AB8, accentHex: 0xFF5FD2),
        Cosmetic(id: "tube-neon", kind: .tubeStyle, name: "Neon Glow", price: 150,
                 blurb: "Electric outline that hums in the dark.",
                 primaryHex: 0x7DF9FF, secondaryHex: 0x00E5FF, accentHex: 0x00E5FF),
        Cosmetic(id: "tube-frosted", kind: .tubeStyle, name: "Frosted Glass", price: 140,
                 blurb: "Soft frosted glass in pale lavender.",
                 primaryHex: 0xD9C8FF, secondaryHex: 0xA259FF, accentHex: 0xA259FF),
        Cosmetic(id: "tube-golden", kind: .tubeStyle, name: "Golden Rim", price: 180,
                 blurb: "A rich gold rim for masterpieces only.",
                 primaryHex: 0xFFD60A, secondaryHex: 0xFF8A00, accentHex: 0xFFD60A),
        Cosmetic(id: "tube-galaxy", kind: .tubeStyle, name: "Galaxy Tube", price: 200,
                 blurb: "Deep violet glass dusted with stars.",
                 primaryHex: 0xA259FF, secondaryHex: 0x5B5FE9, accentHex: 0xFFD60A),
        Cosmetic(id: "tube-rainbow", kind: .tubeStyle, name: "Rainbow Swirl", price: 220,
                 blurb: "Every color at once. The loudest tube we make.",
                 primaryHex: 0xFF3B5C, secondaryHex: 0xFFD60A, accentHex: 0x3AB6FF),
    ]

    static let backgrounds: [Cosmetic] = [
        Cosmetic(id: "bg-starlit", kind: .background, name: "Starlit Purple", price: 0,
                 blurb: "The classic deep-purple starry night.",
                 primaryHex: 0x2B1B4D, secondaryHex: 0x17102E, accentHex: 0xA259FF),
        Cosmetic(id: "bg-sunset", kind: .background, name: "Sunset Dusk", price: 80,
                 blurb: "Burnt orange melting into plum.",
                 primaryHex: 0xFF6B35, secondaryHex: 0x4A1942, accentHex: 0xFFD60A),
        Cosmetic(id: "bg-ocean", kind: .background, name: "Ocean Deep", price: 100,
                 blurb: "Deep teal water, calm and endless.",
                 primaryHex: 0x0B3D66, secondaryHex: 0x03182B, accentHex: 0x00C2A8),
        Cosmetic(id: "bg-forest", kind: .background, name: "Forest Mist", price: 120,
                 blurb: "Cool green shade under tall trees.",
                 primaryHex: 0x1E5B3F, secondaryHex: 0x0C241A, accentHex: 0x7ED957),
        Cosmetic(id: "bg-candy", kind: .background, name: "Candy Pop", price: 150,
                 blurb: "Bubblegum pink crashing into blueberry.",
                 primaryHex: 0xFF5FD2, secondaryHex: 0x5B5FE9, accentHex: 0xFFD60A),
        Cosmetic(id: "bg-midnight", kind: .background, name: "Midnight Galaxy", price: 200,
                 blurb: "Near-black sky, thick with stars.",
                 primaryHex: 0x0B0B2A, secondaryHex: 0x1B0B3D, accentHex: 0xFF5FD2),
        Cosmetic(id: "bg-sunrise", kind: .background, name: "Sunrise Peach", price: 180,
                 blurb: "Peach morning light over warm rose.",
                 primaryHex: 0xFFB347, secondaryHex: 0xFF5E78, accentHex: 0xFFD60A),
    ]

    static let finishes: [Cosmetic] = [
        Cosmetic(id: "finish-glossy", kind: .finish, name: "Glossy", price: 0,
                 blurb: "Wet shine on every band. The house look.",
                 primaryHex: 0xFFFFFF, secondaryHex: 0xFFFFFF, accentHex: 0xFFFFFF),
        Cosmetic(id: "finish-matte", kind: .finish, name: "Matte", price: 50,
                 blurb: "Flat, soft, no shine — chalk-paint calm.",
                 primaryHex: 0xE8E0D0, secondaryHex: 0xE8E0D0, accentHex: 0xE8E0D0),
        Cosmetic(id: "finish-glitter", kind: .finish, name: "Glitter", price: 100,
                 blurb: "Sparkle dust caught in the paint.",
                 primaryHex: 0xFFFFFF, secondaryHex: 0xFFD60A, accentHex: 0xFFD60A),
        Cosmetic(id: "finish-neon", kind: .finish, name: "Neon", price: 150,
                 blurb: "Bands that glow like a sign at night.",
                 primaryHex: 0x7DF9FF, secondaryHex: 0x00E5FF, accentHex: 0x00E5FF),
    ]

    /// Catalog order is the day-7 chest grant order: first unowned wins.
    static let all: [Cosmetic] = tubeStyles + backgrounds + finishes

    static let defaultOwnedIDs: Set<String> = ["tube-classic", "bg-starlit", "finish-glossy"]

    static func cosmetic(id: String) -> Cosmetic? {
        all.first { $0.id == id }
    }
}
