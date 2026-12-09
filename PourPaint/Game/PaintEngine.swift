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
    @Published private(set) var canvas: [Int] = []
    @Published private(set) var poursUsed = 0
    @Published private(set) var pourLimit: Int
    @Published private(set) var hintsUsed = 0
    @Published private(set) var usedExtraHelp = false
    @Published private(set) var busy: Bool = false
    @Published private(set) var won: Bool = false
    @Published private(set) var showWinOverlay: Bool = false
    @Published private(set) var lastStars: Int = 0
    @Published private(set) var hintText = ""

    let level: PaintLevel
    let mode: GameMode

    /// Wired by the view to the SpriteKit scene.
    var onEvent: ((PaintEvent) -> Void)?

    /// Called exactly once when the run is won, with the stars earned.
    /// The view settles coins/XP/daily/endless records here. Ladder stars
    /// are recorded by the engine itself (see tapSupply).
    var onWin: ((Int) -> Void)?

    var levelIndex: Int { level.index }
    var levelNumber: Int { level.index + 1 }
    var par: Int { level.par }
    /// Remaining standard moves (the 2-star budget). Reaching zero is a
    /// soft milestone, never a block: pouring stays legal and free Undo
    /// is always available. See legalCanvasPour.
    var poursLeft: Int { max(0, pourLimit - poursUsed) }
    var canUndo: Bool { !history.isEmpty && !busy && !won }
    /// All standard moves used. Soft only — the player can keep pouring
    /// (for 1 star) or take +2 pours to restore the 2-star window.
    var outOfPours: Bool { !won && poursUsed >= pourLimit && !busy }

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

    convenience init(levelIndex: Int, defaults: UserDefaults = .standard, progress: ProgressStore = .shared) {
        self.init(mode: .ladder(index: levelIndex), defaults: defaults, progress: progress)
    }

    init(mode: GameMode, defaults: UserDefaults = .standard, progress: ProgressStore = .shared) {
        self.defaults = defaults
        self.progress = progress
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
           saved.isValid(for: level), !canvasMatches(saved.canvas, target: level.target) {
            canvas = saved.canvas
            poursUsed = saved.poursUsed
            pourLimit = saved.pourLimit
            hintsUsed = saved.hintsUsed
            usedExtraHelp = saved.usedExtraHelp
            history = saved.history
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
        guard !busy, !won, level.supplyColors.indices.contains(i) else { return }
        let color = level.supplyColors[i]
        guard legalCanvasPour(canvas: canvas) else {
            onEvent?(.illegal)
            return
        }
        history.append(PaintTurn(canvas: canvas, poursUsed: poursUsed))
        applyCanvasPour(canvas: &canvas, color: color)
        poursUsed += 1
        hintText = ""
        saveRun()
        busy = true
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
        }
    }

    /// Unlimited undo of the last pour. Free — it never costs stars.
    func undo() {
        guard canUndo else { return }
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
        guard !busy else { return }
        canvas = []
        poursUsed = 0
        pourLimit = level.pourLimit
        hintsUsed = 0
        usedExtraHelp = false
        won = false
        showWinOverlay = false
        history = []
        lastStars = 0
        hintText = ""
        defaults.removeObject(forKey: saveKey)
        SoundManager.shared.play(.click)
        Haptics.tap()
        onEvent?(.stateRestored)
    }

    // MARK: - Hint & extra pours

    /// "Reveal next band" hint: returns the color id of the first target band
    /// that is not yet correctly placed. Counts against the star rating.
    func revealHint() -> Int? {
        guard !busy, !won else { return nil }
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
    /// never caps stars by itself; only a hint does that.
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
        !won && n > 0 && pourLimit <= Int.max - n
    }

    private func saveRun() {
        let saved = PaintRun(target: level.target, canvas: canvas, poursUsed: poursUsed,
                             pourLimit: pourLimit, hintsUsed: hintsUsed,
                             usedExtraHelp: usedExtraHelp, history: history)
        if let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: saveKey)
        }
    }

    // MARK: - Scoring

    /// Par is the mastery line: 3 stars within par, 2 within the
    /// standard-moves budget, 1 beyond it — or 1 after any hint. Extra
    /// pours (+2) extend the budget and never cap stars by themselves.
    /// Note: poursUsed == canvas.count always (free undo restores both),
    /// so at a win poursUsed == par and a clean win is 3 stars; the
    /// 2-star line is the budget's safety net.
    private func earnedStars() -> Int {
        if hintsUsed > 0 { return 1 }
        if poursUsed <= par { return 3 }
        if poursUsed <= pourLimit { return 2 }
        return 1
    }
}
