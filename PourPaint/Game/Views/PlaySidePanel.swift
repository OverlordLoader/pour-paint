import SwiftUI

/// Landscape side panel: the continuous-play hook, visible DURING play.
/// Quest/progress, next unlock, streak, and economy — not buried in a
/// sheet. (Henry decision Dec 9 00:16: landscape games get a real side
/// panel; the compact top strip is Molten's portrait solution, not ours.)
///
/// Everything shown here is Package A data already on disk: the level
/// goal and pour progress, the next unlock, the daily streak, and the
/// coin balance. No quest system is invented.
struct PlaySidePanel: View {
    @ObservedObject var engine: PaintEngine
    @ObservedObject private var retention = RetentionStore.shared
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var store = StoreManager.shared

    var onUndo: () -> Void
    var onHint: () -> Void
    var onExtraPours: () -> Void
    var onRestart: () -> Void

    var body: some View {
        // The panel must fit the 375pt landscape height at first paint:
        // the 2x2 control grid pushed the second row below the fold, so
        // the controls are one row of four. ScrollView stays as a safety
        // net for larger text sizes, not as the layout.
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                questCard
                nextCard
                streakRow
                coinsRow
                controlsRow
            }
            .padding(8)
        }
        .frame(width: 188)
        .background(Color(hex: 0x241640))
        .overlay(
            Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1),
            alignment: .leading
        )
    }

    // MARK: - Quest

    private var questCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(questEyebrow)
                .font(.caption2.bold())
                .foregroundColor(Color(hex: 0xFFD60A))
            Text(engine.displayTitle)
                .font(.headline)
                .foregroundColor(.white)
            ProgressView(
                value: Double(engine.canvas.count),
                total: Double(max(engine.level.target.count, 1))
            )
            .tint(Color(hex: 0xFFD60A))
            Text("\(engine.canvas.count)/\(engine.level.target.count) bands · \(engine.poursLeft) left · Par \(engine.par)")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if !engine.hintText.isEmpty {
                Text(engine.hintText)
                    .font(.caption)
                    .foregroundColor(Color(hex: 0xFFD60A))
            } else if engine.outOfPours {
                Text("Out of pours — Undo or Restart, both free.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            } else if engine.canvas.count == canvasCapacity {
                Text("Canvas full — Undo to correct a band.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            } else {
                Text("Tap a supply tube to pour.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var questEyebrow: String {
        switch engine.mode {
        case .ladder: return "QUEST"
        case .daily: return "QUEST — DAILY PAINTING"
        case .endless(let number): return "QUEST — ENDLESS #\(number)"
        }
    }

    // MARK: - Next unlock

    private var nextCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("NEXT UP")
                .font(.caption2.bold())
                .foregroundColor(Color(hex: 0x3AB6FF))
            Text(nextUnlockText)
                .font(.subheadline.bold())
                .foregroundColor(.white)
            Text("Rewards: Day \(retention.rewardTrackDay) of 7")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var nextUnlockText: String {
        switch engine.mode {
        case .ladder(let index):
            if index + 1 < PaintLevelGenerator.totalLevels {
                return "Win to unlock Level \(index + 2)"
            }
            return "Win to unlock Endless Paint"
        case .daily:
            return "Tomorrow's painting"
        case .endless(let number):
            return "Endless #\(number + 1)"
        }
    }

    // MARK: - Streak + economy

    private var streakRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "flame.fill")
                .foregroundColor(.orange)
            Text("\(retention.dailyStreak)-day streak")
                .font(.callout.bold())
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer()
            Text("best \(retention.dailyBestStreak)")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
        }
        .padding(.horizontal, 4)
    }

    private var coinsRow: some View {
        HStack(spacing: 8) {
            CoinPill(coins: retention.coins)
            Spacer()
            Text("Hint \(CoinRules.hintCost) · +2 \(CoinRules.extraPoursCost)")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Controls

    /// One row of four: the 2x2 grid was 112pt tall and pushed the second
    /// row below the 375pt fold. Labels stay (the costs are in the coins
    /// row above), "+2" is the extra-pours refill with its owned-count
    /// badge.
    private var controlsRow: some View {
        HStack(spacing: 6) {
            panelButton(icon: "arrow.uturn.backward", label: "Undo",
                        disabled: !engine.canUndo, action: onUndo)
            panelButton(icon: "lightbulb.fill", label: "Hint",
                        disabled: engine.busy || engine.won, action: onHint)
            extraPoursPanelButton
            panelButton(icon: "arrow.counterclockwise", label: "Restart",
                        disabled: engine.busy || engine.won, action: onRestart)
        }
    }

    private func panelButton(icon: String, label: String, disabled: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3.bold())
                Text(label)
                    .font(.caption.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.white.opacity(disabled ? 0.06 : 0.16))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .opacity(disabled ? 0.45 : 1)
        }
        .disabled(disabled)
    }

    /// Extra Pours: uses an owned refill (+2 pours), or offers a rewarded
    /// ad / the store when empty. Never a dead button.
    private var extraPoursPanelButton: some View {
        let disabled = engine.busy || engine.won
        return Button(action: onExtraPours) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 4) {
                    Image(systemName: "drop.fill").font(.title3.bold())
                    Text("+2")
                        .font(.caption.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.white.opacity(disabled ? 0.06 : 0.16))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .opacity(disabled ? 0.45 : 1)
                if store.extraPoursCount > 0 {
                    Text("\(store.extraPoursCount)")
                        .font(.caption2.bold())
                        .foregroundColor(Color(hex: 0x2B1B4D))
                        .padding(5)
                        .background(Color(hex: 0xFFD60A))
                        .clipShape(Circle())
                        .offset(x: 6, y: -6)
                }
            }
        }
        .disabled(disabled)
    }
}
