import SwiftUI

struct LevelSelectView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared
    @State private var showSettings = false
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)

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
                    NavigationLink(value: Route.daily) {
                        HStack(spacing: 10) {
                            Image(systemName: "flame.fill")
                                .foregroundColor(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Daily Painting")
                                    .font(.headline)
                                    .foregroundColor(.white)
                                Text(retention.isDailyDone()
                                     ? "Done today · \(retention.dailyStreak)-day streak"
                                     : "Today's painting · \(retention.dailyStreak)-day streak")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.75))
                            }
                            Spacer()
                            if retention.isDailyDone() {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                            Image(systemName: "chevron.right")
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    .accessibilityIdentifier("daily-entry")
                    HStack(spacing: 10) {
                        NavigationLink(value: Route.rewards) {
                            VStack(spacing: 4) {
                                Image(systemName: "gift.fill")
                                    .font(.title3)
                                    .foregroundColor(Color(hex: 0xFFD60A))
                                Text("Rewards")
                                    .font(.caption.bold())
                                    .foregroundColor(.white)
                                Text("Day \(retention.rewardTrackDay)/7")
                                    .font(.caption2)
                                    .foregroundColor(.white.opacity(0.6))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .accessibilityIdentifier("rewards-entry")
                        NavigationLink(value: Route.shop) {
                            VStack(spacing: 4) {
                                Image(systemName: "bag.fill")
                                    .font(.title3)
                                    .foregroundColor(Color(hex: 0xFF5FD2))
                                Text("Paint Shop")
                                    .font(.caption.bold())
                                    .foregroundColor(.white)
                                Text("\(retention.coins) coins")
                                    .font(.caption2)
                                    .foregroundColor(.white.opacity(0.6))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .accessibilityIdentifier("shop-entry")
                        NavigationLink(value: Route.endlessHub) {
                            VStack(spacing: 4) {
                                Image(systemName: progress.hasCompletedLevel50 ? "infinity" : "lock.fill")
                                    .font(.title3)
                                    .foregroundColor(Color(hex: 0x3AB6FF))
                                Text("Endless")
                                    .font(.caption.bold())
                                    .foregroundColor(.white)
                                Text(progress.hasCompletedLevel50
                                     ? "Best streak \(retention.endlessBestStreak)"
                                     : "Finish level 50")
                                    .font(.caption2)
                                    .foregroundColor(.white.opacity(0.6))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .accessibilityIdentifier("endless-entry")
                    }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(0..<PaintLevelGenerator.totalLevels, id: \.self) { i in
                            levelCell(i)
                        }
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
