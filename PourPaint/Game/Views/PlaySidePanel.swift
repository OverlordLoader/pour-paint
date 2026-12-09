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
    @State private var showGallery = false
    @State private var showBlobbi = false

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
            VStack(alignment: .leading, spacing: 6) {
                questCard
                nextCard
                streakRow
                artistRow
                coinsRow
                controlsRow
                galleryRow
                blobbiRow
            }
            .padding(8)
        }
        .frame(width: 188)
        .background(Color(hex: 0x241640))
        .overlay(
            Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1),
            alignment: .leading
        )
        .sheet(isPresented: $showGallery) { GallerySheet() }
        .sheet(isPresented: $showBlobbi) { BlobbiSheet(engine: engine) }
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
            Text("\(engine.canvas.count)/\(engine.level.target.count) bands · \(engine.poursUsed) pours · Par \(engine.par)")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let stuck = engine.stuckReason, !engine.isChallenge {
                // MATCH 11 — stuck means "must undo", never "must pay".
                // On challenge levels the fail state pre-empts this.
                Text(stuck)
                    .font(.caption.bold())
                    .foregroundColor(.orange)
            } else if !engine.hintText.isEmpty {
                Text(engine.hintText)
                    .font(.caption)
                    .foregroundColor(Color(hex: 0xFFD60A))
            } else if engine.isChallenge && !engine.canvas.isEmpty {
                // +2 pours are disabled on challenge levels (MATCH 7):
                // the canvas is the binding constraint.
                Text("Challenge: the canvas is the limit — no extra pours.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            } else if engine.outOfPours {
                // Soft milestone, not a fail state: the standard pours are
                // used up, but the level never blocks — keep pouring or
                // Undo to tidy up. (Design review: par is the mastery
                // line, not a hard loss.)
                Text("Standard pours used — keep pouring, or Undo.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            } else if engine.canvas.count == canvasCapacity {
                Text("Canvas full — Undo to correct a band.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            } else if engine.canvas.isEmpty {
                // The idle tip only before the first pour: after that the
                // panel is 375pt tall and the line is needed for Gallery
                // and Blobbi to fit at first paint.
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
            return "Unlock Endless Paint"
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

    // MARK: - Artist level (MATCH 9)

    /// One compact row: level + XP progress bar. No new section, no
    /// extra height beyond this single row.
    private var artistRow: some View {
        HStack(spacing: 6) {
            Text("Artist Lv \(retention.artistLevel)")
                .font(.callout.bold())
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            ProgressView(
                value: Double(CoinRules.xpIntoLevel(forXP: retention.artistXP)),
                total: Double(100 * retention.artistLevel)
            )
            .tint(Color(hex: 0xFF5FD2))
            .frame(height: 6)
            Text("\(CoinRules.xpIntoLevel(forXP: retention.artistXP))/\(100 * retention.artistLevel) XP")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 4)
    }

    private var coinsRow: some View {
        HStack(spacing: 8) {
            CoinPill(coins: retention.coins)
            Spacer()
            // MATCH 12 — remaining per-attempt allowances, one line.
            Text(engine.isChallenge
                 ? "Hint \(CoinRules.hintCost) (\(engine.hintsRemaining) left) · +2 off"
                 : "Hint \(CoinRules.hintCost) (\(engine.hintsRemaining) left) · +2 \(CoinRules.extraPoursCost) (\(engine.extraPoursRemaining) left)")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Gallery + Blobbi

    /// Gallery and Blobbi entries, reachable without leaving the play
    /// screen (dense-layout correction). Each opens a sheet with real
    /// live data — never a dead button.
    private var galleryRow: some View {
        Button { showGallery = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .foregroundColor(Color(hex: 0xFF5FD2))
                Text("Gallery")
                    .font(.callout.bold())
                    .foregroundColor(.white)
                Spacer()
                Text("\(completedCount)/\(PaintLevelGenerator.totalLevels)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
            .padding(.horizontal, 4)
            .frame(height: 40)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityIdentifier("side-gallery")
    }

    private var completedCount: Int {
        (0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 }.count
    }

    private var blobbiRow: some View {
        Button { showBlobbi = true } label: {
            HStack(spacing: 8) {
                BlobbiFace(mood: engine.won ? .celebrating : (engine.poursLeft <= 1 ? .nervous : .cheering), size: 28)
                Text("Blobbi")
                    .font(.callout.bold())
                    .foregroundColor(.white)
                Spacer()
                Text(engine.won ? "Cheering!" : (engine.poursLeft <= 1 ? "Nervous…" : "Cheering!"))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
            .padding(.horizontal, 4)
            .frame(height: 40)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityIdentifier("side-blobbi")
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
    /// ad / the store when empty. Never a dead button. Disabled on
    /// challenge levels (MATCH 7): the canvas is the binding constraint,
    /// so +2 would do nothing.
    private var extraPoursPanelButton: some View {
        let disabled = engine.busy || engine.won || engine.isChallenge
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

// MARK: - Gallery sheet

/// The Gallery: every completed level's painting as a mini tube, from
/// ProgressStore stars + the generator's real targets. Empty state is a
/// framed slot, never a bare list.
struct GallerySheet: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared
    @Environment(\.dismiss) private var dismiss

    private var completed: [Int] {
        (0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 }
    }

    private func galleryCell(_ index: Int) -> some View {
        let level = PaintLevelGenerator.generate(index: index)
        return VStack(spacing: 4) {
            MiniPaintTube(colors: level.target,
                          style: retention.equippedTubeStyle,
                          finish: retention.equippedFinish,
                          tubeWidth: 44, bandHeight: 12)
            Text("Level \(index + 1)")
                .font(.caption2.bold())
                .foregroundColor(.white)
            StarRow(stars: progress.stars(for: index))
        }
        .padding(8)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RetentionBackground(background: retention.equippedBackground)
                ScrollView {
                    if completed.isEmpty {
                        VStack(spacing: 12) {
                            Text("No paintings yet")
                                .font(.title3.bold())
                                .foregroundColor(.white)
                            Text("Finish a level and its painting hangs here — \(PaintLevelGenerator.totalLevels) frames to fill.")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                            MiniPaintTube(colors: [], tubeWidth: 64, bandHeight: 18)
                                .opacity(0.6)
                        }
                        .padding(24)
                    } else {
                        // MATCH 8 — paintings grouped under their Gallery
                        // set headers ("Set 1 · Levels 1–10", ...), with a
                        // completed checkmark when the set's Masterpiece
                        // finale was won. Data display on the existing
                        // sheet, not the Package D Gallery-as-place.
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(0..<5, id: \.self) { set in
                                let setLevels = completed.filter { PaintLevelGenerator.gallerySet(for: $0) == set }
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        Text("Set \(set + 1) · Levels \(set * 10 + 1)–\(set * 10 + 10)")
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                        if retention.isGallerySetComplete(set) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(.green)
                                        }
                                        Spacer()
                                        Text("\(setLevels.count)/10")
                                            .font(.caption)
                                            .foregroundColor(.white.opacity(0.6))
                                    }
                                    if setLevels.isEmpty {
                                        Text("No paintings in this set yet.")
                                            .font(.caption)
                                            .foregroundColor(.white.opacity(0.6))
                                    } else {
                                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                                            ForEach(setLevels, id: \.self) { index in
                                                galleryCell(index)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Gallery — \(completed.count)/\(PaintLevelGenerator.totalLevels)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Blobbi

/// Blobbi's mood, from the live engine state: celebrating on a win,
/// nervous when the standard pours are nearly gone, cheering otherwise.
enum BlobbiMood {
    case cheering, nervous, celebrating
}

struct BlobbiFace: View {
    var mood: BlobbiMood
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                .fill(moodColor)
            // Eyes.
            HStack(spacing: size * 0.22) {
                Circle().fill(Color(hex: 0x2B1B4D)).frame(width: size * 0.14, height: size * 0.14)
                Circle().fill(Color(hex: 0x2B1B4D)).frame(width: size * 0.14, height: size * 0.14)
            }
            .offset(y: -size * 0.08)
            // Mouth: open cheer, wobbly worry, or a big win grin.
            Group {
                switch mood {
                case .cheering:
                    Circle().fill(Color(hex: 0x2B1B4D))
                        .frame(width: size * 0.28, height: size * 0.28)
                        .offset(y: size * 0.18)
                case .nervous:
                    Capsule().fill(Color(hex: 0x2B1B4D))
                        .frame(width: size * 0.2, height: size * 0.05)
                        .offset(y: size * 0.2)
                case .celebrating:
                    Circle().fill(Color(hex: 0x2B1B4D))
                        .frame(width: size * 0.34, height: size * 0.34)
                        .offset(y: size * 0.16)
                }
            }
        }
        .frame(width: size, height: size)
    }

    private var moodColor: Color {
        switch mood {
        case .cheering: return Color(hex: 0x3AB6FF)
        case .nervous: return Color(hex: 0xFF8A00)
        case .celebrating: return Color(hex: 0xFFD60A)
        }
    }
}

struct BlobbiSheet: View {
    @ObservedObject var engine: PaintEngine
    @Environment(\.dismiss) private var dismiss

    private var mood: BlobbiMood {
        engine.won ? .celebrating : (engine.poursLeft <= 1 ? .nervous : .cheering)
    }

    private var moodLine: String {
        switch mood {
        case .celebrating: return "You did it! Blobbi is doing a little happy dance."
        case .nervous: return "Almost out of standard pours — Blobbi is holding its breath. Keep pouring, or Undo."
        case .cheering: return "Blobbi is cheering you on — \(engine.canvas.count) of \(engine.level.target.count) bands in."
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RetentionBackground(background: RetentionStore.shared.equippedBackground)
                VStack(spacing: 16) {
                    BlobbiFace(mood: mood, size: 120)
                    Text(moodLine)
                        .font(.headline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Text("\(engine.displayTitle) · \(engine.canvas.count)/\(engine.level.target.count) bands · \(engine.poursUsed) pours · Par \(engine.par)")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(24)
            }
            .navigationTitle("Blobbi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
