import SwiftUI

struct LevelSelectView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared
    @State private var showSettings = false
    @State private var showNoHearts = false
    @State private var adMessage: String?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 10)

    /// Navigation for level cells: ContentView owns the path, so cells
    /// are Buttons that ask it to push. (A plain NavigationLink cannot
    /// gate a tap — a challenge level with 0 hearts must show the
    /// refill alert instead of navigating.)
    let onPlayLevel: (Int) -> Void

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
                            NavigationLink(value: Route.stats) {
                                entryRow(icon: "chart.bar.fill", color: Color(hex: 0xFF8A00),
                                         title: "Artist Stats",
                                         subtitle: "Lv \(retention.artistLevel) · \(retention.winStreak)-win streak")
                            }
                            .accessibilityIdentifier("stats-entry")
                            NavigationLink(value: Route.blendLab(BlendFixtures.blendTutorial.id)) {
                                entryRow(icon: "flask.fill", color: Color(hex: 0x7ED957),
                                         title: "Mix Lab",
                                         subtitle: "Blend, mix & layer — 3 puzzles")
                            }
                            .accessibilityIdentifier("mixlab-entry")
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
        .alert("No Hearts", isPresented: $showNoHearts) {
            Button("Watch Ad for +1 Heart") {
                AdsManager.shared.showRewarded { earned in
                    if earned {
                        _ = retention.grantChallengeHeart()
                    } else {
                        adMessage = "No ad available — try again later."
                    }
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("No hearts — next heart in \(retention.minutesUntilNextHeart ?? 30) min. Watch an ad for +1 heart now, or play another level.")
        }
        .alert("Paint help", isPresented: Binding(get: { adMessage != nil }, set: { if !$0 { adMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(adMessage ?? "") }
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

    /// MATCH 8 — challenge (flame, orange) and Masterpiece (crown, gold)
    /// badges. Level 30 shows both. Badges show on locked cells too.
    private func levelBadges(_ kind: LevelKind) -> some View {
        HStack(spacing: 3) {
            if kind.isChallenge {
                Image(systemName: "flame.fill")
                    .font(.system(size: 9))
                    .foregroundColor(.orange)
            }
            if kind.isMasterpiece {
                Image(systemName: "crown.fill")
                    .font(.system(size: 9))
                    .foregroundColor(Color(hex: 0xFFD60A))
            }
        }
    }

    private func levelAccessibilityLabel(_ i: Int) -> String {
        let kind = PaintLevelGenerator.kind(for: i)
        var parts = ["Level \(i + 1)"]
        if kind.isChallenge { parts.append("Challenge") }
        if kind.isMasterpiece { parts.append("Masterpiece") }
        parts.append("\(progress.stars(for: i)) stars")
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private func levelCell(_ i: Int) -> some View {
        let kind = PaintLevelGenerator.kind(for: i)
        if i < progress.unlocked {
            Button {
                SoundManager.shared.play(.click)
                Haptics.tap()
                // MATCH 7 — entering a challenge level needs a heart.
                if kind.isChallenge && retention.challengeHearts == 0 {
                    showNoHearts = true
                } else {
                    onPlayLevel(i)
                }
            } label: {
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
                    if kind != .normal {
                        levelBadges(kind)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
            }
            .accessibilityLabel(levelAccessibilityLabel(i))
            .accessibilityIdentifier("level-\(i + 1)")
        } else {
            VStack(spacing: 5) {
                Image(systemName: "lock.fill")
                    .foregroundColor(.white.opacity(0.35))
                if kind != .normal {
                    levelBadges(kind)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            .accessibilityLabel(levelAccessibilityLabel(i))
            .accessibilityIdentifier("level-\(i + 1)")
        }
    }
}
