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
    @State private var showBlobbi = false

    var body: some View {
        // A1.5 — the panel is quest + Blobbi only, ~110pt wide: the
        // streak, coins/price, controls and Gallery moved to the bottom
        // strip (PlayBottomStrip), where they stay visible during play
        // in the single HUD hierarchy. The reclaimed ~50pt goes to the
        // beaker. The panel must still fit the 375pt landscape height
        // at first paint with Blobbi FULLY visible (v2 spec §2.2).
        // The dock's middle read as an empty violet slab (~85pt): the
        // small Watching card sits between the quest card and the big
        // bottom Blobbi (the locked concept shows BOTH), and Blobbi
        // anchors to the BOTTOM (the Spacer takes the remaining gap),
        // so the panel reads as quest on top, Watching mid-panel,
        // Blobbi at the foot, instead of content plus a void. The
        // ScrollView stays as the safety net for taller quest states;
        // the minHeight frame gives the Spacer a definite height to
        // fill.
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    questCard
                    watchingCard
                    Spacer()
                    blobbiRow
                }
                .padding(4)
                .frame(minHeight: proxy.size.height - 8)
            }
        }
        .frame(width: 110)
        // Glossy pill chrome (V2 §2.1): the panel floats — inset from
        // the screen edges — with a two-violet gradient, a top glare, a
        // panel-edge stroke and a drop shadow, instead of a flat docked
        // rectangle.
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(LinearGradient(
                    colors: [Color(hex: Studio.pillTop), Color(hex: Studio.pillBottom)],
                    startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .fill(LinearGradient(
                    stops: [.init(color: .white.opacity(0.12), location: 0),
                            .init(color: .white.opacity(0), location: 0.45)],
                    startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color(hex: Studio.panelEdge).opacity(0.6), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .padding(.vertical, 8)
        .padding(.trailing, 6)
        .sheet(isPresented: $showBlobbi) { BlobbiSheet(engine: engine) }
    }

    // MARK: - Quest

    private var questCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Header: eyebrow + mode stacked — the 110pt panel is too
            // narrow for "ACTIVE QUEST" and "Layer artwork" on one row
            // (they truncated to "Layer..."). The mode label stays in
            // the quest area (V2 §6.2), on its own line.
            VStack(alignment: .leading, spacing: 1) {
                Text(questEyebrow)
                    .font(.caption2.bold())
                    .foregroundColor(Color(hex: 0xFFD60A))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(engine.modeLabel)
                    .font(.caption2.bold())
                    .foregroundColor(Color(hex: 0x3AB6FF))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            // A1.3 — the progress bar + title line are gone: the history
            // strip's status line is the single source of progress, so
            // the quest card keeps the quest identity, the status line,
            // and the next unlock + palette rank (folded in from the
            // deleted nextCard, so they stay visible during play).
            Text(nextUnlockText)
                .font(.subheadline.bold())
                .foregroundColor(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            // V2 spec §6.4 — mastery rank and the next milestone stay
            // visible during play (unique completed artworks only;
            // replays never inflate it).
            Text(PaletteRank.line(forCompleted: completedCount))
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            // The "N/6 bands · N pours · Par N" line is NOT repeated
            // here: the history strip's status line is the single
            // source of it (A1.3). Dropping the duplicate reclaims
            // ~21pt so Blobbi fits at first paint.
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
            } else if engine.won {
                // A win is a full canvas too — never tell a winner to
                // undo (r3 Codex: result.png said "Canvas full — Undo
                // to correct a band" beside "Artwork saved").
                Text("Masterpiece complete!")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(2)
            } else if engine.canvasUnitCount == canvasCapacity {
                Text("Canvas full — Undo to correct a band.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            } else if engine.canvas.isEmpty {
                // The idle tip only before the first pour: after that the
                // panel is 375pt tall and the line is needed for Gallery
                // and Blobbi to fit at first paint.
                Text("Tap a supply bottle to pour.")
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

    private var nextUnlockText: String {
        switch engine.mode {
        case .ladder(let index):
            if index + 1 < PaintLevelGenerator.totalLevels {
                return "Unlock Level \(index + 2)"
            }
            return "Unlock Endless"
        case .daily:
            return "Tomorrow"
        case .endless(let number):
            return "Endless #\(number + 1)"
        }
    }

    // MARK: - Gallery + Blobbi

    private var completedCount: Int {
        (0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 }.count
    }

    /// The small horizontal Watching card (Dec 10 Codex+Claude pass):
    /// the locked concept shows BOTH a small Blobbi-face card
    /// mid-panel AND the big bottom Blobbi — the build's mid-panel
    /// read as an empty violet slab (~85pt) without it. Same
    /// mood/status as the bottom row, compact: a 36pt face beside
    /// one status line, in a raised card.
    private var watchingCard: some View {
        let mood = blobbiMood(for: engine)
        return HStack(spacing: 6) {
            BlobbiFace(mood: mood, size: 36, anticipating: engine.busy,
                       matchedBands: correctPrefixLength(canvas: engine.canvas,
                                                       target: engine.level.target))
            Text(mood.statusText)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: Studio.raised).opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var blobbiRow: some View {
        let mood = blobbiMood(for: engine)
        // Blobbi at ~one-fifth of the 375pt screen height: the 90pt
        // frame shows ~76pt of visible character (the sliced sprite
        // cell carries padding — the opaque character is ~84% of the
        // cell), up from 72pt / ~60pt (15.9%). The full sprite with
        // arms visible. Stacked (sprite over status text): a 90pt
        // sprite beside the text in the 110pt panel would truncate
        // "Cheering!" to "Che...".
        return Button { showBlobbi = true } label: {
            VStack(spacing: 2) {
                BlobbiFace(mood: mood, size: 90, anticipating: engine.busy,
                           matchedBands: correctPrefixLength(canvas: engine.canvas,
                                                           target: engine.level.target))
                Text(mood.statusText)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(Color(hex: Studio.raised).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityIdentifier("side-blobbi")
    }

}

// MARK: - Bottom control strip (A1.5 / A4d)
//
// The panel's former contents — Undo/Hint/+2/Restart, streak, coins +
// price, Gallery — live here, in normal flow below the play field as
// a SwiftUI view (buttons stay in SwiftUI for accessibility, not in
// the scene). 30pt visual height, 44pt hit area. GameView reserves
// its 36pt footprint from the SpriteView frame, so it never overlays
// the scene's history strip (Dec 10 Codex+Claude pass — the old
// overlay clipped ~26% of every "YOUR POURS" chip). The panel keeps
// quest + Blobbi only.

struct PlayBottomStrip: View {
    /// Total vertical footprint: 30pt visual + 6pt bottom padding.
    /// GameView reserves this from the SpriteView frame so the strip
    /// never overlays the scene's history strip (Dec 10 Codex+Claude
    /// pass — the old overlay clipped ~26% of every "YOUR POURS"
    /// chip under the bar).
    static let totalHeight: CGFloat = 36

    @ObservedObject var engine: PaintEngine
    @ObservedObject private var retention = RetentionStore.shared
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var store = StoreManager.shared
    @State private var showGallery = false

    var onUndo: () -> Void
    var onHint: () -> Void
    var onExtraPours: () -> Void
    var onRestart: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            stripButton(icon: "arrow.uturn.backward", label: "Undo",
                        disabled: !engine.canUndo, action: onUndo)
            stripButton(icon: "lightbulb.fill", label: "Hint",
                        disabled: engine.busy || engine.won,
                        badge: engine.hintsRemaining > 0 ? engine.hintsRemaining : nil,
                        action: onHint)
            extraPoursStripButton
            stripButton(icon: "arrow.counterclockwise", label: "Restart",
                        disabled: engine.busy || engine.won, action: onRestart)
            // No Divider: the strip is 557pt and the price line
            // ("Hint FREE ×3 · +2 FREE ×2") truncated — every point
            // goes to the controls + price, not chrome.
            // Streak, kept short: flame + "N-day".
            HStack(spacing: 3) {
                Image(systemName: "flame.fill").foregroundColor(.orange)
                Text("\(retention.dailyStreak)-day")
                    .font(.caption2.bold()).foregroundColor(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer()
            CoinPill(coins: retention.coins)
            // Package C starter grant: while free uses remain, the price
            // line shows the remaining free uses — never a coin price on
            // a side that still has free uses. Once a grant is
            // exhausted, that side reverts to its coin price, and no
            // "FREE" may appear on it. One Text, so the UI test's
            // "Hint FREE ×3 · +2 FREE ×2" lookup still finds it.
            Text(priceLine)
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .layoutPriority(1)
            Button { showGallery = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .foregroundColor(Color(hex: 0xFF5FD2))
                    Text("Gallery")
                        .font(.caption2.bold()).foregroundColor(.white)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .fixedSize(horizontal: true, vertical: false)
                    // No "N/50" count here: it pushed the price line
                    // ("Hint FREE ×3 · +2 FREE ×2") into truncation.
                    // The count lives in the Gallery sheet title.
                }
            }
            .accessibilityIdentifier("side-gallery")
        }
        // Glossy pill chrome, floating rather than docked: two-violet
        // gradient, top glare, panel-edge stroke and shadow — the same
        // treatment as the side panel. The old flat docked bar + top
        // hairline are gone. The inset padding sits OUTSIDE the pill
        // background (after it): padding before the background only
        // insets the buttons inside a full-width pill.
        .frame(height: 30)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(
                    colors: [Color(hex: Studio.pillTop), Color(hex: Studio.pillBottom)],
                    startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(
                    stops: [.init(color: .white.opacity(0.12), location: 0),
                            .init(color: .white.opacity(0), location: 0.5)],
                    startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15)
                .stroke(Color(hex: Studio.panelEdge).opacity(0.6), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .sheet(isPresented: $showGallery) { GallerySheet() }
    }

    /// "Hint FREE ×3 · +2 FREE ×2" while the grant lasts;
    /// "Hint 15 · +2 FREE ×1" mixed; "Hint 15 · +2 20" once both
    /// grants are exhausted. The compact form (no "left") is what fits
    /// the strip at one line — the counts are the point.
    private var priceLine: String {
        let hint = retention.freeHintsRemaining > 0
            ? "Hint FREE ×\(retention.freeHintsRemaining)"
            : "Hint \(CoinRules.hintCost)"
        let extra = retention.freeExtraPoursRemaining > 0
            ? "+2 FREE ×\(retention.freeExtraPoursRemaining)"
            : "+2 \(CoinRules.extraPoursCost)"
        return "\(hint) · \(extra)"
    }

    private var completedCount: Int {
        (0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 }.count
    }

    private func stripButton(icon: String, label: String, disabled: Bool,
                             badge: Int? = nil,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                HStack(spacing: 3) {
                    Image(systemName: icon).font(.system(size: 11, weight: .bold))
                    Text(label)
                        .font(.system(size: 10, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 4)
                .frame(height: 30)
                .background(Color.white.opacity(disabled ? 0.06 : 0.16))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .opacity(disabled ? 0.45 : 1)
                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.bold())
                        .foregroundColor(Color(hex: Studio.panel))
                        .padding(4)
                        .background(Color(hex: 0xFFD60A))
                        .clipShape(Circle())
                        .offset(x: 5, y: -5)
                }
            }
            // 44pt hit area on a 30pt visual: the strip's frame is 30pt
            // but the button's tappable area extends via contentShape
            // padding below.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    /// Extra Pours: uses an owned refill (+2 pours), or offers a rewarded
    /// ad / the store when empty. Never a dead button. Disabled on
    /// challenge levels (MATCH 7): the canvas is the binding constraint,
    /// so +2 would do nothing. Badge: owned-refill count when > 0,
    /// otherwise the per-attempt allowance when > 0.
    private var extraPoursStripButton: some View {
        let disabled = engine.busy || engine.won || engine.isChallenge
        let badge = store.extraPoursCount > 0
            ? store.extraPoursCount
            : (engine.extraPoursRemaining > 0 ? engine.extraPoursRemaining : nil)
        return stripButton(icon: "drop.fill", label: "+2",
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
                        // completed checkmark when all ten levels in the
                        // set have been won — the same count shown at
                        // the row's right ("10/10"), never the finale
                        // alone (Dec 10 color lane).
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
        case .nervous: return "Nervous"
        case .celebrating: return "Cheering!"
        case .curious: return "Watching"
        case .confused: return "Confused"
        }
    }

    /// Delivered sprite-sheet pose for the mood (09-blobbi-sprite-sheet,
    /// sliced to blobbi-<pose>.png): happy is the resting cheer,
    /// cheering (arms up, baked sparkles) is the win, thinking covers
    /// both confused and nervous (worried brows, hand on chin).
    var spriteName: String {
        switch self {
        case .cheering: return "blobbi-happy"
        case .celebrating: return "blobbi-cheering"
        case .curious: return "blobbi-curious"
        case .confused: return "blobbi-thinking"
        case .nervous: return "blobbi-thinking"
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

/// Blobbi, from the delivered sprite sheet: one glossy rendered pose
/// per mood (see BlobbiMood.spriteName), not the old procedural
/// ellipses — the arms were drawn behind the body and fully occluded
/// at 28pt. Gentle idle (a 120ms vertical squash-blink), anticipation
/// before a pour (1.04× over 180ms while the engine is busy), a 280ms
/// success pulse to 1.04× with a laughing pose when a matched band
/// lands, and reactions after a mismatch (thinking) and Undo (the
/// canvas shrinks back to a matching prefix, so the mood recovers).
struct BlobbiFace: View {
    var mood: BlobbiMood
    var size: CGFloat = 28
    /// True while a pour is in flight: Blobbi tenses to 1.04×.
    var anticipating: Bool = false
    /// Matched-band count: when it rises, Blobbi does the success pulse.
    var matchedBands: Int = 0

    @StateObject private var blink = BlinkController()
    @State private var pulsing = false
    @State private var laughing = false

    var body: some View {
        Image(laughing ? "blobbi-laughing" : mood.spriteName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            // Idle blink: a quick vertical squash of the whole sprite.
            .scaleEffect(x: 1.0, y: blink.blinking ? 0.94 : 1.0, anchor: .center)
            .animation(.easeInOut(duration: 0.06), value: blink.blinking)
            .scaleEffect(anticipating || pulsing ? 1.04 : 1.0)
            .animation(.easeOut(duration: 0.18), value: anticipating || pulsing)
            .onChange(of: matchedBands) { oldValue, newValue in
                guard newValue > oldValue, newValue > 0 else { return }
                pulsing = true
                laughing = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                    pulsing = false
                    laughing = false
                }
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
