import Foundation

/// Number of bands the canvas tube holds. No target ever exceeds this.
let canvasCapacity = 6

// MARK: - Game mode

/// Which kind of run the engine is playing. The ladder is the 50
/// handcrafted levels; daily and endless runs settle through
/// RetentionStore and must NEVER touch the ladder's stars or unlocks.
enum GameMode: Equatable {
    case ladder(index: Int)
    case daily(date: Date)
    case endless(number: Int)
}

// MARK: - STARS INVARIANT (Package A, MATCH 4)
//
// Stars are earned ONLY by playing. The only write path to
// ProgressStore.stars is ProgressStore.recordWin, called only from
// PaintEngine when a ladder level is won by pouring the target.
// No purchase, coin spend, chest, reward-track claim, shop action, daily
// completion, or endless win may grant stars. Enforced by:
//  - PaintEngine: daily/endless wins skip recordWin entirely.
//  - tests/EngineRegression.swift: retention flows never change totalStars.
//  - scripts/test-engine.sh: grep check that recordWin is called only
//    from PaintEngine.swift.
// Stars gate the meta (Gallery rooms, Package D). Coins are the spendable
// currency; gems do not exist in this game.

// MARK: - Model

/// One pour adds a single band of the tapped supply color onto the canvas.
struct PaintPour: Equatable {
    let supplyIndex: Int
    let color: Int
}

/// A generated level: replicate `target` (color ids, bottom -> top) in the
/// player's canvas tube. `par` is the mastery line (3 stars within par);
/// `pourLimit` is the standard-moves budget (par + slack) — the 2-star
/// line, not a hard cap. Pouring past it never blocks completion.
struct PaintLevel {
    let index: Int             // 0-based
    let target: [Int]          // color ids, bottom -> top
    let supplyColors: [Int]    // unique color ids, one supply tube each
    let par: Int               // pours for 3 stars (== target.count)
    let pourLimit: Int         // standard-moves budget (par + slack); soft
}

// MARK: - Level kinds (Package B, MATCH 7-8)

/// What kind of ladder level this is. Challenge levels (every 15) cap
/// pours and cost a heart on failure; Masterpiece levels (end of each
/// 10-level set) pay a chest and complete a Gallery set. Level 30
/// (index 29) is BOTH: challenge rules + Masterpiece rewards + it
/// completes Gallery set 3. Daily/endless runs are never special kinds.
enum LevelKind: Equatable {
    case normal
    case challenge
    case masterpiece
    case challengeMasterpiece

    var isChallenge: Bool { self == .challenge || self == .challengeMasterpiece }
    var isMasterpiece: Bool { self == .masterpiece || self == .challengeMasterpiece }
}

extension PaintLevelGenerator {
    /// Ladder index (0-based) -> kind. Challenge: levels 15, 30, 45
    /// (index 14, 29, 44). Masterpiece: levels 10, 20, 40, 50 (index 9,
    /// 19, 39, 49). Level 30 (index 29) is both.
    static func kind(for index: Int) -> LevelKind {
        let isChallenge = index == 14 || index == 29 || index == 44
        let isMasterpiece = index == 9 || index == 19 || index == 29 || index == 39 || index == 49
        switch (isChallenge, isMasterpiece) {
        case (true, true): return .challengeMasterpiece
        case (true, false): return .challenge
        case (false, true): return .masterpiece
        case (false, false): return .normal
        }
    }

    /// Gallery set index (0-4) for a ladder index: sets are 10 levels
    /// each (1-10, 11-20, 21-30, 31-40, 41-50). A set completes when
    /// all ten of its levels have been won (Dec 10 color lane — the
    /// old finale-only rule contradicted the Gallery count).
    static func gallerySet(for index: Int) -> Int { index / 10 }
}

// MARK: - Rules (single source of truth)

/// Par is the mastery line, not a fail state (design review, Dec 9):
/// 3 stars for finishing within par, 2 within the standard-moves budget
/// (`pourLimit` = par + slack), 1 beyond it or after a hint. Running out
/// of standard moves NEVER blocks completion or requires payment — the
/// player can always keep pouring (the canvas is the only real limit),
/// and free Undo is always available. The old hard cap
/// (`poursUsed < pourLimit`) was dead code: `poursUsed == canvas.count`
/// always, and the canvas capacity (6) never exceeds the budget
/// (par + slack >= 6), so the cap could never bind — the canvas filled
/// first, and the +2 offer that followed it changed nothing. Removing it
/// cannot break the certified-solvable guarantee; it only makes the rule
/// honest. Levels stay deterministically solvable by construction.
func legalCanvasPour(canvas: [Int]) -> Bool {
    canvas.count < canvasCapacity
}

func applyCanvasPour(canvas: inout [Int], color: Int) {
    canvas.append(color)
}

func canvasMatches(_ canvas: [Int], target: [Int]) -> Bool {
    canvas == target
}

/// Length of the correct prefix: how many bottom bands already match the
/// target. Used by the "reveal next band" hint.
func correctPrefixLength(canvas: [Int], target: [Int]) -> Int {
    var n = 0
    for (a, b) in zip(canvas, target) {
        if a == b { n += 1 } else { break }
    }
    return n
}

// MARK: - Run-length canvas (D6: one shared canvas type)
//
// The ladder engine and the Mix Lab puzzle both hold a canvas of settled
// units, bottom -> top — but the ladder kept them expanded ([Int]) while
// Mix Lab's 12-unit canvas wraps a 6-row band rect (`band % 6`). The
// run-length form is the shared type: one run per contiguous colour,
// so a 2-unit band is one run of 2, and the renderers (SpriteKit
// LiquidNode and the SwiftUI run column) draw one fill per run instead
// of one pill per unit. The [Int] overloads above stay for the level
// generator's certify path, which enumerates expanded solutions.

/// One contiguous run of settled units: `units` of `colorID`, bottom ->
/// top. `colorID` -1 is the Mix Lab Custom blend marker (never matches
/// a target).
struct PaintCanvasRun: Equatable, Codable {
    var colorID: Int
    var units: Int

    var expanded: [Int] { Array(repeating: colorID, count: units) }
}

extension Array where Element == PaintCanvasRun {
    /// The expanded unit sequence, bottom -> top.
    var expanded: [Int] { flatMap { $0.expanded } }
    /// Total settled units (runs, not runs count).
    var unitCount: Int { reduce(0) { $0 + $1.units } }
}

/// Collapse an expanded unit sequence into runs: adjacent equal colors
/// merge into one run. The inverse of `expanded`.
func canvasRuns(for colors: [Int]) -> [PaintCanvasRun] {
    var runs: [PaintCanvasRun] = []
    for color in colors {
        if runs.last?.colorID == color {
            runs[runs.count - 1].units += 1
        } else {
            runs.append(PaintCanvasRun(colorID: color, units: 1))
        }
    }
    return runs
}

/// Run-length overloads: same rules as the [Int] versions, evaluated on
/// the expanded units so there is exactly one rule, not two.
func legalCanvasPour(canvas: [PaintCanvasRun]) -> Bool {
    canvas.unitCount < canvasCapacity
}

func applyCanvasPour(canvas: inout [PaintCanvasRun], color: Int, units: Int = 1) {
    guard units > 0 else { return }
    if canvas.last?.colorID == color {
        canvas[canvas.count - 1].units += units
    } else {
        canvas.append(PaintCanvasRun(colorID: color, units: units))
    }
}

func canvasMatches(_ canvas: [PaintCanvasRun], target: [Int]) -> Bool {
    canvas.expanded == target
}

func correctPrefixLength(canvas: [PaintCanvasRun], target: [Int]) -> Int {
    correctPrefixLength(canvas: canvas.expanded, target: target)
}

/// One encoded record keeps inventory and delivery IDs consistent on relaunch.
struct PaintPurchaseLedger: Codable {
    var refills = 0
    var delivered: Set<UInt64> = []
    // Optional for compatibility with ledgers created before refund tracking.
    var revokedIDs: Set<UInt64>?

    mutating func recordRevocation(id: UInt64) -> Bool {
        var ids = revokedIDs ?? []
        let inserted = ids.insert(id).inserted
        revokedIDs = ids
        return inserted
    }

    mutating func grant(id: UInt64, quantity: Int, revoked: Bool) -> Bool {
        guard !revoked, revokedIDs?.contains(id) != true, quantity > 0, !delivered.contains(id),
              refills <= Int.max - quantity else { return false }
        delivered.insert(id)
        refills += quantity
        return true
    }

    mutating func consume() -> Bool {
        guard refills > 0 else { return false }
        refills -= 1
        return true
    }

    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

struct PaintTurn: Codable {
    let canvas: [PaintCanvasRun]
    let poursUsed: Int
}

/// Save generation versioning (r3). Generation 2 = the
/// adjacency-constrained level generator (adjacent target bands
/// ΔE76 ≥ 40, all-distinct): levels re-rolled under it, so a
/// partial run saved against a generation-1 target may no
/// longer match the level it belongs to. On load, partial runs
/// from an older generation are cleared; stars, unlocked
/// progress and coins (separate stores/keys) are kept.
enum SaveGeneration {
    static let current = 2
    /// Legacy saves carry no version field: absent = 1.
    static func shouldClearPartial(savedVersion: Int?) -> Bool {
        (savedVersion ?? 1) < current
    }
}

struct PaintRun: Codable {
    let target: [Int]
    let canvas: [PaintCanvasRun]
    let poursUsed: Int
    let pourLimit: Int
    let hintsUsed: Int
    let usedExtraHelp: Bool
    let history: [PaintTurn]
    /// D5(ii) — total taps including undone ones, for the star grade.
    /// Defaults to 0 so runs saved before this field existed still
    /// decode (their grade is lenient on the first restore only; a won
    /// run is never restored — it is deleted on win).
    let totalPours: Int
    /// Generation that produced the level this run belongs to
    /// (SaveGeneration). Optional so legacy saves without the
    /// key decode as nil = generation 1.
    let generationVersion: Int?

    init(target: [Int], canvas: [PaintCanvasRun], poursUsed: Int, pourLimit: Int,
         hintsUsed: Int, usedExtraHelp: Bool, history: [PaintTurn], totalPours: Int = 0,
         generationVersion: Int? = SaveGeneration.current) {
        self.target = target
        self.canvas = canvas
        self.poursUsed = poursUsed
        self.pourLimit = pourLimit
        self.hintsUsed = hintsUsed
        self.usedExtraHelp = usedExtraHelp
        self.history = history
        self.totalPours = totalPours
        self.generationVersion = generationVersion
    }

    func isValid(for level: PaintLevel) -> Bool {
        target == level.target && canvas.unitCount <= canvasCapacity &&
        canvas.expanded.allSatisfy { level.supplyColors.contains($0) } &&
        poursUsed == canvas.unitCount && pourLimit >= level.pourLimit &&
        hintsUsed >= 0 &&
        (pourLimit == level.pourLimit || usedExtraHelp) &&
        history.count == canvas.unitCount && history.enumerated().allSatisfy { i, turn in
            turn.canvas.expanded == Array(canvas.expanded.prefix(i)) && turn.poursUsed == i
        }
    }
}
