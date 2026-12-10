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
        // The panel must fit the 375pt landscape height at first paint
        // with Blobbi FULLY visible (v2 spec §2.2: Blobbi y374–425 in the
        // 800×450 DU dock): 160pt wide, compact cards, no net height
        // added by any row. ScrollView stays as a safety net for larger
        // text sizes, not as the layout — at default metrics everything
        // fits without scrolling.
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                questCard
                nextCard
                streakRow
                coinsRow
                controlsRow
                galleryRow
                blobbiRow
            }
            .padding(4)
        }
        .frame(width: 160)
        .background(Color(hex: Studio.panel))
        .sheet(isPresented: $showGallery) { GallerySheet() }
        .sheet(isPresented: $showBlobbi) { BlobbiSheet(engine: engine) }
    }

    // MARK: - Quest

    private var questCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(questEyebrow)
                    .font(.caption2.bold())
                    .foregroundColor(Color(hex: 0xFFD60A))
                Spacer()
                // V2 spec §6.2 — the mode label lives in the quest area.
                Text(engine.modeLabel)
                    .font(.caption2.bold())
                    .foregroundColor(Color(hex: 0x3AB6FF))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(engine.displayTitle)
                .font(.headline)
                .foregroundColor(.white)
            // One progress row: the bar + the bands-matched percent, no
            // added height. The percent is the same progress the history
            // strip's status line shows; the HUD subtitle's third copy
            // of it was removed.
            HStack(spacing: 6) {
                ProgressView(
                    value: Double(engine.displayedBands),
                    total: Double(max(engine.level.target.count, 1))
                )
                .tint(Color(hex: 0xFFD60A))
                Text("\(matchedPercent)%")
                    .font(.caption2.bold())
                    .foregroundColor(Color(hex: 0xFFD60A))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            // The "N/6 bands · N pours · Par N" line is NOT repeated
            // here: the HUD subtitle already shows it, and the history
            // strip's status line shows it in the scene. Dropping the
            // duplicate reclaims ~21pt so Blobbi fits at first paint.
            if let stuck = stuckLine {
                // MATCH 11 — stuck means "must undo", never "must pay".
                // On challenge levels the fail state pre-empts this.
                Text(stuck)
                    .font(.caption.bold())
                    .foregroundColor(.orange)
                    .lineLimit(2)
                    .minimumScaleFactor(0.9)
            } else if !engine.hintText.isEmpty {
                // The hint clue, plus the 1-star cap it carries (Package
                // C: the cap still applies on free-grant hints, where no
                // alert shows it — so the hint region says it).
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.hintText)
                        .font(.caption)
                        .foregroundColor(Color(hex: 0xFFD60A))
                    Text("Hint used — this level caps at 1 star.")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.6))
                }
            } else if engine.isChallenge {
                // Challenge levels: hearts + hard-limit pours live here,
                // in the quest card's status line — the GameView HUD
                // hearts line overlapped the scene's "YOUR CANVAS"
                // label, so it was removed. This replaces the idle tip
                // on fresh challenge levels and the challenge tip
                // mid-play; no new line, no added height.
                Text(challengeHeartsLine)
                    .font(.caption.bold())
                    .foregroundColor(.red.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityIdentifier("challenge-hearts")
            } else if engine.outOfPours {
                // Soft milestone, not a fail state: the standard pours are
                // used up, but the level never blocks — keep pouring or
                // Undo to tidy up. (Design review: par is the mastery
                // line, not a hard loss.)
                Text("Standard pours used — keep pouring, or Undo.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            } else if engine.canvasUnitCount == canvasCapacity {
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
        .padding(6)
        .background(Color(hex: Studio.raised))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    /// The stuck line, suppressed while the order-undo lesson is showing
    /// in the HUD — the lesson already says the same thing in the same
    /// words ("Undo your last move if needed"). The canvas-full branch
    /// is never suppressed: it is a different message.
    private var stuckLine: String? {
        guard let stuck = engine.stuckReason, !engine.isChallenge else { return nil }
        if engine.activeLessonID == "order-undo", stuck.hasPrefix("This layer differs") { return nil }
        return stuck
    }

    /// Bands matched as a percent of the target (the quest card's
    /// progress row; the same progress the history strip shows).
    private var matchedPercent: Int {
        let total = max(engine.level.target.count, 1)
        return Int(Double(engine.displayedBands) / Double(total) * 100)
    }

    private var questEyebrow: String {
        switch engine.mode {
        case .ladder: return "ACTIVE QUEST"
        case .daily: return "ACTIVE QUEST — DAILY PAINTING"
        case .endless(let number): return "ACTIVE QUEST — ENDLESS #\(number)"
        }
    }

    /// Challenge status line: one heart glyph per heart held, then the
    /// count and the hard-limit pours. The "(hard limit)" parenthetical
    /// truncated at the panel edge, so it is dropped — the hard limit is
    /// already implied by the challenge rules. Reads e.g.
    /// "♥♥♥ 3 hearts · 0/6 pours".
    private var challengeHeartsLine: String {
        let glyphs = String(repeating: "♥", count: max(retention.challengeHearts, 0))
        let prefix = glyphs.isEmpty ? "" : glyphs + " "
        return "\(prefix)\(retention.challengeHearts) hearts · \(engine.displayedPours)/\(engine.pourLimit) pours"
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
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            // V2 spec §6.4 — mastery rank and the next milestone stay
            // visible during play (unique completed artworks only;
            // replays never inflate it).
            Text(PaletteRank.line(forCompleted: completedCount))
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(Color(hex: Studio.raised))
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
                .font(.caption2.bold())
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer()
            Text("best \(retention.dailyBestStreak)")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
    }

    private var coinsRow: some View {
        HStack(spacing: 6) {
            CoinPill(coins: retention.coins)
            Spacer()
            // Package C starter grant: while free uses remain, the row
            // shows the remaining free uses — never a coin price on a
            // side that still has free uses. Once a grant is exhausted,
            // that side reverts to its coin price, and no "FREE" may
            // appear on it. Per-attempt allowances still ride as badges
            // on the Hint and +2 buttons below, not in this line.
            Text(priceLine)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 4)
    }

    /// "Hint FREE ×3 · +2 FREE ×2" while the grant lasts;
    /// "Hint 15 · +2 FREE ×1" mixed; "Hint 15 · +2 20" once both
    /// grants are exhausted. The compact form (no "left") is what fits
    /// the 160pt panel at one line — the counts are the point.
    private var priceLine: String {
        let hint = retention.freeHintsRemaining > 0
            ? "Hint FREE ×\(retention.freeHintsRemaining)"
            : "Hint \(CoinRules.hintCost)"
        let extra = retention.freeExtraPoursRemaining > 0
            ? "+2 FREE ×\(retention.freeExtraPoursRemaining)"
            : "+2 \(CoinRules.extraPoursCost)"
        return "\(hint) · \(extra)"
    }

    // MARK: - Gallery + Blobbi

    /// Gallery and Blobbi entries, reachable without leaving the play
    /// screen (dense-layout correction). Each opens a sheet with real
    /// live data — never a dead button.
    private var galleryRow: some View {
        Button { showGallery = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle.angled")
                    .foregroundColor(Color(hex: 0xFF5FD2))
                Text("Gallery")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer()
                Text("\(completedCount)/\(PaintLevelGenerator.totalLevels)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(height: 32)
            .background(Color(hex: Studio.raised).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityIdentifier("side-gallery")
    }

    private var completedCount: Int {
        (0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 }.count
    }

    private var blobbiRow: some View {
        let mood = blobbiMood(for: engine)
        return Button { showBlobbi = true } label: {
            HStack(spacing: 6) {
                BlobbiFace(mood: mood, size: 28, anticipating: engine.busy,
                           matchedBands: correctPrefixLength(canvas: engine.canvas,
                                                           target: engine.level.target))
                Text("Blobbi")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer()
                Text(mood.statusText)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(height: 32)
            .background(Color(hex: Studio.raised).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityIdentifier("side-blobbi")
    }

    // MARK: - Controls

    /// One row of four: the 2x2 grid was 112pt tall and pushed the second
    /// row below the 375pt fold. Labels stay (the costs are in the coins
    /// row above). Allowances ride as small badges on the buttons: Hint
    /// shows hintsRemaining, +2 shows the owned-refill count, or the
    /// allowance when no refill is owned.
    private var controlsRow: some View {
        HStack(spacing: 2) {
            panelButton(icon: "arrow.uturn.backward", label: "Undo",
                        disabled: !engine.canUndo, action: onUndo)
            panelButton(icon: "lightbulb.fill", label: "Hint",
                        disabled: engine.busy || engine.won,
                        badge: engine.hintsRemaining > 0 ? engine.hintsRemaining : nil,
                        action: onHint)
            extraPoursPanelButton
            panelButton(icon: "arrow.counterclockwise", label: "Restart",
                        disabled: engine.busy || engine.won, action: onRestart)
        }
    }

    private func panelButton(icon: String, label: String, disabled: Bool,
                             badge: Int? = nil,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 4) {
                    Image(systemName: icon).font(.title3.bold())
                    // 9pt: "Restart" is ~30pt and clears the button's
                    // rounded corner with margin on both sides. (At 10pt
                    // it was ~33pt in a ~36pt button — technically inside,
                    // but its last glyph sat on the corner curve and read
                    // as clipped.)
                    Text(label)
                        .font(.system(size: 9, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.white.opacity(disabled ? 0.06 : 0.16))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .opacity(disabled ? 0.45 : 1)
                if let badge, badge > 0 {
                    Text("\(badge)")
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

    /// Extra Pours: uses an owned refill (+2 pours), or offers a rewarded
    /// ad / the store when empty. Never a dead button. Disabled on
    /// challenge levels (MATCH 7): the canvas is the binding constraint,
    /// so +2 would do nothing. Badge: owned-refill count when > 0,
    /// otherwise the per-attempt allowance when > 0.
    private var extraPoursPanelButton: some View {
        let disabled = engine.busy || engine.won || engine.isChallenge
        let badge = store.extraPoursCount > 0
            ? store.extraPoursCount
            : (engine.extraPoursRemaining > 0 ? engine.extraPoursRemaining : nil)
        return panelButton(icon: "drop.fill", label: "+2",
                           disabled: disabled, badge: badge,
                           action: onExtraPours)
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
/// confused when a poured band breaks the target prefix, curious while
/// a pour is in flight (anticipation), nervous when the standard pours
/// are nearly gone, cheering otherwise.
enum BlobbiMood {
    case cheering, nervous, celebrating, curious, confused

    var statusText: String {
        switch self {
        case .cheering: return "Cheering!"
        case .nervous: return "Nervous…"
        case .celebrating: return "Cheering!"
        case .curious: return "Watching…"
        case .confused: return "Confused…"
        }
    }
}

/// The mood for an engine state, shared by the panel row and the
/// Blobbi sheet so they never disagree.
func blobbiMood(for engine: PaintEngine) -> BlobbiMood {
    if engine.won { return .celebrating }
    let matched = correctPrefixLength(canvas: engine.canvas, target: engine.level.target)
    if matched < engine.canvasUnitCount { return .confused }
    if engine.busy { return .curious }
    if engine.poursLeft <= 1 { return .nervous }
    return .cheering
}

/// Blinks on a ~3.4s cadence, 120ms per blink. A tiny ObservableObject
/// owns the timer: a Timer closed over a View struct cannot mutate it.
final class BlinkController: ObservableObject {
    @Published var blinking = false
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 3.4, repeats: true) { [weak self] _ in
            self?.blinking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self?.blinking = false }
        }
    }

    deinit { timer?.invalidate() }
}

/// Blobbi, full-body: a blue→turquoise blob with small arms, two
/// expressive eyes and blush. The identity never changes with mood —
/// mood lives in the eyes and mouth. Gentle idle (blink 120ms),
/// anticipation before a pour (1.04× over 180ms while the engine is
/// busy), a 280ms success pulse to 1.04× when a matched band lands,
/// and reactions after a mismatch (confused) and Undo (the canvas
/// shrinks back to a matching prefix, so the mood recovers).
struct BlobbiFace: View {
    var mood: BlobbiMood
    var size: CGFloat = 28
    /// True while a pour is in flight: Blobbi tenses to 1.04×.
    var anticipating: Bool = false
    /// Matched-band count: when it rises, Blobbi does the success pulse.
    var matchedBands: Int = 0

    @StateObject private var blink = BlinkController()
    @State private var pulsing = false

    var body: some View {
        ZStack {
            // Small arms, behind the body.
            HStack(spacing: size * 0.62) {
                Circle().fill(Color(hex: 0x3AB6FF)).frame(width: size * 0.16, height: size * 0.16)
                Circle().fill(Color(hex: 0x3AB6FF)).frame(width: size * 0.16, height: size * 0.16)
            }
            .offset(y: size * 0.28)
            // Full-body blob silhouette.
            Ellipse()
                .fill(LinearGradient(colors: [Color(hex: 0x3AB6FF), Color(hex: 0x00C2A8)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size, height: size * 0.92)
            // Blush.
            HStack(spacing: size * 0.34) {
                Ellipse().fill(Color(hex: 0xFF9FB2).opacity(0.75))
                    .frame(width: size * 0.16, height: size * 0.10)
                Ellipse().fill(Color(hex: 0xFF9FB2).opacity(0.75))
                    .frame(width: size * 0.16, height: size * 0.10)
            }
            .offset(y: size * 0.10)
            // Eyes: curious eyes look up, confused eyes sit asymmetric.
            HStack(spacing: size * 0.22) {
                Circle().fill(Color(hex: 0x2B1B4D)).frame(width: size * 0.14, height: size * 0.14)
                Circle().fill(Color(hex: 0x2B1B4D)).frame(width: size * 0.14, height: size * 0.14)
                    .offset(y: mood == .confused ? -size * 0.05 : 0)
            }
            .offset(y: mood == .curious ? -size * 0.12 : -size * 0.08)
            .scaleEffect(y: blink.blinking ? 0.1 : 1.0, anchor: .center)
            .animation(.easeInOut(duration: 0.06), value: blink.blinking)
            // Mouth per mood.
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
                case .curious:
                    Circle().fill(Color(hex: 0x2B1B4D))
                        .frame(width: size * 0.14, height: size * 0.14)
                        .offset(y: size * 0.2)
                case .confused:
                    Capsule().fill(Color(hex: 0x2B1B4D))
                        .frame(width: size * 0.2, height: size * 0.05)
                        .rotationEffect(.degrees(15))
                        .offset(y: size * 0.2)
                }
            }
            // Celebrating sparkles above the head.
            if mood == .celebrating {
                HStack(spacing: size * 0.5) {
                    Circle().fill(Color(hex: 0xFFD60A)).frame(width: size * 0.12, height: size * 0.12)
                    Circle().fill(Color(hex: 0xFFD60A)).frame(width: size * 0.12, height: size * 0.12)
                }
                .offset(y: -size * 0.52)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(anticipating || pulsing ? 1.04 : 1.0)
        .animation(.easeOut(duration: 0.18), value: anticipating || pulsing)
        .onChange(of: matchedBands) { oldValue, newValue in
            guard newValue > oldValue, newValue > 0 else { return }
            pulsing = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { pulsing = false }
        }
    }
}

struct BlobbiSheet: View {
    @ObservedObject var engine: PaintEngine
    @Environment(\.dismiss) private var dismiss

    private var mood: BlobbiMood { blobbiMood(for: engine) }

    private var moodLine: String {
        switch mood {
        case .celebrating: return "You did it! Blobbi is doing a little happy dance."
        case .nervous: return "Almost out of standard pours — Blobbi is holding its breath. Keep pouring, or Undo."
        case .cheering: return "Blobbi is cheering you on — \(engine.canvasUnitCount) of \(engine.level.target.count) bands in."
        case .curious: return "Blobbi is watching the pour — what color comes next?"
        case .confused: return "That band doesn't match the target — Undo to fix it, or keep going."
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RetentionBackground(background: RetentionStore.shared.equippedBackground)
                VStack(spacing: 16) {
                    BlobbiFace(mood: mood, size: 120, anticipating: engine.busy,
                               matchedBands: correctPrefixLength(canvas: engine.canvas,
                                                               target: engine.level.target))
                    Text(moodLine)
                        .font(.headline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Text("\(engine.displayTitle) · \(engine.canvasUnitCount)/\(engine.level.target.count) bands · \(engine.poursUsed) pours · Par \(engine.par)")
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
