import SwiftUI

struct LevelSelectView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared
    @State private var showSettings = false
    @State private var showNoHearts = false
    @State private var adMessage: String?
    @State private var setClaimMessage: String?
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
                        // MATCH 15 — themed sets are the map structure:
                        // Sunset (1–17), Ocean (18–34), Galaxy (35–50),
                        // each with its header, per-set progress, and
                        // set-reward state. (The Gallery sheet's 10-level
                        // Gallery sets are a different grouping.)
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(ThemedSet.all.indices, id: \.self) { set in
                                themedSetSection(set)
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
                                entryRow(icon: "bag.fill", color: Palette.color(id: 8).swiftUIColor,
                                         title: "Paint Shop",
                                         subtitle: "\(retention.coins) coins")
                            }
                            .accessibilityIdentifier("shop-entry")
                            NavigationLink(value: Route.endlessHub) {
                                entryRow(icon: progress.hasCompletedLevel50 ? "infinity" : "lock.fill",
                                         color: Palette.color(id: 5).swiftUIColor,
                                         title: "Endless",
                                         subtitle: progress.hasCompletedLevel50
                                            ? "Best streak \(retention.endlessBestStreak)"
                                            : "Finish level 50")
                            }
                            .accessibilityIdentifier("endless-entry")
                            NavigationLink(value: Route.stats) {
                                entryRow(icon: "chart.bar.fill", color: Palette.color(id: 1).swiftUIColor,
                                         title: "Artist Stats",
                                         subtitle: "Lv \(retention.artistLevel) · \(retention.winStreak)-win streak")
                            }
                            .accessibilityIdentifier("stats-entry")
                            NavigationLink(value: Route.blendLab(BlendFixtures.blendTutorial.id)) {
                                entryRow(icon: "flask.fill", color: Palette.color(id: 3).swiftUIColor,
                                         title: "Mix Lab",
                                         subtitle: "Blend, mix & layer — 3 puzzles")
                            }
                            .accessibilityIdentifier("mixlab-entry")
                            NavigationLink(value: Route.weeklyRace) {
                                entryRow(icon: "trophy.fill", color: Color(hex: 0xFFD60A),
                                         title: "Weekly Race",
                                         subtitle: "\(retention.weeklyStars) stars this week")
                            }
                            .accessibilityIdentifier("weekly-race-entry")
                            NavigationLink(value: Route.codex) {
                                entryRow(icon: "book.fill", color: Palette.color(id: 5).swiftUIColor,
                                         title: "Pigment Codex",
                                         subtitle: "\(retention.codexFoundCount)/\(Palette.all.count) pigments found")
                            }
                            .accessibilityIdentifier("codex-entry")
                            NavigationLink(value: Route.achievements) {
                                entryRow(icon: "rosette", color: Palette.color(id: 8).swiftUIColor,
                                         title: "Achievements",
                                         subtitle: "\(earnedAchievements)/\(Achievements.catalog.count) earned")
                            }
                            .accessibilityIdentifier("achievements-entry")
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
        .alert("Set reward claimed", isPresented: Binding(get: { setClaimMessage != nil }, set: { if !$0 { setClaimMessage = nil } })) {
            Button("Nice!", role: .cancel) {}
        } message: { Text(setClaimMessage ?? "") }
        .tint(Color(hex: 0xFFD60A))
    }

    /// Completed ladder levels (any stars) — the input for themed-set
    /// completion, achievements, and the set-reward claim.
    private var completedLevels: Set<Int> {
        Set((0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 })
    }

    private var earnedAchievements: Int {
        Achievements.statuses(for: currentAchievementProgress(retention: retention, progress: progress))
            .filter { $0.earned }.count
    }

    /// One themed set's map section: header (name, range, progress,
    /// reward state) + its level cells.
    private func themedSetSection(_ set: Int) -> some View {
        let info = ThemedSet.all[set]
        let done = ThemedSet.completedCount(set: set, completedLevels: completedLevels)
        let total = info.range.count
        let complete = done == total
        let claimed = retention.isThemedSetRewardClaimed(set)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("\(info.name) · \(info.label)")
                    .font(.headline)
                    .foregroundColor(.white)
                Text("\(done)/\(total)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
                if claimed {
                    Text("Reward claimed ✓")
                        .font(.caption.bold())
                        .foregroundColor(.green)
                } else if complete {
                    Button("Claim \(CoinRules.themedSetChestCoins) coins") {
                        if let outcome = retention.claimThemedSetReward(set: set, completedLevels: completedLevels) {
                            setClaimMessage = "\(info.name) set complete! +\(outcome.coins) coins"
                                + (outcome.cosmetic.map { " + \($0.name)" } ?? "")
                        }
                    }
                    .font(.caption.bold())
                    .foregroundColor(Color(hex: Studio.panel))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color(hex: 0xFFD60A))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("themed-set-claim-\(set)")
                } else {
                    Text("Reward at completion")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(Array(info.range), id: \.self) { i in
                    levelCell(i)
                }
            }
        }
        .accessibilityIdentifier("themed-set-\(info.name.lowercased())")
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
