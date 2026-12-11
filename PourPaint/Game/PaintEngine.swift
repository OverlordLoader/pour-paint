import Foundation
import Combine

/// Visual events the SpriteKit scene animates. The engine owns the rules and
/// state; the scene owns the juice. Sound and haptics are triggered by the
/// scene so they stay in sync with the animation.
enum PaintEvent {
    case poured(supplyIndex: Int, color: Int)
    case illegal
    case stateRestored
    case hintRevealed(color: Int)
    case levelWon(stars: Int)
}

final class PaintEngine: ObservableObject {
    /// Settled canvas as run-length runs (D6 shared type): one run per
    /// contiguous colour. `canvasColors` is the expanded unit sequence
    /// for the scene, the HUD and the UI probe; `canvasUnitCount` is
    /// the settled unit count (never the run count).
    @Published private(set) var canvas: [PaintCanvasRun] = []
    var canvasColors: [Int] { canvas.expanded }
    var canvasUnitCount: Int { canvas.unitCount }
    @Published private(set) var poursUsed = 0
    /// D5(ii) — total taps including undone ones. Undo restores the
    /// canvas and poursUsed but NEVER decrements this: it is the honest
    /// "mastery" count the star grade is scored on. Restart resets it.
    @Published private(set) var totalPours = 0
    @Published private(set) var pourLimit: Int
    @Published private(set) var hintsUsed = 0
    @Published private(set) var usedExtraHelp = false
    @Published private(set) var busy: Bool = false
    @Published private(set) var won: Bool = false
    @Published private(set) var showWinOverlay: Bool = false
    @Published private(set) var lastStars: Int = 0
    @Published private(set) var hintText = ""
    /// MATCH 7 — a challenge attempt that ran out of pours without
    /// winning. Input locks until Retry (restart) or Leave.
    @Published private(set) var challengeFailed: Bool = false
    /// V2 spec §5.1 — a pour is in flight between the tap and the
    /// presentation commit (the band landing, ~0.70s into the pour).
    /// The authoritative state commits once, synchronously, in
    /// tapSupply (single applyCanvasPour + single save, busy-locked
    /// against double-commit — see the note there); this flag only
    /// drives the PRESENTATION counts, so the HUD, quest card and
    /// history strip show the committed count plus a "pouring…" marker
    /// until the band actually lands, never the new count early.
    /// The scene clears it at the feed end; restart/undo clear it too.
    @Published private(set) var pourInFlight: Bool = false

    /// V3 §2 — first-time teaching. At most one lesson is active; it is
    /// shown in the HUD lesson line (GameView) and advances only when its
    /// actual model event commits (see tapSupply / undo / restart).
    @Published private(set) var activeLessonID: String?
    var activeLessonText: String? { activeLessonID.flatMap { LessonCatalog.text($0) } }
    func isLessonCompleted(_ id: String) -> Bool { lessons.isCompleted(id) }
    private let lessons: LessonStore

    /// Activates a lesson only if it was never completed (or skipped) and
    /// no other lesson is active. One lesson at a time, max two lines.
    private func activateLesson(_ id: String) {
        guard activeLessonID == nil, !lessons.isCompleted(id) else { return }
        activeLessonID = id
    }

    /// The active lesson's model event committed: mark it done and clear
    /// it so the next trigger can fire.
    func completeActiveLesson() {
        guard let id = activeLessonID else { return }
        lessons.complete(id)
        activeLessonID = nil
    }

    /// Skip dismisses for now; it counts as completed for this save, and
    /// Settings' "Replay first-time tips" makes skipped lessons show
    /// again (V3 §2: skipped lessons stay replayable).
    func skipLesson() { completeActiveLesson() }

    /// Committed bands/pours for display: the in-flight pour is not
    /// counted until it lands.
    var displayedBands: Int { max(0, canvasUnitCount - (pourInFlight ? 1 : 0)) }
    var displayedPours: Int { max(0, poursUsed - (pourInFlight ? 1 : 0)) }

    /// V2 spec §6.2 — the mode label shown in the quest area. All 50
    /// ladder levels (and daily/endless) are layer-artwork levels;
    /// blend / mix-then-layer levels live in the Mix Lab fixtures.
    var modeLabel: String { "Layer artwork" }

    /// Called by the scene to mark the presentation commit / clear the
    /// in-flight marker.
    func setPourInFlight(_ value: Bool) {
        pourInFlight = value
    }

    /// MATCH 12 — per-attempt booster allowances, in memory only.
    /// 2 hints and 1 extra-pours refill per attempt. Undo is unlimited
    /// and free and never counted.
    @Published private(set) var hintsRemaining = 2
    @Published private(set) var extraPoursRemaining = 1

    let level: PaintLevel
    let mode: GameMode

    /// Wired by the view to the SpriteKit scene.
    var onEvent: ((PaintEvent) -> Void)?

    /// Called exactly once when the run is won, with the stars earned.
    /// The view settles coins/XP/daily/endless records here. Ladder stars
    /// are recorded by the engine itself (see tapSupply).
    var onWin: ((Int) -> Void)?

    /// MATCH 7 — called when a challenge attempt fails (out of pours
    /// without winning). The view loses a heart, resets the win streak,
    /// and shows the fail sheet.
    var onChallengeFailed: (() -> Void)?

    var levelIndex: Int { level.index }
    var levelNumber: Int { level.index + 1 }
    var par: Int { level.par }
    /// Challenge/Masterpiece kinds apply to ladder levels only: a daily
    /// or endless run's pseudo-index must never make it a challenge level.
    var isChallenge: Bool {
        if case .ladder(let index) = mode { return PaintLevelGenerator.kind(for: index).isChallenge }
        return false
    }
    var isMasterpiece: Bool {
        if case .ladder(let index) = mode { return PaintLevelGenerator.kind(for: index).isMasterpiece }
        return false
    }
    /// Remaining standard moves (the 2-star budget). Reaching zero is a
    /// soft milestone, never a block: pouring stays legal and free Undo
    /// is always available. See legalCanvasPour.
    var poursLeft: Int { max(0, pourLimit - poursUsed) }
    var canUndo: Bool { !history.isEmpty && !busy && !won && !challengeFailed }
    /// All standard moves used. Soft only — the player can keep pouring
    /// (for 1 star) or take +2 pours to restore the 2-star window.
    var outOfPours: Bool { !won && poursUsed >= pourLimit && !busy }

    /// MATCH 11 — dead-end / stuck detection. Nil when won or the canvas
    /// is empty. A wrong band buried under later bands can never be fixed
    /// by pouring — only Undo (or Restart) recovers it. A full canvas
    /// that isn't won is the same story. "Stuck" means "must undo", never
    /// "must pay" — undo is free and unlimited. The wrong-band message
    /// takes precedence when both apply.
    var stuckReason: String? {
        if won || canvas.isEmpty { return nil }
        let prefix = correctPrefixLength(canvas: canvas, target: level.target)
        if prefix < canvasUnitCount {
            // V3 §4 — neutral feedback for a wrong committed pour: what
            // was actually poured stays visible; the message names the
            // recovery, never the expected color.
            return "This layer differs from the target. Undo or keep exploring."
        }
        if canvasUnitCount == canvasCapacity {
            return "Canvas full — Undo or Restart."
        }
        return nil
    }

    /// HUD title for the run. Daily/endless runs show their own name, not
    /// a ladder number (a daily level's index is a difficulty pseudo-index).
    var displayTitle: String {
        switch mode {
        case .ladder: return "Level \(levelNumber)"
        case .daily: return "Daily Painting"
        case .endless(let number): return "Endless #\(number)"
        }
    }

    private var history: [PaintTurn] = []
    private let defaults: UserDefaults
    private let progress: ProgressStore
    private var saveKey: String {
        switch mode {
        case .ladder(let index): return "pourpaint.run.\(index)"
        case .daily(let date): return "pourpaint.run.daily.\(DailyPuzzle.dateString(for: date))"
        case .endless(let number): return "pourpaint.run.endless.\(number)"
        }
    }

    convenience init(levelIndex: Int, defaults: UserDefaults = .standard, progress: ProgressStore = .shared,
                     lessons: LessonStore? = nil) {
        self.init(mode: .ladder(index: levelIndex), defaults: defaults, progress: progress, lessons: lessons)
    }

    init(mode: GameMode, defaults: UserDefaults = .standard, progress: ProgressStore = .shared,
         lessons: LessonStore? = nil) {
        self.defaults = defaults
        self.progress = progress
        self.lessons = lessons ?? LessonStore(defaults: defaults)
        self.mode = mode
        switch mode {
        case .ladder(let index):
            self.level = PaintLevelGenerator.generate(index: index)
        case .daily(let date):
            self.level = PaintLevelGenerator.generateDaily(date: date)
        case .endless(let number):
            self.level = PaintLevelGenerator.generateEndless(number: number)
        }
        self.pourLimit = level.pourLimit
        if let data = defaults.data(forKey: saveKey),
           let saved = try? JSONDecoder().decode(PaintRun.self, from: data),
           SaveGeneration.shouldClearPartial(savedVersion: saved.generationVersion) {
            // Pre-generation-2 partial: its target may have been
            // re-rolled by the adjacency constraint. Clear it
            // rather than restore a canvas against a new level.
            defaults.removeObject(forKey: saveKey)
        } else if let data = defaults.data(forKey: saveKey),
           let saved = try? JSONDecoder().decode(PaintRun.self, from: data),
           saved.isValid(for: level), !canvasMatches(saved.canvas, target: level.target) {
            canvas = saved.canvas
            poursUsed = saved.poursUsed
            totalPours = saved.totalPours
            pourLimit = saved.pourLimit
            hintsUsed = saved.hintsUsed
            usedExtraHelp = saved.usedExtraHelp
            history = saved.history
        }
        // V3 §2 — the first layering lesson, on a fresh Level 1 only
        // (ladder index 0, empty canvas, never won). Restored runs and
        // later levels never re-teach it. Shared with restart(): a
        // restart returns to the fresh state, so the lesson re-fires
        // unless it was already completed (or skipped).
        activateFreshLevelLesson()
    }

    /// The fresh-Level-1 lesson trigger (init + restart).
    private func activateFreshLevelLesson() {
        if case .ladder(let index) = mode, index == 0, canvas.isEmpty, !won {
            activateLesson("layer-first")
        }
    }

    /// Called by the scene to lock/unlock input around animations.
    func setBusy(_ value: Bool) {
        busy = value
    }

    /// Called by the scene after the win celebration finishes.
    func celebrationFinished() {
        if won { showWinOverlay = true }
    }

    // MARK: - Input

    /// One tap on a supply tube pours a single band of its color.
    func tapSupply(_ i: Int) {
        guard !busy, !won, !challengeFailed, level.supplyColors.indices.contains(i) else { return }
        let color = level.supplyColors[i]
        // MATCH 7 — on challenge levels the pour limit is a HARD cap, in
        // addition to canvas room. On normal levels a pour is legal
        // whenever the canvas has room (par is the mastery line, not a
        // fail state).
        guard legalCanvasPour(canvas: canvas), !isChallenge || poursUsed < pourLimit else {
            onEvent?(.illegal)
            return
        }
        history.append(PaintTurn(canvas: canvas, poursUsed: poursUsed))
        applyCanvasPour(canvas: &canvas, color: color)
        poursUsed += 1
        totalPours += 1
        hintText = ""
        saveRun()
        // V3 §2 — the pour committed, so the active lesson's model
        // event happened: complete it before the next trigger fires.
        // Exception: order-undo is completed by UNDO, not by another
        // pour — pouring again over a wrong band leaves it active.
        if activeLessonID != "order-undo" { completeActiveLesson() }
        busy = true
        // Commit-once (§3.2/§5.1): the state above is the single commit.
        // The scene animates a presentation snapshot from the pre-state
        // and only flips its displayed counts at the feed end; the
        // busy lock + this single apply/save make a double-commit
        // impossible (a second tap is rejected while busy, and the
        // scene replays nothing after commit).
        pourInFlight = true
        onEvent?(.poured(supplyIndex: i, color: color))
        if canvasMatches(canvas, target: level.target) {
            won = true
            lastStars = earnedStars()
            // STARS INVARIANT: only ladder wins record ladder stars.
            // Daily and endless wins settle through RetentionStore via
            // onWin and never touch ProgressStore.
            if case .ladder(let index) = mode {
                progress.recordWin(level: index, stars: lastStars)
            }
            defaults.removeObject(forKey: saveKey)
            onWin?(lastStars)
            onEvent?(.levelWon(stars: lastStars))
        } else if isChallenge && (poursUsed >= pourLimit || canvasUnitCount == canvasCapacity) {
            // Out of pours on a challenge level without winning: the
            // attempt FAILS. Win always takes precedence over fail.
            challengeFailed = true
            saveRun()
            onChallengeFailed?()
        }
        // V3 §2 — lesson triggers, evaluated on the committed pour.
        // The active lesson already completed above, so the next one
        // can fire on this pour's outcome. Win takes precedence; a
        // wrong band (including one buried under later bands) teaches
        // recovery; otherwise the first correct pour teaches order.
        if won {
            activateLesson("complete-first")
        } else if correctPrefixLength(canvas: canvas, target: level.target) < canvasUnitCount {
            activateLesson("order-undo")
        } else if canvasUnitCount >= 1 {
            activateLesson("layer-order")
        }
    }

    /// Unlimited undo of the last pour. Free — it never costs stars.
    func undo() {
        guard canUndo else { return }
        // V3 §2 — undo IS the recovery event: it completes order-undo.
        // Any other active lesson is cleared without completing — its
        // trigger (a fresh pour, a fresh level) can fire it again.
        if activeLessonID == "order-undo" { completeActiveLesson() }
        else { activeLessonID = nil }
        let last = history.removeLast()
        canvas = last.canvas
        poursUsed = last.poursUsed
        hintText = ""
        saveRun()
        SoundManager.shared.play(.click)
        Haptics.tap()
        onEvent?(.stateRestored)
    }

    func restart() {
        // A failed challenge attempt must always be retryable, even if
        // the failing pour's animation is still running (busy).
        guard !busy || challengeFailed else { return }
        // V3 §2 — restart abandons the attempt, so the active lesson is
        // cleared WITHOUT completing: a fresh Level 1 re-teaches
        // layer-first (via activateFreshLevelLesson below), and the next
        // wrong pour re-teaches order-undo.
        activeLessonID = nil
        canvas = []
        poursUsed = 0
        totalPours = 0
        pourLimit = level.pourLimit
        hintsUsed = 0
        usedExtraHelp = false
        won = false
        showWinOverlay = false
        challengeFailed = false
        hintsRemaining = 2
        extraPoursRemaining = 1
        history = []
        lastStars = 0
        hintText = ""
        pourInFlight = false
        activateFreshLevelLesson()
        defaults.removeObject(forKey: saveKey)
        SoundManager.shared.play(.click)
        Haptics.tap()
        onEvent?(.stateRestored)
    }

    // MARK: - Hint & extra pours

    /// "Reveal next band" hint: returns the color id of the first target band
    /// that is not yet correctly placed. Counts against the star rating.
    func revealHint() -> Int? {
        guard !busy, !won, !challengeFailed else { return nil }
        let p = correctPrefixLength(canvas: canvas, target: level.target)
        guard p < level.target.count else { return nil }
        hintsUsed += 1
        let color = level.target[p]
        hintText = canvas.count > p
            ? "Undo to band \(p + 1), then pour color \(color + 1)."
            : "Next: pour color \(color + 1)."
        saveRun()
        SoundManager.shared.play(.pop)
        Haptics.select()
        onEvent?(.hintRevealed(color: color))
        return color
    }

    /// +2 pours, granted by a rewarded ad or an Extra Pours booster.
    /// Extends the standard-moves budget (the 2-star window). It never
    /// gates completion — pouring past the budget is always free — and it
    /// never caps stars by itself; only a hint does that. DISABLED on
    /// challenge levels (MATCH 7): the canvas (6) is the binding
    /// constraint there, so +2 would do nothing.
    @discardableResult
    func addPours(_ n: Int) -> Bool {
        guard canAddPours(n) else { return false }
        pourLimit += n
        usedExtraHelp = true
        saveRun()
        SoundManager.shared.play(.pop)
        Haptics.complete()
        return true
    }

    func canAddPours(_ n: Int) -> Bool {
        !won && !challengeFailed && !isChallenge && n > 0 && pourLimit <= Int.max - n
    }

    // MARK: - Booster allowances (MATCH 12)

    /// Spend 1 hint allowance for this attempt. False when none remain —
    /// the view then offers a rewarded-video refill instead.
    @discardableResult
    func useHintAllowance() -> Bool {
        guard hintsRemaining > 0 else { return false }
        hintsRemaining -= 1
        return true
    }

    /// Spend 1 extra-pours allowance for this attempt.
    @discardableResult
    func useExtraPoursAllowance() -> Bool {
        guard extraPoursRemaining > 0 else { return false }
        extraPoursRemaining -= 1
        return true
    }

    /// Rewarded-video refill: +1 hint allowance for this attempt.
    func refillHintAllowance() { hintsRemaining += 1 }

    /// Rewarded-video refill: +1 extra-pours allowance for this attempt.
    func refillExtraPoursAllowance() { extraPoursRemaining += 1 }

    private func saveRun() {
        let saved = PaintRun(target: level.target, canvas: canvas, poursUsed: poursUsed,
                             pourLimit: pourLimit, hintsUsed: hintsUsed,
                             usedExtraHelp: usedExtraHelp, history: history,
                             totalPours: totalPours)
        if let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: saveKey)
        }
    }

    // MARK: - Scoring

    /// Par is the mastery line: 3 stars within par, 2 within the
    /// standard-moves budget, 1 beyond it — or 1 after any hint. Extra
    /// pours (+2) extend the budget and never cap stars by themselves.
    /// D5(ii) — the grade is scored on TOTAL taps including undone
    /// ones, not on the committed canvas: a clean win is 3 stars, a win
    /// with one corrected mistake is 2, and a win after many corrections
    /// is 1. That makes par a real goal instead of an identity
    /// (poursUsed == canvas.count always, so grading poursUsed made
    /// every clean win 3 stars and the 2-star tier dead code).
    private func earnedStars() -> Int {
        if hintsUsed > 0 { return 1 }
        if totalPours <= par { return 3 }
        if totalPours <= pourLimit { return 2 }
        return 1
    }
}
