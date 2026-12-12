import SwiftUI

/// Package C screens (MATCH 13-17): Weekly Race, Pigment Codex,
/// Achievements, and the shareable daily result card. Every row is live
/// on-device data — no fake players, nothing for sale, no network.

// MARK: - Shared bits

/// The live achievement inputs, from the two stores.
func currentAchievementProgress(retention: RetentionStore, progress: ProgressStore) -> AchievementProgress {
    let completed = Set((0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 })
    let themedCompleted = Set(ThemedSet.all.indices.filter { ThemedSet.isComplete(set: $0, completedLevels: completed) })
    return AchievementProgress(
        totalWins: retention.totalWins,
        totalStars: progress.totalStars,
        artistLevel: retention.artistLevel,
        dailyStreak: retention.dailyStreak,
        dailyCompletedCount: retention.dailyCompletedCount,
        codexFoundCount: retention.codexFoundCount,
        themedSetsCompleted: themedCompleted,
        endlessBestStreak: retention.endlessBestStreak)
}

private struct PackageCCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - MATCH 13: Weekly race

struct WeeklyRaceView: View {
    @ObservedObject private var retention = RetentionStore.shared
    @State private var notice: String?

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PackageCCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Weekly Race")
                                .font(.title2.bold())
                                .foregroundColor(.white)
                                .accessibilityIdentifier("weekly-race-screen")
                            if let key = retention.weeklyWeekKey {
                                Text(WeeklyRace.displayWeek(for: key))
                                    .font(.subheadline)
                                    .foregroundColor(.white.opacity(0.75))
                            }
                            Text("\(retention.weeklyStars) stars this week")
                                .font(.headline)
                                .foregroundColor(Color(hex: 0xFFD60A))
                            Text("Resets Monday 00:00. Only new or improved stars count — replaying a level for the same stars adds nothing.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.75))
                        }
                    }
                    ForEach(CoinRules.weeklyRaceMilestones.indices, id: \.self) { i in
                        milestoneRow(i)
                    }
                    if let notice {
                        Text(notice)
                            .font(.subheadline.bold())
                            .foregroundColor(Color(hex: 0xFFD60A))
                    }
                    PackageCCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("STANDINGS — THIS WEEK VS PREVIOUS WEEKS")
                                .font(.caption2.bold())
                                .foregroundColor(Color(hex: 0xFFD60A))
                            Text("Just you — no fake rivals, and rank pays no prizes. The chests above are the reward.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.75))
                            standingRow(label: "This week", stars: retention.weeklyStars, isCurrent: true)
                            ForEach(retention.weeklyHistory.keys.sorted(by: >), id: \.self) { key in
                                standingRow(label: WeeklyRace.displayWeek(for: key),
                                            stars: retention.weeklyHistory[key] ?? 0, isCurrent: false)
                            }
                            if retention.weeklyHistory.isEmpty {
                                Text("No previous weeks yet — finish this week and it shows up here.")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.6))
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Weekly Race")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func milestoneRow(_ i: Int) -> some View {
        let milestone = CoinRules.weeklyRaceMilestones[i]
        let claimed = retention.weeklyChestsClaimed.contains(i)
        let reached = retention.weeklyStars >= milestone.stars
        return PackageCCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(milestone.stars) stars → \(milestone.coins) coins")
                        .font(.headline)
                        .foregroundColor(.white)
                    if claimed {
                        Text("Claimed this week")
                            .font(.caption)
                            .foregroundColor(.green)
                    } else if reached {
                        Text("Reached — claim your chest!")
                            .font(.caption.bold())
                            .foregroundColor(Color(hex: 0xFFD60A))
                    } else {
                        Text("\(WeeklyRace.starsToGo(milestone: i, weeklyStars: retention.weeklyStars)) stars to go")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.75))
                    }
                    ProgressView(value: Double(min(retention.weeklyStars, milestone.stars)),
                                 total: Double(milestone.stars))
                        .tint(Color(hex: 0xFFD60A))
                }
                Spacer()
                if claimed {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.title2)
                } else if reached {
                    Button("Claim") {
                        if let coins = retention.claimWeeklyChest(milestone: i) {
                            notice = "Chest claimed! +\(coins) coins."
                        }
                    }
                    .buttonStyle(WinButtonStyle(primary: true))
                    .accessibilityIdentifier("weekly-claim-\(i)")
                }
            }
        }
    }

    private func standingRow(label: String, stars: Int, isCurrent: Bool) -> some View {
        HStack {
            Text(label)
                .font(.subheadline.bold())
                .foregroundColor(.white)
            Spacer()
            Text("\(stars) stars")
                .font(.subheadline)
                .foregroundColor(isCurrent ? Color(hex: 0xFFD60A) : .white.opacity(0.85))
        }
    }
}

// MARK: - MATCH 14: Pigment Codex

struct PigmentCodexView: View {
    @ObservedObject private var retention = RetentionStore.shared

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PackageCCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Pigment Codex")
                                .font(.title2.bold())
                                .foregroundColor(.white)
                                .accessibilityIdentifier("codex-screen")
                            Text("\(retention.codexFoundCount)/\(Palette.all.count) found — a pigment is found when it appears in an artwork you completed. Nothing for sale.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.75))
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                        ForEach(Palette.all) { pigment in
                            codexCard(pigment)
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Pigment Codex")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func codexCard(_ pigment: GameColor) -> some View {
        let found = retention.codexFirstFound(for: pigment.id)
        return VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(found != nil ? pigment.swiftUIColor : Color.white.opacity(0.12))
                    .frame(width: 56, height: 56)
                    .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1.5))
                if found != nil {
                    Text(pigment.symbol)
                        .font(.title)
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                } else {
                    Text("?")
                        .font(.title.bold())
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            if let found {
                Text(pigment.name)
                    .font(.headline)
                    .foregroundColor(.white)
                Text("First found: \(found)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
            } else {
                Text("?")
                    .font(.headline)
                    .foregroundColor(.white.opacity(0.6))
                Text("Not found yet")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("codex-\(pigment.name.lowercased())")
    }
}

// MARK: - MATCH 16: Achievements

struct AchievementsView: View {
    @ObservedObject private var retention = RetentionStore.shared
    @ObservedObject private var progress = ProgressStore.shared
    @State private var notice: String?

    private var statuses: [(achievement: Achievement, earned: Bool)] {
        Achievements.statuses(for: currentAchievementProgress(retention: retention, progress: progress))
    }

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PackageCCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Achievements")
                                .font(.title2.bold())
                                .foregroundColor(.white)
                                .accessibilityIdentifier("achievements-screen")
                            Text("\(statuses.filter { $0.earned }.count)/\(statuses.count) earned · each pays \(CoinRules.achievementRewardCoins) coins once. All on-device — no account, no Game Center.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.75))
                        }
                    }
                    if let notice {
                        Text(notice)
                            .font(.subheadline.bold())
                            .foregroundColor(Color(hex: 0xFFD60A))
                    }
                    ForEach(statuses.indices, id: \.self) { i in
                        achievementRow(statuses[i].achievement, earned: statuses[i].earned)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Achievements")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func achievementRow(_ achievement: Achievement, earned: Bool) -> some View {
        let claimed = retention.isAchievementClaimed(achievement.id)
        return PackageCCard {
            HStack(spacing: 12) {
                Image(systemName: earned ? "rosette" : "lock.fill")
                    .font(.title2)
                    .foregroundColor(earned ? Color(hex: 0xFFD60A) : .white.opacity(0.4))
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(achievement.name)
                        .font(.headline)
                        .foregroundColor(.white)
                    Text(achievement.description)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))
                }
                Spacer()
                if claimed {
                    Text("Claimed ✓")
                        .font(.caption.bold())
                        .foregroundColor(.green)
                } else if earned {
                    Button("Claim \(CoinRules.achievementRewardCoins)") {
                        if let coins = retention.claimAchievement(id: achievement.id, earned: true) {
                            notice = "\(achievement.name)! +\(coins) coins."
                        }
                    }
                    .buttonStyle(WinButtonStyle(primary: true))
                    .accessibilityIdentifier("achievement-claim-\(achievement.id)")
                } else {
                    Text("Locked")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                }
            }
        }
    }
}

// MARK: - MATCH 17: Shareable daily result card

/// The rendered share card: date, stars, pours, streak — and never the
/// target sequence or solution (same fields as DailyShareCard.text).
struct DailyResultCardView: View {
    var date: Date
    var stars: Int
    var pours: Int
    var streak: Int

    var body: some View {
        VStack(spacing: 10) {
            Text("DAILY PAINTING")
                .font(.caption.bold())
                .foregroundColor(Color(hex: 0xFFD60A))
            Text(DailyPuzzle.displayDate(for: date))
                .font(.title3.bold())
                .foregroundColor(.white)
            StarRow(stars: stars, size: 26)
            Text("\(stars) stars · \(pours) pours · \(streak)-day streak")
                .font(.headline)
                .foregroundColor(.white)
            Text("Pour Paint — can you paint it too?")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
        }
        .frame(width: 300)
        .padding(20)
        .background(Color(hex: Studio.panel))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityIdentifier("daily-share-card")
    }
}
