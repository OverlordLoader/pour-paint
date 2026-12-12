import SwiftUI

/// MATCH 6 — Endless hub.
///
/// Once the 50 handcrafted levels are done, generated levels continue
/// forever (seeded, solvable by construction). Tracks best endless streak
/// and total endless stars. Endless runs settle exactly like normal levels
/// (stars, coins, XP hook) — but their stars live in the endless total,
/// never the ladder.
struct EndlessView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared
    @Environment(\.dismiss) private var dismiss

    private var unlocked: Bool { progress.hasCompletedLevel50 }
    private var nextNumber: Int { retention.nextEndlessNumber }
    private var nextLevel: PaintLevel { PaintLevelGenerator.generateEndless(number: nextNumber) }

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(spacing: 18) {
                    if unlocked {
                        unlockedBody
                    } else {
                        lockedBody
                    }
                    Spacer(minLength: 8)
                }
                .padding()
            }
        }
        .navigationTitle("Endless Paint")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Endless Paint").font(.headline).foregroundColor(.white)
            }
            ToolbarItem(placement: .primaryAction) {
                CoinPill(coins: retention.coins)
            }
        }
    }

    private var unlockedBody: some View {
        // Landscape: stats on the left, next painting + play on the right.
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 14) {
                header
                statsGrid
            }
            .frame(maxWidth: 300)
            VStack(spacing: 10) {
                nextCard
                playButton
                streakNote
            }
            .frame(maxWidth: 320)
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: "infinity")
                .font(.system(size: 32))
                .foregroundColor(Color(hex: 0xFFD60A))
            Text("The paintings never end.")
                .font(.headline)
                .foregroundColor(.white)
            Text("Generated fresh and certified solvable — the same level for everyone at that number.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
    }

    private var statsGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
            statCell(value: "\(retention.endlessCurrentStreak)", label: "Current streak",
                     icon: "flame.fill", color: .orange)
            statCell(value: "\(retention.endlessBestStreak)", label: "Best streak",
                     icon: "trophy.fill", color: Color(hex: 0xFFD60A))
            statCell(value: "\(retention.endlessTotalStars)", label: "Endless stars",
                     icon: "star.fill", color: .yellow)
            statCell(value: "\(retention.endlessPlayed)", label: "Paintings finished",
                     icon: "paintbrush.fill", color: Color(hex: 0xFF5FD2))
        }
    }

    private func statCell(value: String, label: String, icon: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(color)
            Text(value)
                .font(.title.bold())
                .foregroundColor(.white)
            Text(label)
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var nextCard: some View {
        VStack(spacing: 10) {
            Text("NEXT UP — ENDLESS #\(nextNumber)")
                .font(.caption.bold())
                .foregroundColor(Color(hex: Studio.panel).opacity(0.7))
            HStack(alignment: .bottom, spacing: 20) {
                MiniPaintTube(colors: nextLevel.target,
                              style: retention.equippedTubeStyle,
                              finish: retention.equippedFinish,
                              // Band 20pt: the 6-band card + Play button
                              // must fit the 375pt height at first paint.
                              tubeWidth: 64, bandHeight: 20, showNumbers: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(nextLevel.target.count) bands")
                        .font(.headline)
                        .foregroundColor(Color(hex: Studio.panel))
                    Text("\(nextLevel.supplyColors.count) paint colors")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: Studio.panel).opacity(0.75))
                    Text("Par \(nextLevel.par) · \(nextLevel.pourLimit) pours")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: Studio.panel).opacity(0.75))
                }
                Spacer()
            }
            // Full-width row: in the narrow column this wrapped mid-phrase
            // ("+20 coins for a 3-" / "star finish").
            HStack {
                Label("+\(CoinRules.coinsForWin(stars: 3)) coins for a 3-star finish",
                      systemImage: "dollarsign.circle.fill")
                    .font(.caption.bold())
                    .foregroundColor(Color(hex: 0x8A5A00))
                Spacer()
            }
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }

    private var playButton: some View {
        NavigationLink(value: Route.endlessGame(nextNumber)) {
            HStack {
                Image(systemName: "play.fill")
                Text("Play Endless #\(nextNumber)")
                    .font(.title3.bold())
            }
            .foregroundColor(Color(hex: Studio.panel))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color(hex: 0xFFD60A))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .accessibilityIdentifier("endless-play")
    }

    private var streakNote: some View {
        Text("Unfinished runs break your streak.")
            .font(.caption)
            .foregroundColor(.white.opacity(0.6))
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .minimumScaleFactor(0.9)
    }

    private var lockedBody: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
                .foregroundColor(.white.opacity(0.6))
            Text("Finish Level 50 to unlock Endless")
                .font(.title3.bold())
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            Text("Endless Paint opens once the 50 handcrafted levels are done. After that, generated paintings continue forever.")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
            if progress.unlocked >= PaintLevelGenerator.totalLevels {
                NavigationLink(value: Route.game(PaintLevelGenerator.totalLevels - 1)) {
                    Text("Play Level 50")
                        .font(.headline)
                        .foregroundColor(Color(hex: Studio.panel))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .background(Color(hex: 0xFFD60A))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .accessibilityIdentifier("endless-play-level-50")
            } else {
                // Level 50 itself is still locked in the grid — go back
                // there instead of deep-linking past the ladder gate.
                Button("See Levels") { dismiss() }
                    .font(.headline)
                    .foregroundColor(Color(hex: Studio.panel))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .background(Color(hex: 0xFFD60A))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("endless-see-levels")
            }
        }
        .frame(maxWidth: 520)
        .padding(.top, 40)
    }
}
