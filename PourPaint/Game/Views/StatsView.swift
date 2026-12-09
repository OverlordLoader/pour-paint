import SwiftUI

/// MATCH 10 — Artist Stats: every row is live data, no dead buttons.
/// Artist level + XP bar; current/best win streak; total stars; best
/// daily streak; total wins; lifetime coins earned; endless best/current
/// streak; best pours per completed level.
struct StatsView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared

    private var completedLevels: [Int] {
        (0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 }
    }

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    artistCard
                    streakCard
                    totalsCard
                    bestPoursCard
                }
                .padding()
            }
        }
        .navigationTitle("Artist Stats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Artist Stats")
                    .font(.headline)
                    .foregroundColor(.white)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    // MARK: - Artist level

    private var artistCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Artist Level \(retention.artistLevel)")
                .font(.title2.bold())
                .foregroundColor(.white)
                .accessibilityIdentifier("stats-artist-level")
            ProgressView(
                value: Double(CoinRules.xpIntoLevel(forXP: retention.artistXP)),
                total: Double(100 * retention.artistLevel)
            )
            .tint(Color(hex: 0xFF5FD2))
            Text("\(CoinRules.xpIntoLevel(forXP: retention.artistXP)) / \(100 * retention.artistLevel) XP to Level \(retention.artistLevel + 1) · \(retention.artistXP) XP total")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Streaks

    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("STREAKS")
                .font(.caption2.bold())
                .foregroundColor(Color(hex: 0xFFD60A))
            statRow("Win streak", "\(retention.winStreak)")
            statRow("Best win streak", "\(retention.bestWinStreak)")
            statRow("Best daily streak", "\(retention.dailyBestStreak) days")
            statRow("Endless streak", "\(retention.endlessCurrentStreak) (best \(retention.endlessBestStreak))")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Totals

    private var totalsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TOTALS")
                .font(.caption2.bold())
                .foregroundColor(Color(hex: 0xFFD60A))
            statRow("Total stars", "\(progress.totalStars) / \(PaintLevelGenerator.totalLevels * 3)")
            statRow("Total wins", "\(retention.totalWins)")
            statRow("Lifetime coins earned", "\(retention.lifetimeCoinsEarned)")
            statRow("Endless stars", "\(retention.endlessTotalStars)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Best pours

    private var bestPoursCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BEST POURS")
                .font(.caption2.bold())
                .foregroundColor(Color(hex: 0xFFD60A))
            if completedLevels.isEmpty {
                Text("No levels completed yet — win a level to log your best pours.")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.75))
            } else {
                ForEach(completedLevels, id: \.self) { i in
                    let level = PaintLevelGenerator.generate(index: i)
                    statRow("Lv \(i + 1)",
                            "best \(retention.bestPours(for: i) ?? level.par) pours (par \(level.par))")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundColor(.white)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
                .foregroundColor(.white)
        }
    }
}
