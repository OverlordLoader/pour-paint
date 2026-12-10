import SwiftUI

/// MATCH 5 — Cosmetic unlock shop.
///
/// 9 tube styles, 7 backgrounds, 4 paint finishes. ALL buyable with
/// earned coins only, switchable anytime, owned state persisted. Every
/// preview is code-drawn; no art assets are used.
struct ShopView: View {
    @ObservedObject private var retention = RetentionStore.shared
    @State private var shopMessage: String? = nil
    @State private var selectedSection = 0

    private var sectionTitle: String {
        ["Tube Styles", "Backgrounds", "Paint Finishes"][selectedSection]
    }

    private var sectionItems: [Cosmetic] {
        [Cosmetics.tubeStyles, Cosmetics.backgrounds, Cosmetics.finishes][selectedSection]
    }

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(spacing: 16) {
                    balanceHeader
                    if let message = shopMessage {
                        Text(message)
                            .font(.caption.bold())
                            .foregroundColor(Color(hex: 0xFFD60A))
                            .padding(10)
                            .background(Color.black.opacity(0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    // Landscape: one section at a time in a two-column
                    // grid, instead of three stacked full-width lists.
                    Picker("Section", selection: $selectedSection) {
                        Text("Tube Styles").tag(0)
                        Text("Backgrounds").tag(1)
                        Text("Paint Finishes").tag(2)
                    }
                    .pickerStyle(.segmented)
                    // Dark scheme: the default light-scheme segmented
                    // control renders unselected labels near-black on the
                    // dark background; dark keeps them light and readable.
                    .colorScheme(.dark)
                    shopSection(title: sectionTitle, items: sectionItems)
                    Text("Everything here is bought with coins you earn by playing. No gems, no real money, no ads to unlock a style.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                    Spacer(minLength: 8)
                }
                .padding()
            }
        }
        .navigationTitle("Paint Shop")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Paint Shop").font(.headline).foregroundColor(.white)
            }
            ToolbarItem(placement: .primaryAction) {
                CoinPill(coins: retention.coins)
            }
        }
    }

    private var balanceHeader: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "bag.fill")
                    .font(.title2)
                    .foregroundColor(Color(hex: 0xFFD60A))
                Text("Spend coins you earned")
                    .font(.headline)
                    .foregroundColor(.white)
            }
            HStack(spacing: 6) {
                Text("Balance:")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.75))
                CoinPill(coins: retention.coins)
            }
            Text("Win levels, finish the Daily Painting, and claim rewards to earn more.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))
                .multilineTextAlignment(.center)
        }
    }

    private func shopSection(title: String, items: [Cosmetic]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title.uppercased())
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.85))
                Spacer()
                Text("\(items.filter { retention.isOwned($0) }.count)/\(items.count) owned")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2),
                      spacing: 12) {
                ForEach(items) { item in
                    shopRow(item)
                }
            }
        }
    }

    private func shopRow(_ item: Cosmetic) -> some View {
        HStack(spacing: 12) {
            preview(for: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.headline)
                    .foregroundColor(.white)
                Text(item.blurb)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(2)
            }
            Spacer()
            actionButton(for: item)
        }
        .padding(12)
        .background(Color.white.opacity(retention.isEquipped(item) ? 0.20 : 0.10))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(retention.isEquipped(item) ? Color(hex: 0xFFD60A) : Color.clear, lineWidth: 2)
        )
    }

    @ViewBuilder
    private func preview(for item: Cosmetic) -> some View {
        switch item.kind {
        case .tubeStyle:
            MiniPaintTube(colors: [0, 2, 5, 7], style: item,
                          finish: retention.equippedFinish,
                          tubeWidth: 34, bandHeight: 11)
        case .background:
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [Color(hex: item.primaryHex), Color(hex: item.secondaryHex)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 44, height: 58)
                .overlay(
                    Circle().fill(Color.white.opacity(0.8)).frame(width: 4, height: 4)
                        .offset(x: -10, y: -16)
                )
                .overlay(
                    Circle().fill(Color(hex: item.accentHex)).frame(width: 10, height: 10)
                        .offset(x: 10, y: 14)
                )
        case .finish:
            VStack(spacing: 3) {
                ForEach([0, 5, 2], id: \.self) { c in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Palette.color(id: c).swiftUIColor)
                        .frame(width: 44, height: 14)
                        .overlay(
                            item.id == "finish-glossy"
                            ? AnyView(RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white.opacity(0.35)).frame(width: 44, height: 4)
                                .offset(y: -4))
                            : item.id == "finish-glitter"
                            ? AnyView(HStack(spacing: 5) {
                                Circle().fill(Color.white).frame(width: 3, height: 3)
                                Circle().fill(Color.white).frame(width: 3, height: 3)
                              })
                            : AnyView(EmptyView())
                        )
                        .shadow(color: item.id == "finish-neon"
                                ? Palette.color(id: c).swiftUIColor : .clear, radius: 5)
                }
            }
            .frame(width: 44, height: 58)
        }
    }

    @ViewBuilder
    private func actionButton(for item: Cosmetic) -> some View {
        if retention.isEquipped(item) {
            Label("Equipped", systemImage: "checkmark.circle.fill")
                .font(.caption.bold())
                .foregroundColor(.green)
                .accessibilityIdentifier("shop-equipped-\(item.id)")
        } else if retention.isOwned(item) {
            Button("Equip") {
                if retention.equipCosmetic(id: item.id) {
                    shopMessage = "\(item.name) equipped."
                    SoundManager.shared.play(.click)
                }
            }
            .font(.headline)
            .foregroundColor(Color(hex: Studio.panel))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(hex: 0xFFD60A))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("shop-equip-\(item.id)")
        } else {
            Button {
                if retention.buyCosmetic(id: item.id) {
                    shopMessage = "\(item.name) unlocked — tap Equip to use it."
                    SoundManager.shared.play(.win)
                    Haptics.complete()
                } else {
                    shopMessage = "Not enough coins for \(item.name) (\(item.price) coins). Win levels to earn more."
                }
            } label: {
                HStack(spacing: 4) {
                    ZStack {
                        Circle().fill(Color(hex: 0xFFD60A)).frame(width: 16, height: 16)
                        Text("C").font(.system(size: 10, weight: .black))
                            .foregroundColor(Color(hex: Studio.panel))
                    }
                    Text("\(item.price)")
                        .font(.headline)
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("shop-buy-\(item.id)")
        }
    }
}
