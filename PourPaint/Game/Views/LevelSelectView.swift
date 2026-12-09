import SwiftUI

struct LevelSelectView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared
    @State private var showSettings = false
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 10)

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill").foregroundColor(.yellow)
                            Text("\(progress.totalStars) / \(PaintLevelGenerator.totalLevels * 3)")
                                .font(.headline)
                                .foregroundColor(.white)
                        }
                        Spacer()
                        CoinPill(coins: retention.coins)
                    }
                    .padding(.top, 8)
                    HStack(alignment: .top, spacing: 16) {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(0..<PaintLevelGenerator.totalLevels, id: \.self) { i in
                                levelCell(i)
                            }
                        }
                        VStack(spacing: 10) {
                            NavigationLink(value: Route.daily) {
                                entryRow(icon: "flame.fill", color: .orange,
                                         title: "Daily Painting",
                                         subtitle: retention.isDailyDone()
                                            ? "Done today · \(retention.dailyStreak)-day streak"
                                            : "Today's painting · \(retention.dailyStreak)-day streak",
                                         trailing: retention.isDailyDone() ? "checkmark.circle.fill" : nil)
                            }
                            .accessibilityIdentifier("daily-entry")
                            NavigationLink(value: Route.rewards) {
                                entryRow(icon: "gift.fill", color: Color(hex: 0xFFD60A),
                                         title: "Rewards",
                                         subtitle: "Day \(retention.rewardTrackDay) of 7")
                            }
                            .accessibilityIdentifier("rewards-entry")
                            NavigationLink(value: Route.shop) {
                                entryRow(icon: "bag.fill", color: Color(hex: 0xFF5FD2),
                                         title: "Paint Shop",
                                         subtitle: "\(retention.coins) coins")
                            }
                            .accessibilityIdentifier("shop-entry")
                            NavigationLink(value: Route.endlessHub) {
                                entryRow(icon: progress.hasCompletedLevel50 ? "infinity" : "lock.fill",
                                         color: Color(hex: 0x3AB6FF),
                                         title: "Endless",
                                         subtitle: progress.hasCompletedLevel50
                                            ? "Best streak \(retention.endlessBestStreak)"
                                            : "Finish level 50")
                            }
                            .accessibilityIdentifier("endless-entry")
                        }
                        .frame(width: 200)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Levels")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Levels")
                    .font(.headline)
                    .foregroundColor(.white)
                    .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    SoundManager.shared.play(.click)
                    Haptics.tap()
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundColor(.white.opacity(0.85))
                }
                .accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .tint(Color(hex: 0xFFD60A))
    }

    /// One entry in the landscape side column: icon + title + subtitle.
    private func entryRow(icon: String, color: Color, title: String,
                          subtitle: String, trailing: String? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
            }
            Spacer()
            if let trailing {
                Image(systemName: trailing)
                    .foregroundColor(.green)
            }
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
        .padding(10)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func levelCell(_ i: Int) -> some View {
        if i < progress.unlocked {
            NavigationLink(value: Route.game(i)) {
                VStack(spacing: 5) {
                    Text("\(i + 1)")
                        .font(.headline)
                        .foregroundColor(.white)
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { s in
                            Image(systemName: s < progress.stars(for: i) ? "star.fill" : "star")
                                .font(.system(size: 9))
                                .foregroundColor(.yellow)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
            }
            .accessibilityLabel("Level \(i + 1), \(progress.stars(for: i)) stars")
            .accessibilityIdentifier("level-\(i + 1)")
        } else {
            Image(systemName: "lock.fill")
                .foregroundColor(.white.opacity(0.35))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
        }
    }
}
