import SwiftUI

/// Shared code-drawn pieces for the retention screens. Everything here is
/// drawn in code — no image assets. Dense and colorful by design: the
/// LOOK-FUN rule means these screens must read as a game, not a blank list.

/// Gold coin pill with the spendable balance. Shown wherever spending
/// happens (home, levels, shop, game HUD).
struct CoinPill: View {
    var coins: Int

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().fill(Color(hex: 0xFFD60A)).frame(width: 18, height: 18)
                Text("C").font(.system(size: 11, weight: .black))
                    .foregroundColor(Color(hex: 0x2B1B4D))
            }
            // The number never wraps vertically (a 3-digit balance
            // stacked as 1/4/0 on the 160pt panel): one line, shrinking.
            Text("\(coins)")
                .font(.subheadline)
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("coin-balance")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.14))
        .clipShape(Capsule())
    }
}

/// A code-drawn paint tube: glossy bands bottom -> top inside a glass
/// outline, honoring a tube style (stroke/rim color) and a paint finish
/// (glossy shine, matte flat, glitter sparkle, neon glow). The bands are
/// the Batch 1 glossy band images, hue-rotated to each game color's exact
/// hue; the glass outline and finish effects stay code-drawn, so the shop's
/// tube styles and finishes still dress the tube.
struct MiniPaintTube: View {
    var colors: [Int]              // color ids, bottom -> top
    var style: Cosmetic? = nil
    var finish: Cosmetic? = nil
    var tubeWidth: CGFloat = 56
    var bandHeight: CGFloat = 24
    var tubePadding: CGFloat = 7
    var showNumbers: Bool = false

    private var styleID: String { style?.id ?? "tube-classic" }
    private var finishID: String { finish?.id ?? "finish-glossy" }

    var body: some View {
        VStack(spacing: 3) {
            ForEach((0..<max(colors.count, 1)).reversed(), id: \.self) { i in
                if i < colors.count {
                    let color = Palette.color(id: colors[i])
                    ZStack {
                        if let band = BatchOne.bandImage(for: colors[i]) {
                            Image(uiImage: band)
                                .resizable()
                                .frame(width: tubeWidth, height: bandHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .shadow(color: finishID == "finish-neon" ? color.swiftUIColor : .clear,
                                        radius: finishID == "finish-neon" ? 6 : 0)
                                .opacity(finishID == "finish-matte" ? 0.92 : 1)
                        } else {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(color.swiftUIColor)
                                .frame(width: tubeWidth, height: bandHeight)
                                .shadow(color: finishID == "finish-neon" ? color.swiftUIColor : .clear,
                                        radius: finishID == "finish-neon" ? 6 : 0)
                            if finishID == "finish-glossy" {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.white.opacity(0.35))
                                    .frame(width: tubeWidth, height: 6)
                                    .offset(y: -bandHeight / 2 + 5)
                            }
                        }
                        if finishID == "finish-glitter" {
                            HStack(spacing: 6) {
                                ForEach(0..<3, id: \.self) { _ in
                                    Circle().fill(Color.white).frame(width: 3, height: 3)
                                }
                            }
                        }
                        if showNumbers {
                            Text("\(colors[i] + 1)")
                                .font(.caption2.bold())
                                .foregroundColor(.white)
                                .shadow(color: .black.opacity(0.6), radius: 2)
                        }
                    }
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: tubeWidth, height: bandHeight)
                }
            }
        }
        .padding(tubePadding)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .stroke(style?.swiftUIColor ?? Color.white.opacity(0.55),
                        lineWidth: styleID == "tube-neon" ? 4 : 3)
        )
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.white.opacity(styleID == "tube-frosted" ? 0.16 : 0.05))
        )
    }
}

extension Cosmetic {
    var swiftUIColor: Color { Color(hex: primaryHex) }
}

/// Equipped-background gradient over the Batch 1 starfield, with a fixed
/// starfield. The starfield is the base (aspect-fill, no distortion) and
/// the equipped gradient sits over it at half strength, so the bright
/// nebula stays visible but never fights the paint (the review's "lower
/// its contrast"). The star positions are fixed (not random per render)
/// so the screen never shimmers.
struct RetentionBackground: View {
    var background: Cosmetic

    private static let stars: [(CGFloat, CGFloat, CGFloat)] = [
        (0.08, 0.12, 3), (0.22, 0.05, 2), (0.38, 0.16, 3), (0.55, 0.07, 2),
        (0.71, 0.14, 3), (0.88, 0.06, 2), (0.94, 0.22, 3), (0.12, 0.30, 2),
        (0.30, 0.26, 2), (0.48, 0.32, 3), (0.66, 0.28, 2), (0.82, 0.34, 3),
        (0.05, 0.48, 2), (0.95, 0.48, 2), (0.18, 0.62, 3), (0.85, 0.64, 2),
        (0.40, 0.72, 2), (0.60, 0.70, 3), (0.10, 0.84, 2), (0.92, 0.84, 3),
        (0.28, 0.92, 2), (0.74, 0.92, 2),
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Image("background-starfield")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                LinearGradient(
                    colors: [Color(hex: background.primaryHex), Color(hex: background.secondaryHex)],
                    startPoint: .top, endPoint: .bottom)
                    .opacity(0.5)
                ForEach(Self.stars.indices, id: \.self) { i in
                    let star = Self.stars[i]
                    Circle()
                        .fill(Color.white.opacity(0.7))
                        .frame(width: star.2, height: star.2)
                        .position(x: geo.size.width * star.0, y: geo.size.height * star.1)
                }
                // Soft glow blobs in the background's accent color.
                Circle()
                    .fill(Color(hex: background.accentHex).opacity(0.20))
                    .frame(width: 180, height: 180)
                    .blur(radius: 40)
                    .position(x: geo.size.width * 0.85, y: geo.size.height * 0.18)
                Circle()
                    .fill(Color(hex: background.accentHex).opacity(0.14))
                    .frame(width: 150, height: 150)
                    .blur(radius: 40)
                    .position(x: geo.size.width * 0.12, y: geo.size.height * 0.75)
            }
        }
        // The GeometryReader itself must ignore the safe area: inside a
        // NavigationStack the body is 45pt shorter than the screen (the
        // inline bar), so a safe-area-sized reader left a grey band at
        // the bottom of every retention screen. With this, geo.size is
        // the full screen and the starfield + gradient cover it.
        .ignoresSafeArea()
    }
}

/// Small star row (filled/empty) used on daily/endless result cards.
struct StarRow: View {
    var stars: Int
    var size: CGFloat = 18

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < stars ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundColor(.yellow)
            }
        }
    }
}
