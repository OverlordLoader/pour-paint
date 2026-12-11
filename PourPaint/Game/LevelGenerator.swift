import Foundation

// MARK: - Deterministic RNG

/// Tiny xorshift RNG so level N is identical on every device and every launch.
/// No level storage needed; generation is cheap enough to run on demand.
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        var x = state
        x ^= x << 13
        x ^= x >> 7
        x ^= x << 17
        state = x
        return x
    }
}

// MARK: - Level generator

enum PaintLevelGenerator {
    static let totalLevels = 50

    /// Splitmix64 finalizer for attempt seeds. The old seed was
    /// `base + salt` with salt incrementing by 1: xorshift outputs
    /// for neighbouring seeds are strongly correlated, and once the
    /// adjacency ΔE constraint narrowed Level 1 to 2 of 6
    /// permutations, no salt in 100k attempts produced a valid
    /// target — generation hung forever (r5 lane CI). Scrambling
    /// makes each attempt independent.
    static func attemptSeed(base: UInt64, salt: UInt64) -> UInt64 {
        var z = base ^ (salt &* 0xD1B5_4A32_D192_ED03) ^ 0xBEEF_1234
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// DEBUG smoke only (--smoke-reference): the deterministic
    /// reference scenario matching the locked concept's recipe — 6
    /// supplies 3×2, target [4, 0, 3, 4, 5, 2] (Mint/Cherry/Lime/
    /// Mint/Sky/Lemon, bottom→top) with the concept's settled stack
    /// [4, 0, 3] and cyan (4) incoming as the 4th pour. Set by
    /// ContentView from the launch arg, before any engine is created.
    /// The EngineRegression never sets it, so its per-level
    /// preconditions are unaffected. The reference bypasses `attempt`
    /// (and its distinctness guard) on purpose: the concept's own
    /// target has cyan twice (positions 0 and 3) — the reference
    /// reproduces the concept exactly, including the duplicate.
    static var debugReferenceLevel = false

    /// Difficulty ramp: more bands (3->6), bigger color pool (3->10), and the
    /// pour slack tightens (3->2->1) as levels progress. The pool reaches
    /// all 10 palette colors at index >= 40 (A2.5): ids 8 (Bubblegum) and
    /// 9 (Lagoon) can appear in late levels, so the full Pigment Codex
    /// is completable in real play.
    static func config(for index: Int) -> (bands: Int, colors: Int, slack: Int) {
        let bands: Int
        let colors: Int
        switch index {
        case 0..<10:  bands = 3; colors = 3
        case 10..<20: bands = 4; colors = 4
        case 20..<30: bands = 4; colors = 5
        case 30..<40: bands = 5; colors = 6
        default:      bands = 6; colors = 10
        }
        let slack: Int
        switch index {
        case 0..<10:  slack = 3
        case 10..<30: slack = 2
        default:      slack = 1
        }
        return (bands, colors, slack)
    }

    static func generate(index: Int) -> PaintLevel {
        if debugReferenceLevel {
            return PaintLevel(index: index,
                              target: [4, 0, 3, 4, 5, 2],
                              supplyColors: [2, 5, 4, 7, 0, 3],
                              par: 6, pourLimit: 7)
        }
        for salt in 0..<Self.maxAttempts {
            var rng = SeededRNG(seed: attemptSeed(
                base: UInt64(index) &* 0x9E3779B97F4A7C15, salt: UInt64(salt)))
            if let level = attempt(index: index, rng: &rng) { return level }
        }
        return fallbackLevel(index: index)
    }

    /// MATCH 1 — the Daily Painting: same UTC date -> same level, on every
    /// device. The date seed drives the salt, so the level is deterministic
    /// per date and independent of the ladder. Difficulty cycles across the
    /// month (pseudo-index 20..<50 -> 4-6 bands, 5-10 colors, slack 1-2).
    /// Certified solvable through the same `attempt` path as the ladder.
    static func generateDaily(date: Date) -> PaintLevel {
        let seed = DailyPuzzle.dailySeed(for: date)
        let pseudoIndex = 20 + Int(seed % 30)
        let salt0 = seed &* 0x9E3779B97F4A7C15
        for salt in 0..<Self.maxAttempts {
            var rng = SeededRNG(seed: attemptSeed(
                base: UInt64(pseudoIndex) &* 0x9E3779B97F4A7C15 ^ salt0,
                salt: UInt64(salt)))
            if let level = attempt(index: pseudoIndex, rng: &rng) { return level }
        }
        return fallbackLevel(index: pseudoIndex)
    }

    /// MATCH 6 — endless levels after level 50. Number is 1-based: endless
    /// #1 is the first level past the ladder. Hardest ladder config
    /// (6 bands, 10 colors, slack 1), seeded by the endless number so level
    /// N is identical on every device. Certified solvable by construction —
    /// the same solution-first + replay-certify path as the ladder.
    static func generateEndless(number: Int) -> PaintLevel {
        precondition(number >= 1, "Endless numbers start at 1")
        let salt0 = UInt64(number) &* 0x9E3779B97F4A7C15
        for salt in 0..<Self.maxAttempts {
            var rng = SeededRNG(seed: attemptSeed(
                base: 50 &* 0x9E3779B97F4A7C15 ^ salt0, salt: UInt64(salt)))
            if let level = attempt(index: 49, rng: &rng) { return level }
        }
        return fallbackLevel(index: 49)
    }

    /// Hard cap on rejection-sampling attempts per level (r3).
    /// The adjacency constraint once hung generation forever
    /// (correlated seeds); scrambling fixed that instance, but
    /// an unbounded loop is still a production hang waiting for
    /// the next constraint. 100k attempts is far beyond any
    /// observed need (worst config row accepts ~1/3 of attempts;
    /// Level 1's 2/6 permutations accept within a handful), and
    /// past the cap the deterministic fallback below returns a
    /// valid level instead of spinning.
    static let maxAttempts = 100_000

    /// Adjacent-band discriminability: ΔE76 ≥ 40 (see attempt).
    static func adjacencyOK(_ target: [Int]) -> Bool {
        for (a, b) in zip(target, target.dropFirst()) {
            func rgb(_ c: GameColor) -> (r: Int, g: Int, b: Int) {
                (Int((c.hex >> 16) & 0xFF), Int((c.hex >> 8) & 0xFF),
                 Int(c.hex & 0xFF))
            }
            if PaintMaterial.deltaE76(rgb(Palette.color(id: a)),
                                      rgb(Palette.color(id: b))) < 40 {
                return false
            }
        }
        return true
    }

    /// Decoy supplies (r4; A1.7 was index ≥ 30 only, which
    /// fired on just 10 of 50 levels — r7 Claude D-4): from
    /// index 10, fill the rack to its 6-tube cap with colors
    /// NOT in the target, drawn from the FULL palette — the
    /// config pool alone has no unused color at indices
    /// 10–19 (bands = colors), so pool-only decoys cannot
    /// exist there. Levels 11–40 then carry 1–2 decoys and a
    /// tube on the rack no longer proves its color is in the
    /// artwork. Indices 0–9 stay decoy-free (tutorial row).
    /// 6-band levels (40–49, endless) already fill the cap
    /// with target colors: a decoy there needs a 7-tube rack,
    /// whose 44 DU tiles scale to ~37pt on an SE — below the
    /// 44pt touch floor (PourLayout.rackGrid) — so the team
    /// decision is to keep the cap and NAME the limit: at
    /// 6 bands the rack is still the answer key by
    /// construction — including 1/3 of Daily Paintings
    /// (pseudoIndex 20-49, 6 bands from 40; r8 Claude N-6). Decoys never enter the certified
    /// solution, so solvability is untouched.
    static func addDecoys(supply: [Int], target: [Int], index: Int,
                          rng: inout SeededRNG) -> [Int] {
        guard index >= 10 else { return supply }
        var supply = supply
        let decoys = Palette.all.map(\.id)
            .filter { !target.contains($0) }
            .shuffled(using: &rng)
        for color in decoys where supply.count < 6 {
            supply.append(color)
        }
        supply.shuffle(using: &rng)
        return supply
    }

    /// Deterministic fallback level (r3): greedy depth-first
    /// search over permutations of the config pool for a target
    /// that is all-distinct with adjacent ΔE76 ≥ 40 — the same
    /// constraints `attempt` enforces, so the fallback is a
    /// legal, solvable level (supply = target plus the same
    /// decoy pass as `attempt`, shuffled with a fixed seed,
    /// par = bands, pourLimit = bands + slack).
    /// Every config row is satisfiable (enumerated in review:
    /// 2/6 … 105072/151200), so the search always succeeds; the
    /// final guard is unreachable belt-and-braces that still
    /// returns a playable level rather than crashing.
    static func fallbackLevel(index: Int) -> PaintLevel {
        let (bands, colorCount, slack) = config(for: index)
        var target: [Int] = []
        func search() -> Bool {
            if target.count == bands { return true }
            for color in 0..<colorCount where !target.contains(color) {
                target.append(color)
                if adjacencyOK(target) && search() { return true }
                target.removeLast()
            }
            return false
        }
        if !search() {
            target = Array(0..<bands)
        }
        var rng = SeededRNG(seed: 0xFA11_BAC0 ^ UInt64(index))
        var supply = target
        supply.shuffle(using: &rng)
        supply = addDecoys(supply: supply, target: target,
                           index: index, rng: &rng)
        return PaintLevel(index: index, target: target,
                          supplyColors: supply, par: bands,
                          pourLimit: bands + slack)
    }

    /// Certified-solvable generation:
    ///  1. Generate a SOLUTION pour sequence first (random colors, never the
    ///     same color twice in a row — consecutive duplicates would be
    ///     indistinguishable bands in the tube).
    ///  2. Derive the target artwork from that solution.
    ///  3. CERTIFY: replay the solution through the real game rules
    ///     (legalCanvasPour / applyCanvasPour) and accept the level only if
    ///     every pour is legal, the canvas ends matching the target exactly,
    ///     and the pour count fits the limit. Discard and regenerate on any
    ///     failure.
    private static func attempt(index: Int, rng: inout SeededRNG) -> PaintLevel? {
        let (bands, colorCount, slack) = config(for: index)

        var solution: [Int] = []
        while solution.count < bands {
            let c = Int.random(in: 0..<colorCount, using: &rng)
            if solution.last == c { continue }
            solution.append(c)
        }
        let target = solution

        // Distinctness (Dec 10 Codex+Claude pass): every band a
        // different color — Level 50 shipped three of six bands as
        // the same teal (level data, not art), and a stack of
        // identical bands reads as a bug. Always satisfiable: bands
        // ≤ colors in every config row (3/3, 4/4, 4/5, 5/6, 6/10).
        // Reject and re-roll otherwise; determinism is preserved
        // (same seed sequence, more rejections).
        guard Set(target).count == bands else { return nil }

        // Positional discriminability (r5): adjacent target bands
        // must be ΔE76 ≥ 40 apart (adjacencyOK). The palette-wide
        // gate (≥30) is global; the failure was positional —
        // Level 1 shipped Tangerine/Lemon (ΔE 32.7, the tightest
        // warm pair) as adjacent rows in the first puzzle. Tight
        // pairs may still co-occur non-adjacently.
        guard adjacencyOK(target) else { return nil }

        // The supply rack holds the colors the target needs, shuffled
        // so tube position carries no information, plus decoys from
        // index 10 (addDecoys — full-palette pool, 6-tube cap, the
        // 6-band answer-key limit named there). The target — and its
        // certified solution, generated above — are unchanged:
        // decoys are never poured by the solution, so the 50
        // deterministic solutions still exist.
        var supply = Array(Set(target)).sorted()
        supply.shuffle(using: &rng)
        supply = addDecoys(supply: supply, target: target,
                           index: index, rng: &rng)

        let par = target.count
        let pourLimit = par + slack

        // CERTIFY through the real rules.
        var canvas: [Int] = []
        var poursUsed = 0
        for color in solution {
            guard legalCanvasPour(canvas: canvas) else { return nil }
            applyCanvasPour(canvas: &canvas, color: color)
            poursUsed += 1
        }
        guard canvasMatches(canvas, target: target) else { return nil }
        guard poursUsed == par && poursUsed <= pourLimit else { return nil }
        // Not trivial: at least two distinct colors in the artwork.
        guard Set(target).count >= 2 else { return nil }

        return PaintLevel(index: index, target: target, supplyColors: supply,
                          par: par, pourLimit: pourLimit)
    }
}
