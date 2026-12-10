import Foundation

// MARK: - V2 pour visuals (§6.2–6.3): authored blend recipes, runnable
// puzzle fixtures, and a solver.
//
// Game-palette IDs (see Palette.swift): cyan = Sky 5, yellow = Lemon 2,
// green = Lime 3, violet = Grape 7, red = Cherry 0. The spec's tutorial
// "cyan(5) + yellow(3) → green(4)" uses the spec's own numbering; the
// game keeps its authored palette, so the fixture spells the mapping out
// here instead of renumbering colors. Recipes are a game-authored lookup,
// NOT a claim of real pigment chemistry (§6.2). No color ID is invented
// at runtime; an unsupported mix becomes a "Custom blend" preview with a
// free undo, never a lock.

/// One ingredient: a pigment color and an exact integer unit count.
struct Ingredient: Equatable, Hashable {
    var colorID: Int
    var units: Int

    init(_ colorID: Int, _ units: Int) {
        self.colorID = colorID
        self.units = units
    }
}

/// An authored recipe: sorted inputs → one output color, same total units
/// (conservation: output units always equal the sum of input units).
struct BlendRecipe: Equatable {
    let inputs: [Ingredient] // sorted by colorID
    let outputColorID: Int
    let outputUnits: Int

    /// Exact match against a bag of ingredients, order-independent.
    func matches(_ ingredients: [Ingredient]) -> Bool {
        let have = ingredients.filter { $0.units > 0 }.sorted { $0.colorID < $1.colorID }
        return have == inputs
    }
}

enum BlendRecipes {
    /// The only authored recipes. 1+1 → 2 and 2+2 → 4 green.
    static let table: [BlendRecipe] = [
        BlendRecipe(inputs: [Ingredient(2, 1), Ingredient(5, 1)], outputColorID: 3, outputUnits: 2),
        BlendRecipe(inputs: [Ingredient(2, 2), Ingredient(5, 2)], outputColorID: 3, outputUnits: 4),
    ]

    static func match(for ingredients: [Ingredient]) -> BlendRecipe? {
        table.first { $0.matches(ingredients) }
    }
}

// MARK: - Fixtures (§6.3, developer test IDs, not replacements for ladder IDs)

enum PuzzleMode: Equatable {
    /// Classic layering: tap a supply, one band lands on the canvas.
    case layer
    /// The working beaker itself receives pigments and homogenizes on swirl.
    case blend
    /// Blend in a mixing cup, then layer the blend onto the canvas.
    case mixThenLayer
}

/// One authored puzzle. `target` is the expanded unit sequence,
/// bottom -> top (a 2-unit band is two equal entries, so unit boundaries
/// are never lost when adjacent layers share a color).
struct PuzzleFixture: Equatable {
    let id: String
    /// Player-facing name. The id ("pp_density_12") is internal and
    /// must never appear on a player-facing screen.
    let displayName: String
    let mode: PuzzleMode
    let modeLabel: String
    let target: [Int]
    let canvasCapacity: Int
    let cupCapacity: Int? // nil = no mixing cup
    let supplies: [Ingredient] // initial quantities, fixed order
    let par: Int // proposed mastery par (actions), not a hard limit
    let doses: [Int] // dose options shown for supply pours
    /// V3 §3/§5 — the short objective shown before the first tap
    /// ("Make the missing green.", "Recreate the target, bottom to top.").
    let objective: String

    var totalSupplyUnits: Int { supplies.reduce(0) { $0 + $1.units } }
}

enum BlendFixtures {
    /// §6.3: capacity 2; cyan1 + yellow1 → green2. Two transfers + one
    /// swirl (3 actions). Blend happens in the working beaker.
    static let blendTutorial = PuzzleFixture(
        id: "pp_blend_tutorial", displayName: "Blend Tutorial",
        mode: .blend, modeLabel: "Blend color",
        target: [3, 3], canvasCapacity: 2, cupCapacity: nil,
        supplies: [Ingredient(5, 1), Ingredient(2, 1)], par: 3, doses: [1],
        objective: "Create the missing green.")

    /// §6.3: target green2/yellow1/cyan1/violet1/red1/green2, canvas cap 8,
    /// cup cap 4, supplies cyan3/yellow3/violet1/red1. Recipes 1+1→2 and
    /// 2+2→4 green. Par-9 route: 2 cyan + 2 yellow into the cup (2
    /// actions at dose 2), swirl (1), transfer 2 green (1), direct
    /// yellow/cyan/violet/red (4), transfer remaining 2 green (1).
    /// Alternative: two separate small blends = 12 actions.
    static let inventoryAdvanced = PuzzleFixture(
        id: "pp_inventory_advanced", displayName: "Inventory · Mix + Layer",
        mode: .mixThenLayer, modeLabel: "Mix + layer",
        target: [3, 3, 2, 5, 7, 0, 3, 3], canvasCapacity: 8, cupCapacity: 4,
        supplies: [Ingredient(5, 3), Ingredient(2, 3), Ingredient(7, 1), Ingredient(0, 1)],
        par: 9, doses: [1, 2, 4],
        objective: "Make the missing green.")

    /// §6.3: 12-unit target A–H (game IDs 0–7), 8 sources. Layout /
    /// regression fixture: eight simultaneously visible sources and at
    /// least ten readable target units. A/C/E/G two units each, B/D/F/H
    /// one each.
    static let density12 = PuzzleFixture(
        id: "pp_density_12", displayName: "Grand Canvas",
        mode: .layer, modeLabel: "Layer artwork",
        target: [0, 1, 2, 3, 4, 5, 6, 7, 0, 2, 4, 6], canvasCapacity: 12, cupCapacity: nil,
        supplies: [Ingredient(0, 2), Ingredient(1, 1), Ingredient(2, 2), Ingredient(3, 1),
                   Ingredient(4, 2), Ingredient(5, 1), Ingredient(6, 2), Ingredient(7, 1)],
        par: 12, doses: [1],
        objective: "Recreate the target, bottom to top.")

    static let all: [PuzzleFixture] = [blendTutorial, inventoryAdvanced, density12]

    static func fixture(id: String) -> PuzzleFixture? {
        all.first { $0.id == id }
    }
}

// MARK: - Puzzle state machine (exact integer units, free undo)

/// The dynamic state of one fixture play-through. Value semantics: undo
/// is a snapshot restore, so it can never drift from the pre-state.
struct BlendPuzzleState: Equatable {
    var supplies: [Ingredient] // remaining, same order as fixture.supplies
    var cup: [Ingredient] = [] // unswirled ingredients in the mixing cup
    var cupBlended: Ingredient? // swirled result waiting in the cup
    var canvas: [PaintCanvasRun] = [] // settled runs, bottom -> top
    var canvasMixture: [Ingredient] = [] // unswirled ingredients in the working beaker
    var customBlend: Bool = false // last swirl made an unsupported Custom blend
    var actions: Int = 0

    /// Units currently held anywhere: supplies + cup + cup blend +
    /// canvas + canvas mixture. Must always equal the fixture total.
    var heldUnits: Int {
        supplies.reduce(0) { $0 + $1.units }
            + cup.reduce(0) { $0 + $1.units }
            + (cupBlended?.units ?? 0)
            + canvas.unitCount
            + canvasMixture.reduce(0) { $0 + $1.units }
    }

    var cupUnits: Int { cup.reduce(0) { $0 + $1.units } }
    var mixtureUnits: Int { canvasMixture.reduce(0) { $0 + $1.units } }

    func key() -> String {
        // The cup and the working-beaker mixture are unordered bags:
        // cyan-then-yellow and yellow-then-cyan are the same committed
        // state, so the key sorts them (V3 §4: different valid routes to
        // the same state must not change the derived UI). The canvas
        // stays ordered — bottom -> top is the puzzle.
        let sup = supplies.map { "\($0.colorID):\($0.units)" }.joined(separator: ",")
        let cupKey = cup.sorted { $0.colorID < $1.colorID }
            .map { "\($0.colorID):\($0.units)" }.joined(separator: ",")
        let blend = cupBlended.map { "\($0.colorID):\($0.units)" } ?? "-"
        let mix = canvasMixture.sorted { $0.colorID < $1.colorID }
            .map { "\($0.colorID):\($0.units)" }.joined(separator: ",")
        return "\(sup)|\(cupKey)|\(blend)|\(canvas.expanded.map { String($0) }.joined())|\(mix)"
    }
}

enum SwirlResult: Equatable {
    case nothing // nothing to swirl
    case blended(colorID: Int, units: Int) // authored recipe result
    case custom(units: Int) // unsupported mix: Custom blend preview, free undo
}

/// One fixture play-through. Every mutating action snapshots first, so
/// undo restores the exact pre-state including supplies, cup, canvas,
/// history and action count.
struct BlendPuzzle {
    let fixture: PuzzleFixture
    private(set) var state: BlendPuzzleState
    private var history: [BlendPuzzleState] = []

    init(fixture: PuzzleFixture) {
        self.fixture = fixture
        self.state = BlendPuzzleState(supplies: fixture.supplies)
    }

    var won: Bool { state.canvas.expanded == fixture.target }
    var canUndo: Bool { !history.isEmpty }

    // MARK: - Actions (each counts as one action, regardless of dose)

    /// Pour `dose` units of supply `index` into the cup (toCup) or the
    /// canvas. In blend mode a canvas pour joins the working-beaker
    /// mixture; in layer / mix-then-layer modes it lands as settled
    /// units. False when the dose, the supply, or the destination room
    /// does not allow it — no state changes.
    @discardableResult
    mutating func pourSupply(_ index: Int, dose: Int, toCup: Bool) -> Bool {
        guard fixture.supplies.indices.contains(index),
              fixture.doses.contains(dose), dose > 0,
              state.supplies[index].units >= dose else { return false }
        let colorID = fixture.supplies[index].colorID
        if toCup {
            guard let cap = fixture.cupCapacity, state.cupBlended == nil,
                  state.cupUnits + dose <= cap else { return false }
            snapshot()
            state.supplies[index].units -= dose
            addIngredient(&state.cup, colorID: colorID, units: dose)
        } else if fixture.mode == .blend {
            guard state.canvas.unitCount + state.mixtureUnits + dose <= fixture.canvasCapacity else { return false }
            snapshot()
            state.supplies[index].units -= dose
            addIngredient(&state.canvasMixture, colorID: colorID, units: dose)
        } else {
            guard state.canvas.unitCount + dose <= fixture.canvasCapacity else { return false }
            snapshot()
            state.supplies[index].units -= dose
            applyCanvasPour(canvas: &state.canvas, color: colorID, units: dose)
        }
        state.actions += 1
        return true
    }

    /// Transfer `dose` blended units from the cup onto the canvas as a
    /// settled layer. The remainder stays in the cup.
    @discardableResult
    mutating func pourCupToCanvas(dose: Int) -> Bool {
        guard let blended = state.cupBlended, dose > 0,
              fixture.doses.contains(dose) || dose == blended.units,
              state.canvas.unitCount + dose <= fixture.canvasCapacity,
              dose <= blended.units else { return false }
        snapshot()
        applyCanvasPour(canvas: &state.canvas, color: blended.colorID, units: dose)
        if dose == blended.units {
            state.cupBlended = nil
        } else {
            state.cupBlended = Ingredient(blended.colorID, blended.units - dose)
        }
        state.actions += 1
        return true
    }

    /// Swirl the mixing cup: an authored recipe becomes its output
    /// (same total units); anything else becomes a Custom blend preview.
    /// The player is never locked — undo is free.
    mutating func swirlCup() -> SwirlResult {
        guard !state.cup.isEmpty else { return .nothing }
        snapshot()
        let result = resolveSwirl(ingredients: state.cup)
        switch result {
        case .blended(let colorID, let units):
            state.cupBlended = Ingredient(colorID, units)
        case .custom(let units):
            // Color ID -1 is the Custom blend marker: it never matches a
            // target, and its display color is computed from the inputs.
            state.cupBlended = Ingredient(-1, units)
            state.customBlend = true
        case .nothing:
            break
        }
        state.cup = []
        state.actions += 1
        return result
    }

    /// Swirl the working beaker (blend mode): the mixture homogenizes
    /// into its authored result, or a Custom blend, as settled canvas.
    mutating func swirlCanvas() -> SwirlResult {
        guard !state.canvasMixture.isEmpty else { return .nothing }
        snapshot()
        let result = resolveSwirl(ingredients: state.canvasMixture)
        switch result {
        case .blended(let colorID, let units):
            applyCanvasPour(canvas: &state.canvas, color: colorID, units: units)
        case .custom(let units):
            applyCanvasPour(canvas: &state.canvas, color: -1, units: units)
            state.customBlend = true
        case .nothing:
            break
        }
        state.canvasMixture = []
        state.actions += 1
        return result
    }

    @discardableResult
    mutating func undo() -> Bool {
        guard let previous = history.popLast() else { return false }
        state = previous
        return true
    }

    mutating func restart() {
        state = BlendPuzzleState(supplies: fixture.supplies)
        history = []
    }

    // MARK: - Helpers

    private mutating func snapshot() {
        history.append(state)
    }

    private func addIngredient(_ bag: inout [Ingredient], colorID: Int, units: Int) {
        if let i = bag.firstIndex(where: { $0.colorID == colorID }) {
            bag[i].units += units
        } else {
            bag.append(Ingredient(colorID, units))
        }
    }

    /// Resolve a swirl: authored recipe, or Custom blend (same units).
    private func resolveSwirl(ingredients: [Ingredient]) -> SwirlResult {
        let total = ingredients.reduce(0) { $0 + $1.units }
        if let recipe = BlendRecipes.match(for: ingredients) {
            return .blended(colorID: recipe.outputColorID, units: recipe.outputUnits)
        }
        return .custom(units: total)
    }
}

// MARK: - Solver (§6.3: conservation, capacity, at least one exact path)

enum BlendSolver {
    /// Breadth-first search for the fewest actions that win the fixture.
    /// The search only enumerates solution-directed actions (pour a
    /// recipe ingredient into the cup/mixture, pour the next target unit
    /// onto the canvas, swirl a non-empty vessel, transfer a blended
    /// cup): it proves a solution exists and bounds the par, it does not
    /// enumerate wrong moves — wrong-move recovery is covered by the
    /// undo/replay tests, not by this search. Nil when no path is found
    /// within the depth/node caps.
    static func minimumActions(for fixture: PuzzleFixture,
                               maxDepth: Int = 16, maxNodes: Int = 100_000) -> Int? {
        var puzzle = BlendPuzzle(fixture: fixture)
        if puzzle.won { return 0 }
        var visited: Set<String> = [puzzle.state.key()]
        var frontier: [BlendPuzzle] = [puzzle]
        var nodes = 1
        for depth in 1...maxDepth {
            var next: [BlendPuzzle] = []
            for current in frontier {
                for candidate in successors(of: current) {
                    nodes += 1
                    guard nodes <= maxNodes else { return nil }
                    if candidate.won { return depth }
                    let key = candidate.state.key()
                    if visited.insert(key).inserted {
                        next.append(candidate)
                    }
                }
            }
            if next.isEmpty { return nil }
            frontier = next
            puzzle = frontier[0]
        }
        return nil
    }

    /// The legal successor states of one puzzle state (solution-directed).
    static func successors(of puzzle: BlendPuzzle) -> [BlendPuzzle] {
        var out: [BlendPuzzle] = []
        let fixture = puzzle.fixture
        let state = puzzle.state
        // Pour a supply into the cup (recipe ingredients only).
        if fixture.cupCapacity != nil, state.cupBlended == nil {
            for (i, supply) in fixture.supplies.enumerated() where supply.units > 0 {
                guard BlendRecipes.table.contains(where: { recipe in
                    recipe.inputs.contains { $0.colorID == fixture.supplies[i].colorID }
                }) else { continue }
                for dose in fixture.doses where dose <= state.supplies[i].units {
                    var next = puzzle
                    if next.pourSupply(i, dose: dose, toCup: true) { out.append(next) }
                }
            }
        }
        // Pour a supply onto the canvas: the next target unit, or a
        // recipe ingredient into the working-beaker mixture (blend mode).
        for (i, _) in fixture.supplies.enumerated() where state.supplies[i].units > 0 {
            let colorID = fixture.supplies[i].colorID
            let isNextTarget = state.canvas.unitCount < fixture.target.count
                && fixture.target[state.canvas.unitCount] == colorID
            let isBlendIngredient = fixture.mode == .blend
                && BlendRecipes.table.contains(where: { recipe in
                    recipe.inputs.contains { $0.colorID == colorID }
                })
            guard isNextTarget || isBlendIngredient else { continue }
            for dose in fixture.doses where dose <= state.supplies[i].units {
                var next = puzzle
                if next.pourSupply(i, dose: dose, toCup: false) { out.append(next) }
            }
        }
        // Swirl a non-empty vessel.
        if !state.cup.isEmpty {
            var next = puzzle
            if next.swirlCup() != .nothing { out.append(next) }
        }
        if !state.canvasMixture.isEmpty {
            var next = puzzle
            if next.swirlCanvas() != .nothing { out.append(next) }
        }
        // Transfer blended cup units onto the canvas.
        if state.cupBlended != nil {
            for dose in fixture.doses {
                var next = puzzle
                if next.pourCupToCanvas(dose: dose) { out.append(next) }
            }
            // Exact remainder transfer (dose may not be in the list).
            if let blended = state.cupBlended, !fixture.doses.contains(blended.units) {
                var next = puzzle
                if next.pourCupToCanvas(dose: blended.units) { out.append(next) }
            }
        }
        return out
    }
}

// MARK: - Pour-transaction math (§5.1, presentation quantities only)

/// Emission E(t) and arrival A(t) for the standard tap pour. The
/// authoritative model uses exact integers; these drive the presentation
/// only. Conservation: source + destination + in-flight == original total.
enum PourProgress {
    static func emitted(at t: TimeInterval) -> Double {
        clamp((t - 0.22) / 0.40, 0, 1)
    }

    static func arrived(at t: TimeInterval) -> Double {
        clamp((t - 0.30) / 0.40, 0, 1)
    }

    static func inFlight(amount: Double, at t: TimeInterval) -> Double {
        amount * (emitted(at: t) - arrived(at: t))
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }
}

// MARK: - Palette rank (§6.4: mastery milestones from unique completed artworks)

enum PaletteRank {
    /// (completed artworks, title), ascending. Milestones are the spec's
    /// fallback defaults (0/5/15/30/50).
    static let milestones: [(completed: Int, title: String)] = [
        (0, "Apprentice"), (5, "Colorist"), (15, "Artist"),
        (30, "Studio Artist"), (50, "Master Painter"),
    ]

    static func title(forCompleted completed: Int) -> String {
        var title = milestones[0].title
        for milestone in milestones where completed >= milestone.completed {
            title = milestone.title
        }
        return title
    }

    /// "Apprentice · 2 to next" / "Master Painter · complete" — the
    /// short form, sized for the 160pt side panel (the "Palette rank: "
    /// prefix truncated there; the win overlay prefixes it itself).
    static func line(forCompleted completed: Int) -> String {
        let title = title(forCompleted: completed)
        if let next = milestones.first(where: { $0.completed > completed }) {
            return "\(title) · \(next.completed - completed) to next"
        }
        return "\(title) · complete"
    }
}
