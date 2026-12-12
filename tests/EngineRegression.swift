import Foundation
import CoreGraphics

// Only device feedback is stubbed; the engine, rules, generator and progress
// persistence below are the production sources compiled with real Combine.
enum TestSound { case click, pop }
final class SoundManager {
    static let shared = SoundManager()
    func play(_ sound: TestSound) {}
}
enum Haptics {
    static func tap() {}
    static func select() {}
    static func complete() {}
}

/// UTC "yyyy-MM-dd" -> Date. Shared by the fingerprint branch and the
/// retention checks below.
func utcDate(_ string: String) -> Date {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: string)!
}

@main struct EngineRegression {
    static func main() throws {
        if CommandLine.arguments.contains("--fingerprint") {
            for i in 0..<50 {
                let level = PaintLevelGenerator.generate(index: i)
                print("\(i):\(level.target):\(level.supplyColors)")
            }
            for day in ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04",
                        "2026-12-05", "2026-12-06", "2026-12-07"] {
                let level = PaintLevelGenerator.generateDaily(date: utcDate(day))
                print("daily:\(day):\(level.target):\(level.supplyColors)")
            }
            for n in 1...5 {
                let level = PaintLevelGenerator.generateEndless(number: n)
                print("endless:\(n):\(level.target):\(level.supplyColors)")
            }
            return
        }
        let suite = "pourpaint.regression.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = ProgressStore(defaults: defaults)
        func engine(_ i: Int) -> PaintEngine {
            let e = PaintEngine(levelIndex: i, defaults: defaults, progress: progress)
            e.onEvent = { [weak e] event in
                e?.setBusy(false)
                if case .levelWon = event { e?.celebrationFinished() }
            }
            return e
        }
        func solve(_ e: PaintEngine) {
            for color in e.level.target.dropFirst(e.canvasUnitCount) {
                e.tapSupply(e.level.supplyColors.firstIndex(of: color)!)
            }
        }
        for index in 0..<50 {
            let e = engine(index)
            let level = e.level
            precondition(level.target.count <= canvasCapacity)
            // Positional discriminability (r5): adjacent bands ΔE ≥ 40.
            for (a, b) in zip(level.target, level.target.dropFirst()) {
                func rgb(_ id: Int) -> (r: Int, g: Int, b: Int) {
                    let hex = Palette.color(id: id).hex
                    return (Int((hex >> 16) & 0xFF), Int((hex >> 8) & 0xFF),
                            Int(hex & 0xFF))
                }
                precondition(PaintMaterial.deltaE76(rgb(a), rgb(b)) >= 40,
                             "level \(index + 1) adjacent bands \(a)-\(b) ΔE")
            }
            // Decoys (r4, was index >= 30 only): from index 10 the
            // rack fills to the 6-tube cap with decoy colors drawn
            // from the full palette (the config pool alone has no
            // unused color at indices 10–19), so levels 11–40 carry
            // 1–2 decoys and the rack stops being the answer key.
            // Indices 0–9 are the tutorial row: rack = target.
            // Indices 40–49 (6 bands) fill the cap with target
            // colors alone — no decoy fits without a 7-tube rack,
            // whose 44 DU tiles scale to ~37pt on an SE, below the
            // 44pt touch floor; that limit is named, not hidden
            // (see LevelGenerator.addDecoys). Either way every
            // target color is on the rack and no tube duplicates.
            if index < 10 {
                precondition(Set(level.supplyColors) == Set(level.target),
                             "tutorial rack is exactly the target, index \(index)")
            } else if index < 40 {
                precondition(Set(level.target).isSubset(of: Set(level.supplyColors)))
                precondition(level.supplyColors.count == 6,
                             "decoys fill the rack, index \(index)")
                precondition(Set(level.supplyColors).count == 6)
                precondition(Set(level.supplyColors).subtracting(level.target).count
                             == 6 - level.target.count,
                             "decoy count at index \(index)")
            } else {
                precondition(Set(level.supplyColors) == Set(level.target),
                             "6-band rack cap leaves no decoy slot, index \(index)")
                precondition(level.supplyColors.count == 6)
            }
            e.tapSupply(-1)
            precondition(e.canvas.isEmpty)
            e.tapSupply(level.supplyColors.firstIndex(of: level.target[0])!)
            let resumed = engine(index)
            precondition(resumed.canvas == e.canvas && resumed.poursUsed == 1 && resumed.canUndo)
            resumed.undo()
            precondition(resumed.canvas.isEmpty && resumed.poursUsed == 0)
            // D5(ii) — the tap-then-undo above already spent 1 total
            // tap, so solving from here would grade 2 stars, not 3.
            // Restart for a genuinely fresh attempt: the 3-star check
            // below is about a clean solve, not about the restore path
            // (which the three preconditions above already proved).
            resumed.restart()
            solve(resumed)
            precondition(resumed.won && resumed.showWinOverlay && resumed.lastStars == 3)
            precondition(progress.stars(for: index) == 3)
            precondition(!resumed.addPours(2))
            resumed.restart()
            precondition(!resumed.won && !resumed.showWinOverlay && !resumed.canUndo)
            _ = resumed.revealHint()
            let helped = engine(index)
            precondition(helped.hintsUsed == 1)
            solve(helped)
            precondition(helped.lastStars == 1 && progress.stars(for: index) == 3)
        }
        precondition(progress.unlocked == 50 && progress.totalStars == 150)
        let reloaded = ProgressStore(defaults: defaults)
        precondition(reloaded.unlocked == 50 && reloaded.totalStars == 150)
        progress.recordWin(level: -1, stars: 3)
        progress.recordWin(level: 999, stars: 99)
        precondition(progress.totalStars == 150)

        let full = engine(49)
        let wrong = full.level.supplyColors.first { $0 != full.level.target[0] }!
        for _ in 0..<canvasCapacity { full.tapSupply(full.level.supplyColors.firstIndex(of: wrong)!) }
        precondition(!full.won && full.canvasUnitCount == canvasCapacity)
        let before = full.poursUsed
        full.tapSupply(0)
        precondition(full.poursUsed == before)
        _ = full.revealHint()
        precondition(full.hintText.contains("Undo"))
        precondition(!full.addPours(0) && !full.addPours(-2))
        precondition(full.addPours(2))
        let recovered = engine(49)
        precondition(recovered.pourLimit == full.pourLimit && recovered.usedExtraHelp)
        for _ in 0..<canvasCapacity { recovered.undo() }
        solve(recovered)
        precondition(recovered.lastStars == 1)
        // No hard failure (design review, Dec 9): par is the mastery line,
        // not a fail state. The pour limit is a soft standard-moves budget,
        // not a cap — a pour is legal whenever the canvas has room, even
        // far past the budget. (The old hard cap was dead code: poursUsed
        // == canvas.count always, and the canvas capacity never exceeds
        // the budget, so the cap could never bind.)
        precondition(legalCanvasPour(canvas: [0, 1]))
        precondition(!legalCanvasPour(canvas: [0, 0, 0, 0, 0, 0]))
        // D5(ii) — extra moves past par (via free undo/redo) now cost
        // stars: the grade is scored on TOTAL taps including undone
        // ones. Level 0: par 3, budget 6, +2 lifts it to 8. Over: 3
        // wrong + undo + 3 wrong + undo + clean solve = 9 total taps
        // > 8, so the win is 1 star. The level still completes — the
        // budget is a mastery line, never a block.
        let over = engine(0)
        let overWrong = over.level.supplyColors.first { $0 != over.level.target[0] }!
        for _ in 0..<3 { over.tapSupply(over.level.supplyColors.firstIndex(of: overWrong)!) }
        for _ in 0..<3 { over.undo() }
        for _ in 0..<3 { over.tapSupply(over.level.supplyColors.firstIndex(of: overWrong)!) }
        for _ in 0..<3 { over.undo() }
        precondition(over.addPours(2) && over.pourLimit == over.level.pourLimit + 2)
        solve(over)
        precondition(over.won && over.totalPours == 9 && over.lastStars == 1)
        // A full wrong canvas is recoverable by free undo — never a loss.
        // Level 0's budget is 6, so a full canvas is also out of standard
        // moves; undoing and solving still wins, at 1 star (6 wrong + 6
        // undone + 3 solve = 9 total taps > 6).
        let stuck = engine(0)
        let stuckWrong = stuck.level.supplyColors.first { $0 != stuck.level.target[0] }!
        for _ in 0..<canvasCapacity { stuck.tapSupply(stuck.level.supplyColors.firstIndex(of: stuckWrong)!) }
        precondition(!stuck.won && stuck.canvasUnitCount == canvasCapacity && stuck.outOfPours)
        for _ in 0..<canvasCapacity { stuck.undo() }
        precondition(stuck.canvas.isEmpty && stuck.poursUsed == 0)
        solve(stuck)
        precondition(stuck.won && stuck.totalPours == 9 && stuck.lastStars == 1)
        // D5(ii) — 2 stars is achievable: one corrected mistake. Level
        // 0: 1 wrong pour + undo + clean solve = 4 total taps; par 3,
        // budget 6, so 4 <= 6 is 2 stars. The committed canvas is still
        // the clean 3-band solve (poursUsed == 3).
        let twoStar = engine(0)
        let twoWrong = twoStar.level.supplyColors.first { $0 != twoStar.level.target[0] }!
        twoStar.tapSupply(twoStar.level.supplyColors.firstIndex(of: twoWrong)!)
        twoStar.undo()
        solve(twoStar)
        precondition(twoStar.won && twoStar.totalPours == 4 && twoStar.poursUsed == 3)
        precondition(twoStar.lastStars == 2)
        let locked = engine(0)
        locked.setBusy(true)
        locked.tapSupply(0)
        locked.restart()
        precondition(locked.canvas.isEmpty && locked.busy)
        locked.setBusy(false)
        locked.celebrationFinished()
        precondition(!locked.showWinOverlay)
        defaults.set(Data("broken".utf8), forKey: "pourpaint.run.0")
        precondition(engine(0).canvas.isEmpty)

        // Generator fallback (r3, decoys r4): bounded attempts +
        // deterministic fallback must be a legal level for every
        // config row — distinct target, adjacent ΔE ≥ 40, supply
        // a superset of the target with the same decoy rule as
        // attempt (rack filled to 6 from index 10 while bands < 6),
        // par = bands, pourLimit = bands + slack.
        for index in [0, 5, 10, 15, 20, 25, 30, 35, 40, 49] {
            let fallback = PaintLevelGenerator.fallbackLevel(index: index)
            let config = PaintLevelGenerator.config(for: index)
            precondition(fallback.target.count == config.bands
                         && Set(fallback.target).count == config.bands
                         && fallback.target.allSatisfy { (0..<config.colors).contains($0) }
                         && PaintLevelGenerator.adjacencyOK(fallback.target)
                         && Set(fallback.target).isSubset(of: Set(fallback.supplyColors))
                         && Set(fallback.supplyColors).count == fallback.supplyColors.count
                         && fallback.supplyColors.count
                             == (index >= 10 && config.bands < 6 ? 6 : config.bands)
                         && fallback.par == config.bands
                         && fallback.pourLimit == config.bands + config.slack,
                         "fallback level valid for index \(index)")
            precondition(PaintLevelGenerator.fallbackLevel(index: index).target
                         == fallback.target,
                         "fallback deterministic for index \(index)")
        }
        print("PASS: generator fallback valid + deterministic (all config rows)")

        // Save generation migration (r3): legacy (absent = 1)
        // partial runs clear on load; stars/unlocked survive;
        // version stamps to current; a current-generation run
        // restores normally.
        precondition(SaveGeneration.shouldClearPartial(savedVersion: nil))
        precondition(SaveGeneration.shouldClearPartial(savedVersion: 1))
        precondition(!SaveGeneration.shouldClearPartial(
            savedVersion: SaveGeneration.current))
        let migSuite = "pourpaint.regression.migration.\(UUID().uuidString)"
        let migDefaults = UserDefaults(suiteName: migSuite)!
        defer { migDefaults.removePersistentDomain(forName: migSuite) }
        migDefaults.set(7, forKey: "pourpaint.unlocked")
        migDefaults.set(try JSONEncoder().encode([0: 3, 1: 2]),
                        forKey: "pourpaint.stars")
        migDefaults.set(Data("legacy-partial".utf8), forKey: "pourpaint.run.3")
        migDefaults.set(Data("legacy-daily".utf8),
                        forKey: "pourpaint.run.daily.2026-12-01")
        let genMigrated = ProgressStore(defaults: migDefaults)
        precondition(genMigrated.unlocked == 7 && genMigrated.totalStars == 5,
                     "migration keeps stars/unlocked")
        precondition(migDefaults.data(forKey: "pourpaint.run.3") == nil
                     && migDefaults.data(forKey: "pourpaint.run.daily.2026-12-01") == nil,
                     "migration clears legacy partial runs")
        precondition(migDefaults.integer(forKey: "pourpaint.generation-version")
                     == SaveGeneration.current,
                     "migration stamps current generation")
        // Second load: stamped, so a fresh partial survives.
        migDefaults.set(Data("fresh-partial".utf8), forKey: "pourpaint.run.3")
        _ = ProgressStore(defaults: migDefaults)
        precondition(migDefaults.data(forKey: "pourpaint.run.3") != nil,
                     "current-generation partial not cleared")
        print("PASS: save generation migration clears legacy partials, keeps progress")

        var ledger = PaintPurchaseLedger()
        precondition(ledger.grant(id: 100, quantity: 10, revoked: false))
        precondition(!ledger.grant(id: 100, quantity: 10, revoked: false))
        precondition(!ledger.grant(id: 101, quantity: 10, revoked: true))
        precondition(ledger.recordRevocation(id: 101))
        precondition(!ledger.recordRevocation(id: 101))
        precondition(!ledger.grant(id: 101, quantity: 10, revoked: false))
        precondition(ledger.refills == 10)
        let data = try JSONEncoder().encode(ledger)
        var restored = try JSONDecoder().decode(PaintPurchaseLedger.self, from: data)
        precondition(!restored.grant(id: 100, quantity: 10, revoked: false))
        precondition(!restored.grant(id: 101, quantity: 10, revoked: false))
        for _ in 0..<10 { precondition(restored.consume()) }
        precondition(!restored.consume() && restored.refills == 0)
        let ledgerURL = URL(fileURLWithPath: ".ai/tmp/ledger-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: ledgerURL) }
        try ledger.write(to: ledgerURL)
        let durable = try JSONDecoder().decode(PaintPurchaseLedger.self, from: Data(contentsOf: ledgerURL))
        precondition(durable.refills == 10 && durable.delivered.contains(100))
        precondition(durable.revokedIDs?.contains(101) == true)
        let oldLedger = try JSONDecoder().decode(PaintPurchaseLedger.self,
            from: Data(#"{"refills":4,"delivered":[90]}"#.utf8))
        precondition(oldLedger.refills == 4 && oldLedger.revokedIDs == nil)
        do {
            try ledger.write(to: ledgerURL.appendingPathComponent("impossible.json"))
            preconditionFailure("Writing below a regular file must fail")
        } catch {
            let unchanged = try Data(contentsOf: ledgerURL)
            let preserved = try JSONDecoder().decode(PaintPurchaseLedger.self, from: unchanged)
            precondition(preserved.refills == 10 && preserved.delivered == durable.delivered &&
                         preserved.revokedIDs == durable.revokedIDs)
        }
        // MARK: - Package A retention: daily determinism, streak, coins,
        // reward track, shop, endless, XP hook, stars-never-sold.
        func retentionEngine(mode: GameMode) -> PaintEngine {
            let e = PaintEngine(mode: mode, defaults: defaults, progress: progress)
            e.onEvent = { [weak e] event in
                e?.setBusy(false)
                if case .levelWon = event { e?.celebrationFinished() }
            }
            return e
        }
        func retentionURL() -> URL {
            FileManager.default.temporaryDirectory
                .appendingPathComponent("retention-\(UUID().uuidString).json")
        }

        // Catalog sizes: 9 tube styles (8+ required), 7 backgrounds, 4 finishes.
        precondition(Cosmetics.tubeStyles.count == 9)
        precondition(Cosmetics.backgrounds.count == 7)
        precondition(Cosmetics.finishes.count == 4)
        precondition(Cosmetics.finishes.map(\.id) == ["finish-glossy", "finish-matte", "finish-glitter", "finish-neon"])
        precondition(Cosmetics.all.allSatisfy { $0.price >= 0 })
        precondition(Cosmetics.defaultOwnedIDs.allSatisfy { Cosmetics.cosmetic(id: $0)?.price == 0 })

        // MATCH 1 — daily determinism: same date -> same level; seeds differ.
        let dec8 = utcDate("2026-12-08")
        let dailyA = PaintLevelGenerator.generateDaily(date: dec8)
        let dailyB = PaintLevelGenerator.generateDaily(date: dec8)
        precondition(dailyA.target == dailyB.target && dailyA.supplyColors == dailyB.supplyColors)
        precondition(DailyPuzzle.dailySeed(for: dec8) == 20261208)
        precondition(DailyPuzzle.dailySeed(for: dec8) != DailyPuzzle.dailySeed(for: utcDate("2026-12-09")))
        precondition((4...6).contains(dailyA.target.count))
        // The daily pseudo-index (20..<50) is >= 10, so a daily
        // rack carries decoys while bands < 6 and is exactly the
        // 6 target colors at 6 bands — either way 6 tubes:
        // target ⊆ supply, never the
        // reverse assumption. (Dec 8, 2026's pseudo-index is 28:
        // 4 bands, so r4 decoys fill its rack to 6.)
        precondition(Set(dailyA.target).isSubset(of: Set(dailyA.supplyColors)))
        precondition(dailyA.supplyColors.count == 6)
        precondition(dailyA.pourLimit == dailyA.par + 1 || dailyA.pourLimit == dailyA.par + 2)
        // A daily win never touches the ladder's stars or unlocks.
        let dailyEngine = retentionEngine(mode: .daily(date: dec8))
        solve(dailyEngine)
        precondition(dailyEngine.won && dailyEngine.lastStars == 3)
        precondition(progress.totalStars == 150 && progress.unlocked == 50)

        // MATCH 1 + 3 — streak math and coin math, re-derived by hand.
        // 3-star daily win = 20 win coins + 20 daily bonus (+ milestone).
        let storeA = RetentionStore(fileURL: retentionURL())
        var outcome = storeA.recordDailyWin(date: utcDate("2026-12-01"), stars: 3)
        precondition(!outcome.alreadyDone && outcome.coinsEarned == 40 && outcome.streak == 1 && outcome.milestoneBonus == 0)
        outcome = storeA.recordDailyWin(date: utcDate("2026-12-02"), stars: 3)
        precondition(outcome.coinsEarned == 40 && outcome.streak == 2 && storeA.coins == 80)
        outcome = storeA.recordDailyWin(date: utcDate("2026-12-03"), stars: 2)
        precondition(outcome.coinsEarned == 60 && outcome.streak == 3 && outcome.milestoneBonus == 25)
        precondition(storeA.coins == 140 && storeA.dailyBestStreak == 3 && storeA.artistXP == 70)
        outcome = storeA.recordDailyWin(date: utcDate("2026-12-05"), stars: 3)  // Dec 4 missed
        precondition(outcome.coinsEarned == 40 && outcome.streak == 1 && storeA.coins == 180)
        precondition(storeA.artistXP == 95)
        outcome = storeA.recordDailyWin(date: utcDate("2026-12-05"), stars: 3)  // same day twice
        precondition(outcome.alreadyDone && outcome.coinsEarned == 0 && storeA.coins == 180)
        precondition(storeA.isDailyDone(date: utcDate("2026-12-05")) && storeA.dailyStars(for: utcDate("2026-12-05")) == 3)
        precondition(!storeA.isDailyDone(date: utcDate("2026-12-06")))

        // MATCH 3 — coin earn/spend math; no negative balances.
        let storeBURL = retentionURL()
        let storeB = RetentionStore(fileURL: storeBURL)
        precondition(storeB.coins == 0 && storeB.earnCoins(100) && storeB.coins == 100)
        precondition(!storeB.earnCoins(0) && !storeB.earnCoins(-5))
        precondition(storeB.spendCoins(60) && storeB.coins == 40)
        precondition(!storeB.spendCoins(50) && !storeB.spendCoins(0) && !storeB.spendCoins(-5))
        precondition(storeB.coins == 40)
        // MATCH 5 — shop purchase/equip persistence.
        precondition(!storeB.buyCosmetic(id: "tube-neon"))  // 150 > 40
        precondition(storeB.earnCoins(200) && storeB.buyCosmetic(id: "tube-neon") && storeB.coins == 90)
        precondition(!storeB.buyCosmetic(id: "tube-neon"))  // already owned
        precondition(storeB.isOwned(Cosmetics.cosmetic(id: "tube-neon")!))
        precondition(!storeB.equipCosmetic(id: "tube-galaxy"))  // not owned
        precondition(storeB.equipCosmetic(id: "tube-neon") && storeB.equippedTubeStyle.id == "tube-neon")
        precondition(!storeB.buyCosmetic(id: "bg-ocean"))  // 100 > 90
        precondition(storeB.earnCoins(20) && storeB.buyCosmetic(id: "bg-ocean") && storeB.coins == 10)
        precondition(storeB.equipCosmetic(id: "bg-ocean") && storeB.equippedBackground.id == "bg-ocean")
        // XP hook: ladder win 3 stars = +20 coins, +25 XP; 1 star = +10, +15.
        precondition(storeB.recordLadderWin(stars: 3) == 20 && storeB.coins == 30 && storeB.artistXP == 25)
        precondition(storeB.recordLadderWin(stars: 1) == 10 && storeB.coins == 40 && storeB.artistXP == 40)
        // Atomic persistence: a fresh store over the same file reloads it.
        let storeBReloaded = RetentionStore(fileURL: storeBURL)
        precondition(storeBReloaded.coins == 40 && storeBReloaded.artistXP == 40)
        precondition(storeBReloaded.equippedTubeStyle.id == "tube-neon")
        precondition(storeBReloaded.equippedBackground.id == "bg-ocean")
        precondition(storeBReloaded.isOwned(Cosmetics.cosmetic(id: "tube-neon")!))
        precondition(storeBReloaded.isOwned(Cosmetics.cosmetic(id: "bg-ocean")!))

        // MATCH 2 — 7-day reward track. Days 1-6 pay 10/15/20/25/30/40;
        // day 7 is a chest: 100 coins + the first unowned cosmetic
        // (tube-vintage, the first unowned in catalog order); then day 1 again.
        let storeC = RetentionStore(fileURL: retentionURL())
        var claim = storeC.claimRewardTrack(date: utcDate("2026-12-01"))
        precondition(!claim.alreadyClaimed && claim.coinsEarned == 10 && storeC.rewardTrackDay == 2)
        claim = storeC.claimRewardTrack(date: utcDate("2026-12-01"))
        precondition(claim.alreadyClaimed && claim.coinsEarned == 0 && storeC.coins == 10)
        precondition(storeC.claimRewardTrack(date: utcDate("2026-12-02")).coinsEarned == 15)
        precondition(storeC.claimRewardTrack(date: utcDate("2026-12-03")).coinsEarned == 20)
        precondition(storeC.claimRewardTrack(date: utcDate("2026-12-04")).coinsEarned == 25)
        precondition(storeC.claimRewardTrack(date: utcDate("2026-12-05")).coinsEarned == 30)
        precondition(storeC.claimRewardTrack(date: utcDate("2026-12-06")).coinsEarned == 40)
        precondition(storeC.coins == 140 && storeC.rewardTrackDay == 7)
        claim = storeC.claimRewardTrack(date: utcDate("2026-12-07"))
        precondition(!claim.alreadyClaimed && claim.coinsEarned == 100 && claim.cosmeticGranted?.id == "tube-vintage")
        precondition(storeC.coins == 240 && storeC.rewardTrackDay == 1)
        precondition(storeC.isOwned(Cosmetics.cosmetic(id: "tube-vintage")!))
        precondition(storeC.claimRewardTrack(date: utcDate("2026-12-08")).coinsEarned == 10)
        precondition(storeC.rewardTrackDay == 2)

        // MATCH 6 — endless generation: deterministic, solvable by
        // construction (25 levels solved through the real engine rules).
        for n in 1...25 {
            let first = PaintLevelGenerator.generateEndless(number: n)
            let second = PaintLevelGenerator.generateEndless(number: n)
            precondition(first.target == second.target && first.supplyColors == second.supplyColors)
            precondition(first.target.count == 6 && Set(first.supplyColors).count == first.supplyColors.count)
            precondition(first.pourLimit == first.par + 1)
            let endlessEngine = retentionEngine(mode: .endless(number: n))
            solve(endlessEngine)
            precondition(endlessEngine.won && endlessEngine.lastStars == 3)
        }
        // Endless settlement: streak/total-stars/best-level, abandon resets.
        let storeD = RetentionStore(fileURL: retentionURL())
        precondition(storeD.recordEndlessWin(number: 1, stars: 3) == 20)
        precondition(storeD.endlessCurrentStreak == 1 && storeD.endlessBestStreak == 1)
        precondition(storeD.endlessTotalStars == 3 && storeD.endlessPlayed == 1 && storeD.endlessBestLevel == 1)
        precondition(storeD.nextEndlessNumber == 2)
        precondition(storeD.recordEndlessWin(number: 2, stars: 2) == 15)
        precondition(storeD.recordEndlessWin(number: 3, stars: 3) == 20)
        precondition(storeD.coins == 55 && storeD.artistXP == 70)
        precondition(storeD.endlessCurrentStreak == 3 && storeD.endlessBestStreak == 3)
        precondition(storeD.endlessTotalStars == 8 && storeD.endlessPlayed == 3 && storeD.endlessBestLevel == 3)
        precondition(storeD.nextEndlessNumber == 4)
        storeD.noteEndlessAbandoned()
        precondition(storeD.endlessCurrentStreak == 0 && storeD.endlessBestStreak == 3)
        precondition(storeD.endlessTotalStars == 8)

        // MATCH 4 — stars-NEVER-sold: no retention flow above granted a
        // ladder star. The ladder still holds exactly the 150 from play.
        precondition(progress.totalStars == 150 && progress.unlocked == 50)

        // MARK: - Package B (MATCH 7-12): level kinds, challenge fail
        // and hearts, chests, Artist level curve, streak, settleWin,
        // stuck detection, allowances. totalStars must still be 150
        // after all of it — no new star paths.

        // Level kinds (MATCH 7-8): challenge every 15, Masterpiece at
        // the end of each 10-level set, level 30 both.
        precondition(PaintLevelGenerator.kind(for: 14) == .challenge)
        precondition(PaintLevelGenerator.kind(for: 29) == .challengeMasterpiece)
        precondition(PaintLevelGenerator.kind(for: 44) == .challenge)
        precondition(PaintLevelGenerator.kind(for: 9) == .masterpiece)
        precondition(PaintLevelGenerator.kind(for: 19) == .masterpiece)
        precondition(PaintLevelGenerator.kind(for: 39) == .masterpiece)
        precondition(PaintLevelGenerator.kind(for: 49) == .masterpiece)
        precondition(PaintLevelGenerator.kind(for: 0) == .normal)
        precondition(PaintLevelGenerator.kind(for: 29).isChallenge
                     && PaintLevelGenerator.kind(for: 29).isMasterpiece)
        precondition(PaintLevelGenerator.gallerySet(for: 29) == 2)
        precondition(PaintLevelGenerator.gallerySet(for: 9) == 0)
        precondition(engine(14).isChallenge && !engine(14).isMasterpiece)
        precondition(engine(29).isChallenge && engine(29).isMasterpiece)
        precondition(engine(9).isMasterpiece && !engine(9).isChallenge)
        precondition(!engine(0).isChallenge && !engine(0).isMasterpiece)
        // Daily/endless runs are never special kinds, even when their
        // pseudo-index would be one on the ladder (endless uses 49).
        let endlessKindCheck = retentionEngine(mode: .endless(number: 1))
        precondition(!endlessKindCheck.isChallenge && !endlessKindCheck.isMasterpiece)
        let dailyKindCheck = retentionEngine(mode: .daily(date: dec8))
        precondition(!dailyKindCheck.isChallenge && !dailyKindCheck.isMasterpiece)
        // +2 pours are disabled on challenge levels (MATCH 7).
        precondition(!engine(14).addPours(2))

        // MATCH 7 — challenge fail: level 15 (pour limit 6) fails on the
        // 6th pour without a win; input locks; restart clears it.
        let challenge = engine(14)
        precondition(challenge.pourLimit == 6)
        let wrong14 = challenge.level.supplyColors.first { $0 != challenge.level.target[0] }!
        for _ in 0..<challenge.pourLimit {
            challenge.tapSupply(challenge.level.supplyColors.firstIndex(of: wrong14)!)
        }
        precondition(challenge.challengeFailed && !challenge.won)
        precondition(challenge.canvasUnitCount == canvasCapacity)
        let failedPours = challenge.poursUsed
        challenge.tapSupply(0)
        precondition(challenge.poursUsed == failedPours)
        precondition(!challenge.addPours(2))
        challenge.restart()
        precondition(!challenge.challengeFailed && challenge.canvas.isEmpty && challenge.poursUsed == 0)
        solve(challenge)
        precondition(challenge.won && challenge.lastStars == 3 && !challenge.challengeFailed)
        // Level 45 (pour limit 7 > canvas 6) fails on the canvas-full
        // clause instead.
        let challenge45 = engine(44)
        precondition(challenge45.isChallenge && challenge45.pourLimit == 7)
        let wrong45 = challenge45.level.supplyColors.first { $0 != challenge45.level.target[0] }!
        for _ in 0..<canvasCapacity {
            challenge45.tapSupply(challenge45.level.supplyColors.firstIndex(of: wrong45)!)
        }
        precondition(challenge45.challengeFailed && !challenge45.won)
        challenge45.restart()
        solve(challenge45)
        precondition(challenge45.won && challenge45.lastStars == 3)

        // MATCH 7 — hearts: 3 max, 1 per 30 minutes, ad +1 (capped).
        let storeH = RetentionStore(fileURL: retentionURL())
        let heartNow = Date()
        precondition(storeH.challengeHearts == 3)
        storeH.noteChallengeLoss(asOf: heartNow)
        precondition(storeH.challengeHearts == 2)
        precondition(storeH.minutesUntilNextHeart == 30)
        storeH.refillHearts(asOf: heartNow.addingTimeInterval(29 * 60))
        precondition(storeH.challengeHearts == 2)
        storeH.refillHearts(asOf: heartNow.addingTimeInterval(30 * 60))
        precondition(storeH.challengeHearts == 3)
        precondition(storeH.minutesUntilNextHeart == nil)
        storeH.noteChallengeLoss(asOf: heartNow)
        storeH.noteChallengeLoss(asOf: heartNow)
        precondition(storeH.challengeHearts == 1)
        storeH.refillHearts(asOf: heartNow.addingTimeInterval(61 * 60))
        precondition(storeH.challengeHearts == 3)
        storeH.noteChallengeLoss(asOf: heartNow)
        precondition(storeH.grantChallengeHeart() == 3)
        precondition(storeH.grantChallengeHeart() == 3)

        // MATCH 9 — Artist level curve: cumulative XP 50*L*(L-1).
        precondition(CoinRules.cumulativeXP(forLevel: 1) == 0)
        precondition(CoinRules.cumulativeXP(forLevel: 2) == 100)
        precondition(CoinRules.cumulativeXP(forLevel: 3) == 300)
        precondition(CoinRules.cumulativeXP(forLevel: 4) == 600)
        precondition(CoinRules.cumulativeXP(forLevel: 5) == 1000)
        precondition(CoinRules.artistLevel(forXP: 0) == 1)
        precondition(CoinRules.artistLevel(forXP: 99) == 1)
        precondition(CoinRules.artistLevel(forXP: 100) == 2)
        precondition(CoinRules.artistLevel(forXP: 299) == 2)
        precondition(CoinRules.artistLevel(forXP: 300) == 3)
        precondition(CoinRules.artistLevel(forXP: 600) == 4)
        precondition(CoinRules.xpIntoLevel(forXP: 150) == 50)
        precondition(CoinRules.xpForNextLevel(forXP: 150) == 150)
        // Level-up rewards, paid once: 4 x 3-star wins = 100 XP -> L2.
        let storeL = RetentionStore(fileURL: retentionURL())
        for _ in 0..<4 { _ = storeL.recordLadderWin(stars: 3) }
        precondition(storeL.artistXP == 100 && storeL.artistLevel == 2)
        precondition(storeL.collectArtistLevelUps() == ["Artist Level 2! +40 coins"])
        precondition(storeL.coins == 120)
        precondition(storeL.collectArtistLevelUps().isEmpty)
        // Every 5th level also grants the first unowned cosmetic:
        // 40 x 3-star wins = 1000 XP -> L5, grants Vintage Glass.
        let storeM = RetentionStore(fileURL: retentionURL())
        for _ in 0..<40 { _ = storeM.recordLadderWin(stars: 3) }
        precondition(storeM.artistXP == 1000 && storeM.artistLevel == 5)
        let ups5 = storeM.collectArtistLevelUps()
        precondition(ups5.count == 4)
        precondition(ups5[3].contains("Vintage Glass"))
        precondition(storeM.isOwned(Cosmetics.cosmetic(id: "tube-vintage")!))
        precondition(storeM.coins == 1020)
        precondition(storeM.collectArtistLevelUps().isEmpty)

        // MATCH 10 — win streak, best pours, and the single settlement
        // entry point. Streak = consecutive wins since the last
        // challenge loss; only a challenge loss resets it.
        let storeS = RetentionStore(fileURL: retentionURL())
        var settled = storeS.settleWin(mode: .ladder(index: 0), stars: 3, poursUsed: 3)
        precondition(settled.coins == 20 && settled.lines == ["+20 coins"])
        precondition(storeS.winStreak == 1 && storeS.totalWins == 1 && storeS.bestWinStreak == 1)
        precondition(storeS.bestPours(for: 0) == 3)
        settled = storeS.settleWin(mode: .ladder(index: 1), stars: 3, poursUsed: 4)
        precondition(settled.coins == 20 && settled.lines.contains("🏆 2-win streak"))
        precondition(storeS.winStreak == 2 && storeS.bestWinStreak == 2 && storeS.bestPours(for: 1) == 4)
        settled = storeS.settleWin(mode: .ladder(index: 1), stars: 3, poursUsed: 3)
        precondition(settled.coins == 20 && storeS.bestPours(for: 1) == 3)
        precondition(storeS.winStreak == 3 && storeS.totalWins == 3)
        storeS.noteChallengeLoss()
        precondition(storeS.winStreak == 0 && storeS.bestWinStreak == 3 && storeS.challengeHearts == 2)
        // Challenge chest, once per level (MATCH 7): 20 win + 50 chest.
        let storeC2 = RetentionStore(fileURL: retentionURL())
        var chest = storeC2.settleWin(mode: .ladder(index: 14), stars: 3, poursUsed: 4)
        precondition(chest.coins == 70)
        precondition(chest.lines.contains("Challenge chest! +50 coins + Vintage Glass"))
        precondition(storeC2.isOwned(Cosmetics.cosmetic(id: "tube-vintage")!))
        chest = storeC2.settleWin(mode: .ladder(index: 14), stars: 3, poursUsed: 4)
        precondition(chest.coins == 20 && !chest.lines.joined(separator: " ").contains("chest"))
        // Masterpiece chest, once per level (MATCH 8): 20 win + 75 chest
        // + 25 3-star bonus. Winning the finale alone does NOT complete
        // the Gallery set (Dec 10 color lane semantics): the set
        // completes only when all ten of its levels have been won, so
        // "Gallery Set 1 complete!" can never sit next to "Gallery 1/50".
        let storeM2 = RetentionStore(fileURL: retentionURL())
        var mChest = storeM2.settleWin(mode: .ladder(index: 9), stars: 3, poursUsed: 4)
        precondition(mChest.coins == 120)
        precondition(mChest.lines.contains("Masterpiece chest! +75 coins + Vintage Glass · +25 3-star bonus"))
        precondition(!storeM2.isGallerySetComplete(0))
        precondition(!mChest.lines.joined(separator: " ").contains("Gallery Set"))
        mChest = storeM2.settleWin(mode: .ladder(index: 9), stars: 3, poursUsed: 4)
        precondition(mChest.coins == 20 && !mChest.lines.joined(separator: " ").contains("chest"))
        // Winning the other nine levels completes set 1 on the last one.
        var setLines: [String] = []
        for index in 0..<9 {
            setLines = storeM2.settleWin(mode: .ladder(index: index), stars: 3, poursUsed: 4).lines
        }
        precondition(storeM2.isGallerySetComplete(0))
        precondition(setLines.contains("Gallery Set 1 complete!"))
        // Level 30 is both: challenge chest only; no Gallery set claim
        // from the finale alone.
        let storeL30 = RetentionStore(fileURL: retentionURL())
        let l30 = storeL30.settleWin(mode: .ladder(index: 29), stars: 3, poursUsed: 4)
        precondition(l30.coins == 70)
        precondition(l30.lines.contains("Challenge chest! +50 coins + Vintage Glass"))
        precondition(!l30.lines.joined(separator: " ").contains("Masterpiece chest"))
        precondition(!storeL30.isGallerySetComplete(2))
        // Daily alreadyDone through settleWin pays 0 and says so.
        let storeD2 = RetentionStore(fileURL: retentionURL())
        var dSettled = storeD2.settleWin(mode: .daily(date: utcDate("2026-12-10")), stars: 3, poursUsed: 3)
        precondition(dSettled.coins == 40 && !dSettled.lines.isEmpty)
        precondition(storeD2.winStreak == 1)
        dSettled = storeD2.settleWin(mode: .daily(date: utcDate("2026-12-10")), stars: 3, poursUsed: 3)
        precondition(dSettled.coins == 0 && dSettled.lines == ["Already claimed today — no coins this time."])
        precondition(storeD2.winStreak == 1)
        // Endless through settleWin.
        let storeE = RetentionStore(fileURL: retentionURL())
        let eSettled = storeE.settleWin(mode: .endless(number: 1), stars: 2, poursUsed: 6)
        precondition(eSettled.coins == 15 && eSettled.lines.contains("+15 coins · endless streak 1"))
        precondition(storeE.endlessCurrentStreak == 1 && storeE.winStreak == 1)

        // MATCH 11 — stuck detection: wrong band buried under later
        // bands; a full wrong canvas stays stuck (wrong-band message
        // takes precedence); a correct prefix is not stuck; empty is not.
        let stuckE = engine(0)
        precondition(stuckE.stuckReason == nil)
        let sWrong = stuckE.level.supplyColors.first { $0 != stuckE.level.target[0] }!
        stuckE.tapSupply(stuckE.level.supplyColors.firstIndex(of: sWrong)!)
        precondition(stuckE.stuckReason == "This layer differs from the target. Undo or keep exploring.")
        stuckE.undo()
        precondition(stuckE.stuckReason == nil)
        stuckE.tapSupply(stuckE.level.supplyColors.firstIndex(of: stuckE.level.target[0])!)
        precondition(stuckE.stuckReason == nil)
        let sWrong2 = stuckE.level.supplyColors.first { $0 != stuckE.level.target[1] }!
        stuckE.tapSupply(stuckE.level.supplyColors.firstIndex(of: sWrong2)!)
        precondition(stuckE.stuckReason == "This layer differs from the target. Undo or keep exploring.")
        for _ in 0..<(canvasCapacity - 2) {
            stuckE.tapSupply(stuckE.level.supplyColors.firstIndex(of: sWrong2)!)
        }
        precondition(stuckE.canvasUnitCount == canvasCapacity)
        precondition(stuckE.stuckReason == "This layer differs from the target. Undo or keep exploring.")

        // MATCH 12 — per-attempt booster allowances: 2 hints, 1 +2;
        // refill +1 each; restart resets; undo stays free and unlimited.
        let allow = engine(0)
        allow.restart()
        precondition(allow.hintsRemaining == 2 && allow.extraPoursRemaining == 1)
        precondition(allow.useHintAllowance() && allow.hintsRemaining == 1)
        precondition(allow.useHintAllowance() && allow.hintsRemaining == 0)
        precondition(!allow.useHintAllowance() && allow.hintsRemaining == 0)
        allow.refillHintAllowance()
        precondition(allow.hintsRemaining == 1)
        precondition(allow.useExtraPoursAllowance() && allow.extraPoursRemaining == 0)
        precondition(!allow.useExtraPoursAllowance())
        allow.refillExtraPoursAllowance()
        precondition(allow.extraPoursRemaining == 1)
        precondition(!allow.canUndo)
        allow.tapSupply(allow.level.supplyColors.firstIndex(of: allow.level.target[0])!)
        precondition(allow.canUndo)
        allow.undo()
        precondition(allow.canvas.isEmpty && allow.poursUsed == 0)
        allow.restart()
        precondition(allow.hintsRemaining == 2 && allow.extraPoursRemaining == 1)

        // MARK: - V2 pour visuals (§5.1, §4.4, §2.2-2.3, §6.2-6.4)
        // Pour-transaction math: emission/arrival and conservation —
        // source + destination + in-flight always equals the total.
        precondition(abs(PourProgress.emitted(at: 0.22)) < 0.001)
        precondition(abs(PourProgress.emitted(at: 0.62) - 1) < 0.001)
        precondition(abs(PourProgress.arrived(at: 0.30)) < 0.001)
        precondition(abs(PourProgress.arrived(at: 0.70) - 1) < 0.001)
        for t in [0.0, 0.22, 0.30, 0.45, 0.62, 0.70, 0.88] {
            let e = PourProgress.emitted(at: t)
            let a = PourProgress.arrived(at: t)
            let inFlight = PourProgress.inFlight(amount: 1, at: t)
            precondition(abs(inFlight - (e - a)) < 0.001)
            precondition(abs((1 - e) + a + inFlight - 1) < 0.001)
        }
        // Stream geometry (§4.4), in scene coords (y-up): nozzle
        // (376,341), closed end (462,371), surface (352,212), rim y=320.
        // Fixed fixtures for the Bézier math, NOT the live pour
        // geometry — the live nozzle/closed end are pinned by the
        // layout checks below (the old hardcoded closed end (462,371)
        // is not the live one anymore).
        let streamP0 = CGPoint(x: 376, y: 341)
        let streamP3 = CGPoint(x: 352, y: 212)
        let streamDir = CGVector(dx: streamP0.x - 462, dy: streamP0.y - 371)
        let (streamC1, streamC2) = PourStreamGeometry.controlPoints(
            from: streamP0, nozzleDirection: streamDir, to: streamP3, unit: 1)
        precondition(PourStreamGeometry.point(p0: streamP0, p1: streamC1, p2: streamC2, p3: streamP3, at: 0) == streamP0)
        precondition(PourStreamGeometry.point(p0: streamP0, p1: streamC1, p2: streamC2, p3: streamP3, at: 1) == streamP3)
        // Ribbon concept stream: 26 DU at the mouth thinning to 20 DU
        // on a shallow curve (20 + 6·(1−u)^1.2), wobble ±9% of the
        // local width, clamped 18–27 (was a 34→10 DU cone from a
        // hue-core filter that double-counted the concept's gloss).
        for u in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let w = PourStreamGeometry.width(at: u, time: 0.5)
            precondition(w >= 18 && w <= 27)
        }
        if let crossX = PourStreamGeometry.crossingX(
            p0: streamP0, p1: streamC1, p2: streamC2, p3: streamP3, atY: 320) {
            // Rim crossing must clear the glass by the stream's full max
            // width (27 DU now, was 34): fixture crossX ≈ 360.9.
            precondition(crossX > 222 + 27 && crossX < 398 - 27)
        } else {
            preconditionFailure("Stream never crosses the rim plane")
        }
        precondition(PourStreamGeometry.outlinePath(p0: streamP0, p1: streamC1, p2: streamC2, p3: streamP3, head: 1, tail: 0, time: 0, unit: 1) != nil)
        precondition(PourStreamGeometry.outlinePath(p0: streamP0, p1: streamC1, p2: streamC2, p3: streamP3, head: 0.5, tail: 0, time: 0, unit: 1) != nil)
        precondition(PourStreamGeometry.outlinePath(p0: streamP0, p1: streamC1, p2: streamC2, p3: streamP3, head: 0, tail: 0, time: 0, unit: 1) == nil)
        // Measured layout (§2.2-2.3, A1.1/A1.2): iPhone SE play area
        // after the 110pt side panel is 557 × 375 pt. The stage is
        // fluid (scale = height / 450, stageWidth = width / scale), so
        // there is no letterbox: the beaker is 0.33 × stageWidth wide
        // and 248 DU tall, and the rack right-anchors clear of it.
        let seLayout = PourLayout.make(for: CGSize(width: 557, height: 375))
        precondition(seLayout.scale > 0.83 && seLayout.scale < 0.84)
        precondition(seLayout.rackTileHitWidth(count: 5) >= 44)
        precondition(seLayout.rackTileHitWidth(count: 6) >= 44)
        let grid5 = seLayout.rackGrid(count: 5)
        precondition(grid5.cols == 3 && grid5.rows == 2 && grid5.tiles.count == 5)
        let grid6 = seLayout.rackGrid(count: 6)
        precondition(grid6.cols == 3 && grid6.rows == 2 && grid6.tiles.count == 6)
        let grid8 = seLayout.rackGrid(count: 8)
        precondition(grid8.cols == 4 && grid8.rows == 2 && grid8.tiles.count == 8)
        // Visual rebuild: smaller, left-shifted beaker + rack clearance
        // (§4.2, A1.2; Codex+Claude coordinated geometry, Dec 10). The
        // beaker is 0.33 × stageWidth DU wide and 248 DU tall (was
        // 0.40 × 300), and the 7-8-source rack clears the beaker's
        // right edge (0.64 × stageWidth) by 5+ DU — the check pins the
        // old 0.70 threshold, which the rack still clears by ~6 DU.
        // (The fill-model checks live in the scene regression:
        // BatchOneAssets imports UIKit, so it cannot compile in the
        // macOS swiftc step.)
        precondition(abs(seLayout.beakerRect.width / seLayout.scale - 0.33 * seLayout.stageWidth) < 0.01)
        precondition(abs(seLayout.beakerRect.height / seLayout.scale - 248) < 0.01)
        precondition((grid8.tiles.map(\.minX).min() ?? 0) >= 0.70 * seLayout.stageWidth + 5)
        // Beaker inside the stage; nozzle clears the header band
        // (scene y-up: the header is the top 58pt).
        precondition(seLayout.beakerRect.minX >= 0 && seLayout.beakerRect.maxX <= 557)
        // Coordinated geometry (Dec 10): the nozzle now sits 13 DU
        // above the LOWERED rim (design y90, rim y103) so the fall
        // reaches ~30% of image height at the 3-band state. It must
        // stay below the header band (design y58 — the Level pill's
        // bottom is y51) and above the rim (design y103).
        // Design y = 450 − sceneY / scale.
        let nozzleDesignY = 450 - seLayout.nozzleCenter.y / seLayout.scale
        precondition(nozzleDesignY > 58 && nozzleDesignY < 103)
        // Visible bottle (Dec 10): `closedEndCenter` is the sprite's
        // far edge — the lip anchor sits at 0.884 of the art height,
        // so the sprite extends 0.884 × tiltedSize along the axis
        // from the mouth. What the layout must guarantee: the VISIBLE
        // base stays inside the stage and clear of the rack (top DU
        // y156), and the VISIBLE top corner stays inside the stage
        // top and in the empty header gap (Level pill right edge
        // ~x390 design, gear left edge ~x603, SE capture) — clear of
        // both. The computed top corner is the opaque-bbox corner;
        // the art's rounded shoulder sits a few DU lower, so the
        // ~1.8pt scene margin is conservative.
        let visBase = seLayout.visibleBottleBaseCenter
        precondition(visBase.x > 0 && visBase.x < 557)
        precondition(visBase.y > 0 && visBase.y < 375)
        precondition(visBase.y > (450 - 156) * seLayout.scale)
        let visTop = seLayout.visibleBottleTopCorner
        precondition(visTop.y > 0 && visTop.y < 375)
        let visTopDesignX = visTop.x / seLayout.scale
        precondition(visTopDesignX > 390 && visTopDesignX < 603)
        // Blend fixtures (§6.3): recipes, solver, conservation, undo.
        precondition(BlendRecipes.match(for: [Ingredient(5, 1), Ingredient(2, 1)])?.outputColorID == 3)
        precondition(BlendRecipes.match(for: [Ingredient(5, 2), Ingredient(2, 2)])?.outputUnits == 4)
        precondition(BlendRecipes.match(for: [Ingredient(5, 1), Ingredient(0, 1)]) == nil)
        // pp_blend_tutorial: 2 transfers + 1 swirl = 3 actions.
        var tutorial = BlendPuzzle(fixture: BlendFixtures.blendTutorial)
        precondition(tutorial.pourSupply(0, dose: 1, toCup: false))
        precondition(tutorial.pourSupply(1, dose: 1, toCup: false))
        precondition(tutorial.state.heldUnits == tutorial.fixture.totalSupplyUnits)
        precondition(tutorial.swirlCanvas() == .blended(colorID: 3, units: 2))
        precondition(tutorial.won && tutorial.state.actions == 3)
        precondition(BlendSolver.minimumActions(for: BlendFixtures.blendTutorial) == 3)
        // Undo restores the exact pre-swirl state, then the fresh state.
        precondition(tutorial.undo())
        precondition(tutorial.state.canvas.isEmpty && tutorial.state.canvasMixture.count == 2)
        precondition(tutorial.undo() && tutorial.undo())
        precondition(tutorial.state.canvas.isEmpty && tutorial.state.supplies == tutorial.fixture.supplies)
        // Unsupported mix: Custom blend preview, free undo, never a win.
        var custom = BlendPuzzle(fixture: BlendFixtures.blendTutorial)
        precondition(custom.pourSupply(0, dose: 1, toCup: false))
        precondition(custom.swirlCanvas() == .custom(units: 1))
        precondition(!custom.won)
        precondition(custom.undo())
        precondition(custom.state.canvasMixture.count == 1)
        // pp_inventory_advanced: the par-9 route replays exactly.
        var inv = BlendPuzzle(fixture: BlendFixtures.inventoryAdvanced)
        precondition(inv.pourSupply(0, dose: 2, toCup: true)) // cyan
        precondition(inv.pourSupply(1, dose: 2, toCup: true)) // yellow
        precondition(inv.state.heldUnits == inv.fixture.totalSupplyUnits)
        precondition(inv.swirlCup() == .blended(colorID: 3, units: 4))
        precondition(inv.pourCupToCanvas(dose: 2))
        precondition(inv.pourSupply(1, dose: 1, toCup: false)) // yellow
        precondition(inv.pourSupply(0, dose: 1, toCup: false)) // cyan
        precondition(inv.pourSupply(2, dose: 1, toCup: false)) // violet
        precondition(inv.pourSupply(3, dose: 1, toCup: false)) // red
        precondition(inv.pourCupToCanvas(dose: 2))
        precondition(inv.won && inv.state.actions == 9)
        precondition(BlendSolver.minimumActions(for: BlendFixtures.inventoryAdvanced) == 9)
        // The 12-action alternative (two small blends) also wins.
        var alt = BlendPuzzle(fixture: BlendFixtures.inventoryAdvanced)
        precondition(alt.pourSupply(0, dose: 1, toCup: true))
        precondition(alt.pourSupply(1, dose: 1, toCup: true))
        precondition(alt.swirlCup() == .blended(colorID: 3, units: 2))
        precondition(alt.pourCupToCanvas(dose: 2))
        precondition(alt.pourSupply(1, dose: 1, toCup: false))
        precondition(alt.pourSupply(0, dose: 1, toCup: false))
        precondition(alt.pourSupply(2, dose: 1, toCup: false))
        precondition(alt.pourSupply(3, dose: 1, toCup: false))
        precondition(alt.pourSupply(0, dose: 1, toCup: true))
        precondition(alt.pourSupply(1, dose: 1, toCup: true))
        precondition(alt.swirlCup() == .blended(colorID: 3, units: 2))
        precondition(alt.pourCupToCanvas(dose: 2))
        precondition(alt.won && alt.state.actions == 12)
        // pp_density_12: 12-unit target, 8 sources, direct pours win.
        var dense = BlendPuzzle(fixture: BlendFixtures.density12)
        for colorID in BlendFixtures.density12.target {
            let index = BlendFixtures.density12.supplies.firstIndex { $0.colorID == colorID }!
            precondition(dense.pourSupply(index, dose: 1, toCup: false))
        }
        precondition(dense.won && dense.state.actions == 12)
        precondition(BlendSolver.minimumActions(for: BlendFixtures.density12) == 12)
        precondition(dense.state.heldUnits == dense.fixture.totalSupplyUnits)
        // Palette rank (§6.4): milestones 0/5/15/30/50.
        precondition(PaletteRank.title(forCompleted: 0) == "Apprentice")
        precondition(PaletteRank.title(forCompleted: 4) == "Apprentice")
        precondition(PaletteRank.title(forCompleted: 5) == "Colorist")
        precondition(PaletteRank.title(forCompleted: 15) == "Artist")
        precondition(PaletteRank.title(forCompleted: 30) == "Studio Artist")
        precondition(PaletteRank.title(forCompleted: 50) == "Master Painter")
        precondition(PaletteRank.line(forCompleted: 0) == "Apprentice · 5 to next")
        precondition(PaletteRank.line(forCompleted: 3) == "Apprentice · 2 to next")
        precondition(PaletteRank.line(forCompleted: 50) == "Master Painter · complete")
        // Color symbols: one distinct shape per color (§4.2).
        precondition(Set(Palette.all.map(\.symbol)).count == Palette.all.count)
        precondition(Palette.symbol(id: 3) == "◆")
        // Presentation counts (§5.1): an in-flight pour is not counted
        // until it lands.
        let disp = engine(0)
        disp.tapSupply(disp.level.supplyColors.firstIndex(of: disp.level.target[0])!)
        precondition(disp.pourInFlight && disp.displayedBands == 0 && disp.displayedPours == 0)
        disp.setPourInFlight(false)
        precondition(disp.displayedBands == 1 && disp.displayedPours == 1)
        disp.restart()

        // V3 §4 — history-only strip: committed actions only, never
        // the recipe. A wrong pour counts as a move but does not
        // increase correct-prefix progress; undo restores the record.
        let freshHistory = PourHistory(committed: [], target: [3, 3, 3, 4, 4, 4], pours: 0)
        precondition(freshHistory.slots == [nil, nil, nil, nil, nil, nil])
        precondition(freshHistory.bandsMatched == 0)
        precondition(freshHistory.status == "0/6 bands matched · 0 pours · Par 6 · 6 left")
        let threeHistory = PourHistory(committed: [3, 3, 3], target: [3, 3, 3, 4, 4, 4], pours: 3)
        precondition(threeHistory.slots == [3, 3, 3, nil, nil, nil])
        precondition(threeHistory.bandsMatched == 3)
        precondition(threeHistory.status == "3/6 bands matched · 3 pours · Par 6 · 3 left")
        let wrongHistory = PourHistory(committed: [3, 4], target: [3, 3, 3, 4, 4, 4], pours: 2)
        precondition(wrongHistory.bandsMatched == 1)
        precondition(wrongHistory.status == "1/6 bands matched · 2 pours · Par 6 · 4 left")
        precondition(wrongHistory.slots == [3, 4, nil, nil, nil, nil])
        let undoneHistory = PourHistory(committed: [3], target: [3, 3, 3, 4, 4, 4], pours: 1)
        precondition(undoneHistory.bandsMatched == 1)
        precondition(undoneHistory.status == "1/6 bands matched · 1 pour · Par 6 · 5 left")
        let movesHistory = PourHistory(title: "YOUR MOVES", committed: [3, 3],
                                       target: [3, 3], pours: 3)
        precondition(movesHistory.title == "YOUR MOVES")

        // V3 §4 — solver-route invariance: different valid routes to the
        // same committed state must not change the default UI. The cup
        // is an unordered bag, so the state key is canonical, and the
        // history derived from the same state is identical.
        var routeA = BlendPuzzle(fixture: BlendFixtures.inventoryAdvanced)
        precondition(routeA.pourSupply(0, dose: 2, toCup: true))
        precondition(routeA.pourSupply(1, dose: 2, toCup: true))
        var routeB = BlendPuzzle(fixture: BlendFixtures.inventoryAdvanced)
        precondition(routeB.pourSupply(1, dose: 2, toCup: true))
        precondition(routeB.pourSupply(0, dose: 2, toCup: true))
        precondition(routeA.state.key() == routeB.state.key())
        let histA = PourHistory(committed: routeA.state.canvas.expanded,
                                target: routeA.fixture.target, pours: routeA.state.actions)
        let histB = PourHistory(committed: routeB.state.canvas.expanded,
                                target: routeB.fixture.target, pours: routeB.state.actions)
        precondition(histA == histB)
        // The solver is pure: enumerating successors never mutates the
        // puzzle it was given.
        var probe = BlendPuzzle(fixture: BlendFixtures.inventoryAdvanced)
        precondition(probe.pourSupply(0, dose: 2, toCup: true))
        let probeKey = probe.state.key()
        precondition(!BlendSolver.successors(of: probe).isEmpty)
        precondition(probe.state.key() == probeKey)

        // V3 §2 — first-time lessons advance only on committed model
        // events, in an isolated suite so lesson state cannot leak.
        let lessonSuite = "pourpaint.regression.lessons.\(UUID().uuidString)"
        let lessonDefaults = UserDefaults(suiteName: lessonSuite)!
        defer { lessonDefaults.removePersistentDomain(forName: lessonSuite) }
        let lessonProgress = ProgressStore(defaults: lessonDefaults)
        func lessonEngine() -> PaintEngine {
            let e = PaintEngine(levelIndex: 0, defaults: lessonDefaults,
                                progress: lessonProgress,
                                lessons: LessonStore(defaults: lessonDefaults))
            e.onEvent = { [weak e] event in
                e?.setBusy(false)
                if case .levelWon = event { e?.celebrationFinished() }
            }
            return e
        }
        let le = lessonEngine()
        precondition(le.activeLessonID == "layer-first")
        precondition(le.activeLessonText == "Build the picture from the bottom up.")
        // A wrong first pour completes layer-first and teaches recovery.
        let leWrong = le.level.supplyColors.first { $0 != le.level.target[0] }!
        le.tapSupply(le.level.supplyColors.firstIndex(of: leWrong)!)
        precondition(le.activeLessonID == "order-undo")
        precondition(le.activeLessonText == "Layers stay in the order you pour them. Undo your last move if needed.")
        // Undo completes the recovery lesson.
        le.undo()
        precondition(le.activeLessonID == nil)
        // The next correct pour teaches layer order; a fresh engine
        // never re-shows a completed lesson.
        le.tapSupply(le.level.supplyColors.firstIndex(of: le.level.target[0])!)
        precondition(le.activeLessonID == "layer-order")
        precondition(le.activeLessonText == "Each pour becomes a layer. Order matters.")
        let le2 = lessonEngine()
        precondition(le2.activeLessonID == nil)

        // MARK: - Package C (MATCH 13-17 + starter-grant pricing)
        // Starter grant: 3 free hints, 2 free +2; then 15 / 20 coins.
        // The grant gates price only — allowances still gate frequency.
        precondition(CoinRules.freeHintGrant == 3 && CoinRules.freeExtraPoursGrant == 2)
        precondition(CoinRules.hintCost == 15 && CoinRules.extraPoursCost == 20)
        let storeGURL = retentionURL()
        let storeG = RetentionStore(fileURL: storeGURL)
        precondition(storeG.freeHintsRemaining == 3 && storeG.freeExtraPoursRemaining == 2)
        precondition(storeG.coins == 0)
        precondition(storeG.useFreeHint() && storeG.freeHintsRemaining == 2 && storeG.coins == 0)
        precondition(storeG.useFreeHint() && storeG.useFreeHint() && storeG.freeHintsRemaining == 0)
        precondition(!storeG.useFreeHint() && storeG.freeHintsRemaining == 0)
        precondition(storeG.useFreeExtraPours() && storeG.useFreeExtraPours()
                     && storeG.freeExtraPoursRemaining == 0 && storeG.coins == 0)
        precondition(!storeG.useFreeExtraPours())
        // The grant persists across a restart (same file, fresh store).
        let storeGReloaded = RetentionStore(fileURL: storeGURL)
        precondition(storeGReloaded.freeHintsRemaining == 0 && storeGReloaded.freeExtraPoursRemaining == 0)
        // A failed reveal refunds the grant instead of eating it.
        storeGReloaded.refundFreeHint()
        precondition(storeGReloaded.freeHintsRemaining == 1)
        storeGReloaded.refundFreeExtraPours()
        precondition(storeGReloaded.freeExtraPoursRemaining == 1)

        // Weekly race (MATCH 13): Monday-start week keys, new/improved
        // stars only, milestone chests once per week, rollover archives.
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        precondition(WeeklyRace.weekKey(for: utcDate("2026-12-07"), calendar: utcCalendar) == "2026-12-07")
        precondition(WeeklyRace.weekKey(for: utcDate("2026-12-09"), calendar: utcCalendar) == "2026-12-07")
        precondition(WeeklyRace.weekKey(for: utcDate("2026-12-06"), calendar: utcCalendar) == "2026-11-30")
        precondition(WeeklyRace.displayWeek(for: "2026-12-07") == "Week of Dec 7")
        precondition(WeeklyRace.starsToGo(milestone: 0, weeklyStars: 10) == 5)
        let storeW = RetentionStore(fileURL: retentionURL())
        _ = storeW.settleWin(mode: .ladder(index: 0), stars: 3, poursUsed: 3)
        precondition(storeW.weeklyStars == 3)
        _ = storeW.settleWin(mode: .ladder(index: 0), stars: 3, poursUsed: 3) // replay: same stars
        precondition(storeW.weeklyStars == 3)
        _ = storeW.settleWin(mode: .ladder(index: 1), stars: 2, poursUsed: 4)
        precondition(storeW.weeklyStars == 5)
        _ = storeW.settleWin(mode: .ladder(index: 1), stars: 3, poursUsed: 3) // improved 2 -> 3
        precondition(storeW.weeklyStars == 6)
        for i in 2...5 { _ = storeW.settleWin(mode: .ladder(index: i), stars: 3, poursUsed: 3) }
        precondition(storeW.weeklyStars == 18)
        precondition(storeW.claimWeeklyChest(milestone: 0) == 25)
        precondition(storeW.claimWeeklyChest(milestone: 0) == nil)
        precondition(storeW.claimWeeklyChest(milestone: 1) == nil)
        // Rollover two weeks out archives this week and resets.
        storeW.rolloverWeeklyRace(asOf: Date().addingTimeInterval(14 * 24 * 3600))
        precondition(storeW.weeklyStars == 0 && storeW.weeklyHistory.values.contains(18))
        precondition(storeW.claimWeeklyChest(milestone: 0) == nil)

        // Pigment Codex (MATCH 14): found = appears in a completed
        // artwork; first artwork recorded, replays keep the first.
        let storeXURL = retentionURL()
        let storeX = RetentionStore(fileURL: storeXURL)
        let level0Target = PaintLevelGenerator.generate(index: 0).target
        _ = storeX.settleWin(mode: .ladder(index: 0), stars: 3, poursUsed: 3)
        precondition(storeX.codexFoundCount == Set(level0Target).count)
        for color in level0Target {
            precondition(storeX.codexFirstFound(for: color) == "Level 1")
        }
        _ = storeX.settleWin(mode: .ladder(index: 0), stars: 3, poursUsed: 3)
        precondition(storeX.codexFirstFound(for: level0Target[0]) == "Level 1")
        let dailyTarget = PaintLevelGenerator.generateDaily(date: utcDate("2026-12-10")).target
        _ = storeX.settleWin(mode: .daily(date: utcDate("2026-12-10")), stars: 3, poursUsed: 3)
        // First-found is first-artwork-only: colors the daily shares
        // with Level 1 still say "Level 1"; only the daily's NEW colors
        // are first found as a Daily Painting. (Two 6-band targets from
        // a 10-color palette must overlap by at least two colors.)
        for color in dailyTarget where !level0Target.contains(color) {
            precondition(storeX.codexFirstFound(for: color)?.hasPrefix("Daily Painting") == true)
        }
        for color in dailyTarget where level0Target.contains(color) {
            precondition(storeX.codexFirstFound(for: color) == "Level 1")
        }
        let storeXReloaded = RetentionStore(fileURL: storeXURL)
        precondition(storeXReloaded.codexFoundCount == storeX.codexFoundCount)

        // A2.5 — the full Codex is completable in real play: the union
        // of all 50 ladder targets covers all 10 palette ids (0–9).
        // Late levels draw from a 10-color pool (config colors = 10 for
        // index >= 40), so Bubblegum (8) and Lagoon (9) can appear; the
        // union check proves they do, not just that they could.
        let allLadderColors = (0..<50).flatMap { PaintLevelGenerator.generate(index: $0).target }
        precondition(Set(allLadderColors) == Set(0..<10))
        precondition(allLadderColors.contains(8) && allLadderColors.contains(9))

        // Themed sets (MATCH 15): Sunset 1-17, Ocean 18-34, Galaxy 35-50.
        precondition(ThemedSet.set(for: 0) == 0 && ThemedSet.set(for: 16) == 0)
        precondition(ThemedSet.set(for: 17) == 1 && ThemedSet.set(for: 33) == 1)
        precondition(ThemedSet.set(for: 34) == 2 && ThemedSet.set(for: 49) == 2)
        precondition(ThemedSet.all.map { $0.name } == ["Sunset", "Ocean", "Galaxy"])
        let sunset = Set(0...16)
        precondition(ThemedSet.isComplete(set: 0, completedLevels: sunset))
        precondition(!ThemedSet.isComplete(set: 0, completedLevels: Set(0...15)))
        precondition(!ThemedSet.isComplete(set: 1, completedLevels: sunset))
        let storeT = RetentionStore(fileURL: retentionURL())
        precondition(storeT.claimThemedSetReward(set: 0, completedLevels: Set(0...15)) == nil)
        let setReward = storeT.claimThemedSetReward(set: 0, completedLevels: sunset)
        precondition(setReward?.coins == 75 && setReward?.cosmetic?.id == "tube-vintage")
        precondition(storeT.claimThemedSetReward(set: 0, completedLevels: sunset) == nil)

        // Achievements (MATCH 16): 12 named, derived conditions, 25
        // coins once each; locked or unknown claims pay nothing.
        precondition(Achievements.catalog.count == 12)
        precondition(Set(Achievements.catalog.map { $0.id }).count == 12)
        precondition(!Achievements.statuses(for: AchievementProgress()).contains { $0.earned })
        let earnedOne = Achievements.statuses(for: AchievementProgress(totalWins: 1))
            .filter { $0.earned }.map { $0.achievement.id }
        precondition(earnedOne == ["first-win"])
        let storeA16 = RetentionStore(fileURL: retentionURL())
        precondition(storeA16.claimAchievement(id: "ten-wins", earned: false) == nil)
        precondition(storeA16.claimAchievement(id: "first-win", earned: true) == 25)
        precondition(storeA16.coins == 25)
        precondition(storeA16.claimAchievement(id: "first-win", earned: true) == nil)
        precondition(storeA16.claimAchievement(id: "no-such-achievement", earned: true) == nil)

        // Shareable daily result card (MATCH 17): date, stars, pours,
        // streak — never the target sequence or solution.
        let share = DailyShareCard.text(date: utcDate("2026-12-09"), stars: 3, pours: 6, streak: 4)
        precondition(share.contains("Dec 9") && share.contains("3 stars")
                     && share.contains("6 pours") && share.contains("4-day streak"))
        precondition(!DailyShareCard.containsSolution(share))
        let dailyLevel = PaintLevelGenerator.generateDaily(date: utcDate("2026-12-09"))
        for color in dailyLevel.target {
            precondition(!share.contains(Palette.color(id: color).name))
        }


        // MARK: - Paint material color gates (Dec 11 material code lane)
        // The r3 reviews measured 50–56% of every band and 45% of the
        // stream as one flat RGB, zero vertical ramp, and noted ZERO
        // of the CI checks asserted any color. These pin the
        // PaintMaterial field itself, sampled on a capture-sized grid
        // (249×20 band, 42×120 stream shaft): S p5→p95 range ≥ 40,
        // V range ≥ 27, modal-RGB share < 5%, median S within 2
        // points of the body (saturation held, not traded for range),
        // stream gates per the concept transect (below). Scene checks
        // assert the rendered textures/art; evidence captures are
        // sampled separately.
        func percentile(_ sorted: [Double], _ q: Double) -> Double {
            sorted[Int(q * Double(sorted.count - 1))]
        }
        for color in Palette.all {
            let body = PaintMaterial.hsv(ofHex: color.hex)
            var sats: [Double] = [], vals: [Double] = []
            var counts: [Int: Int] = [:]
            var reds: [Int] = [], greens: [Int] = [], blues: [Int] = []
            for row in 0..<20 {
                for col in 0..<249 {
                    let hsv = PaintMaterial.bandHSV(
                        body: body,
                        u: (Double(col) + 0.5) / 249,
                        v: (Double(row) + 0.5) / 20)
                    sats.append(hsv.s * 100); vals.append(hsv.v * 100)
                    let rgb = PaintMaterial.rgb255(from: hsv)
                    counts[rgb.r << 16 | rgb.g << 8 | rgb.b, default: 0] += 1
                    reds.append(rgb.r); greens.append(rgb.g); blues.append(rgb.b)
                }
            }
            sats.sort(); vals.sort(); reds.sort(); greens.sort(); blues.sort()
            let n = Double(sats.count)
            precondition(percentile(sats, 0.95) - percentile(sats, 0.05) >= 40,
                         "\(color.name) band S range")
            precondition(percentile(vals, 0.95) - percentile(vals, 0.05) >= 27,
                         "\(color.name) band V range")
            precondition(Double(counts.values.max() ?? 0) / n < 0.05,
                         "\(color.name) band modal share")
            precondition(abs(percentile(sats, 0.5) - body.s * 100) <= 2,
                         "\(color.name) band median S held")
            // Band median stays the pigment (pill ΔE gate anchor).
            let medianRGB = (r: reds[reds.count / 2], g: greens[greens.count / 2],
                             b: blues[blues.count / 2])
            let bodyRGB = (r: Int((color.hex >> 16) & 0xFF),
                           g: Int((color.hex >> 8) & 0xFF),
                           b: Int(color.hex & 0xFF))
            precondition(PaintMaterial.deltaE76(medianRGB, bodyRGB) <= 5,
                         "\(color.name) band median ΔE vs body")
            // Stream shaft: concept-derived gates (see PaintMaterial
            // .streamHSV for the derivation — pale highlight LEFT,
            // saturated darker right, hue span bracketed with a
            // ceiling, neighbour-collision cap).
            let otherHues = Palette.all.filter { $0.id != color.id }
                .map { PaintMaterial.hsv(ofHex: $0.hex).h }
            let stream = PaintMaterial.streamStats(
                body: body, otherHues: otherHues) { u, t in
                PaintMaterial.streamHSV(body: body, u: u, t: t)
            }
            precondition(PaintMaterial.streamGatePasses(stream),
                         "\(color.name) stream concept gates "
                         + "(sRange \(stream.sRange), modal \(stream.modalShare), "
                         + "pale \(stream.paleShare), p05V \(stream.p05Value), "
                         + "medV \(stream.medianValue), hueSpan \(stream.hueSpan), "
                         + "leftPale \(stream.leftPaleShare), "
                         + "rightPale \(stream.rightPaleShare), "
                         + "leftMedV \(stream.leftMedianValue), "
                         + "rightMedV \(stream.rightMedianValue), "
                         + "collision \(stream.neighbourCollisionShare), "
                         + "signedGrad \(stream.signedHueGradient), "
                         + "leftClipped \(stream.leftClippedShare), "
                         + "leftStdDev \(stream.leftValueStdDev), "
                         + "smoothRMS \(stream.secondDifferenceRMS))")
        }
        // Palette re-spacing (Dec 11, Henry approved): every pair of
        // pigments is now ΔE76 ≥ 30 apart (worst pair was
        // Blueberry↔Grape at 12.1; Mint↔Lagoon was 28.8 at identical
        // S/V). Cool-chain neighbours specifically: Lime→Lagoon→
        // Mint→Sky→Blueberry→Grape.
        func bodyRGB(_ color: GameColor) -> (r: Int, g: Int, b: Int) {
            (Int((color.hex >> 16) & 0xFF), Int((color.hex >> 8) & 0xFF),
             Int(color.hex & 0xFF))
        }
        for i in Palette.all.indices {
            for j in Palette.all.indices where j > i {
                precondition(PaintMaterial.deltaE76(bodyRGB(Palette.all[i]),
                                                    bodyRGB(Palette.all[j])) >= 30,
                             "\(Palette.all[i].name)-\(Palette.all[j].name) pair ΔE")
            }
        }
        for (a, b) in [(3, 9), (9, 4), (4, 5), (5, 6), (6, 7)] {
            precondition(PaintMaterial.deltaE76(bodyRGB(Palette.color(id: a)),
                                                bodyRGB(Palette.color(id: b))) >= 33,
                         "cool-chain neighbour ΔE \(a)-\(b)")
        }
        print("PASS: paint material color gates (band/stream S/V range, modal share, median saturation, ΔE)")

        // Gate falsification proof (r3): the concept-derived gate
        // set must PASS an independently-built concept fixture and
        // FAIL hose / flat / dark / rainbow / inside-out profiles,
        // for every pigment, neighbour collisions included. The
        // r2 proof was tautological (conceptStops byte-identical
        // to the shipped stops) and its gates passed a 140°
        // rainbow; both are fixed here.
        func profileStats(body: PaintMaterial.HSV, otherHues: [Double],
                          stops: [(Double, Double, Double)],
                          hueStops: [(Double, Double)],
                          dark: Double = 1.0, mirror: Bool = false,
                          clampValue: Bool = true, celSteps: Bool = false,
                          stepHue: Bool = false, sineHue: Bool = false,
                          tStrobe: Bool = false)
            -> PaintMaterial.StreamStats {
            PaintMaterial.streamStats(body: body, otherHues: otherHues) { u, t in
                var uu = mirror ? 1 - u : u
                // Cel 3-step: quantize the cross profile to three
                // flat bands (r7 Claude D-3 — passed 8/10 pre-r4).
                if celSteps { uu = [0.08, 0.5, 0.92][min(2, Int(uu * 3))] }
                var sScale: Double = stops[stops.count - 1].1
                var vScale: Double = stops[stops.count - 1].2
                for i in 0..<(stops.count - 1)
                where uu >= stops[i].0 && uu <= stops[i + 1].0 {
                    let f: Double = (uu - stops[i].0)
                        / (stops[i + 1].0 - stops[i].0)
                    sScale = stops[i].1 + (stops[i + 1].1 - stops[i].1) * f
                    vScale = stops[i].2 + (stops[i + 1].2 - stops[i].2) * f
                    break
                }
                vScale *= (1.03 - 0.06 * t + 0.015 * sin(t * 9)) * dark
                sScale *= 1 + 0.03 * sin(t * 7 + uu * 3)
                var offset: Double = hueStops[hueStops.count - 1].1
                for i in 0..<(hueStops.count - 1)
                where uu >= hueStops[i].0 && uu <= hueStops[i + 1].0 {
                    let f: Double = (uu - hueStops[i].0)
                        / (hueStops[i + 1].0 - hueStops[i].0)
                    offset = hueStops[i].1
                        + (hueStops[i + 1].1 - hueStops[i].1) * f
                    break
                }
                // Step hue: one hard jump at u=1/3 (r7 Claude —
                // passed 9/10 pre-r4; smoothness gate must bite).
                if stepHue { offset = uu < 1.0 / 3.0 ? -3.0 : 8.5 }
                // Sine detour (r8 N-2): smooth ±6° wiggle that
                // keeps third-medians — monotonicity must bite.
                if sineHue { offset += 6 * sin(3 * Double.pi * uu) }
                // Along-flow strobe (r8 N-3): ±4° hue banding
                // along t — along-flow RMS must bite.
                if tStrobe { offset += 4 * sin(20 * Double.pi * t) }
                var h: Double = body.h
                    + PaintMaterial.hueDriftDirection(bodyHue: body.h) * offset
                h = h.truncatingRemainder(dividingBy: 360)
                if h < 0 { h += 360 }
                // Same gamut behaviour as the shipped field
                // (soft clamp), unless the case under test is
                // precisely the unclamped plateau (r4 D-2).
                let rawV = body.v * vScale
                return PaintMaterial.HSV(
                    h: h, s: min(1, body.s * sScale),
                    v: clampValue
                        ? PaintMaterial.softClippedStreamValue(rawV)
                        : min(1, rawV))
            }
        }
        // Concept fixture — INDEPENDENT of the shipped stops,
        // built from the 2026-12-11 sampled transect (see
        // streamHSV): per-u medians normalized to the concept
        // body (medS/97, medV/94) give sScale ≈0.74 left rim →
        // 1.0 right, vScale ≈1.03 left → 0.84 right rim.
        // Documented adjustments: (1) the highlight core dips
        // to 0.42 at u≈0.11 — the sampled S p05 is 38.4
        // (≈0.40× body), and median-only stops erase the
        // within-transect spread the S-range gate measures
        // (they cap S range at ~34 for every pigment), and the
        // u=0 saturation stop dips to 0.55 so the pale rim's
        // toward-neighbour hue offset stays unsaturated;
        // (2) value stops carry ~+0.05 lift so V84 bodies
        // (Lime/Lagoon) clear the absolute median-V ≥85 floor
        // derived from the concept's V94 body, and the right
        // rim darkens to 0.78 (concept right medV 79 ≈ 0.84×
        // its V94 body; the soft clamp compresses the left
        // peak, so contrast is recovered on the right);
        // (3) hue runs in the concept's measured direction
        // (r7 Claude re-sample: −4.3° pale-left → +8.5°
        // saturated-right) with the negative excursion capped
        // at −2.5° — at the raw −4.3°, Cherry's saturated
        // left-third pixels land within 6° of Bubblegum
        // (9.4° pair) at ~5% collision, over the 2% ceiling:
        // palette separation overrides that part of concept
        // fidelity, and the cap is stated, not hidden. The
        // r3 fixture (+14 → −2) inverted this gradient and
        // the sign-blind hueSpan gate could not see it.
        let conceptStops: [(Double, Double, Double)] = [
            (0.0, 0.55, 1.04), (0.05, 0.46, 1.10), (0.11, 0.42, 1.13),
            (0.18, 0.60, 1.12), (0.27, 0.80, 1.11), (0.40, 0.95, 1.09),
            (0.55, 1.00, 1.01), (0.75, 1.00, 0.88), (0.90, 1.02, 0.80),
            (1.0, 0.93, 0.78)]
        let conceptHue: [(Double, Double)] = [
            (0.0, -2.5), (0.25, -0.2), (0.5, 2.4), (0.75, 5.4),
            (1.0, 8.5)]
        // Plastic hose (pre-r5 profile): dark rims 0.55/0.65,
        // narrow center-right core, 11° hue span.
        let hoseStops: [(Double, Double, Double)] = [
            (0.0, 1.0, 0.55), (0.10, 1.0, 0.72), (0.30, 1.0, 0.92),
            (0.50, 0.92, 1.0), (0.62, 0.50, 1.06), (0.72, 0.50, 1.06),
            (0.85, 0.92, 0.94), (1.0, 1.0, 0.65)]
        let hoseHue: [(Double, Double)] = [(0.0, -5.5), (1.0, 5.5)]
        // Rainbow: concept shape, 140° hue sweep — must fail the
        // hue-span ceiling (and neighbour gate).
        let rainbowHue: [(Double, Double)] = [(0.0, -70.0), (1.0, 70.0)]
        for color in Palette.all {
            let body = PaintMaterial.hsv(ofHex: color.hex)
            let otherHues = Palette.all.filter { $0.id != color.id }
                .map { PaintMaterial.hsv(ofHex: $0.hex).h }
            precondition(PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: conceptHue)),
                "\(color.name) concept fixture passes stream gates")
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: hoseStops, hueStops: hoseHue)),
                "\(color.name) hose profile fails stream gates")
            precondition(!PaintMaterial.streamGatePasses(
                PaintMaterial.streamStats(body: body, otherHues: otherHues) { _, _ in body }),
                "\(color.name) flat profile fails stream gates")
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: conceptHue,
                             dark: 0.55)),
                "\(color.name) dark profile fails stream gates")
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: rainbowHue)),
                "\(color.name) rainbow profile fails stream gates")
            // Inside-out: the concept profile mirrored (pale
            // highlight on the right) — the r2 shipped shape.
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: conceptHue,
                             mirror: true)),
                "\(color.name) inside-out profile fails stream gates")
            // Reversed hue ramp (r4): concept shape, hue offsets
            // negated — the r3 shipped/fixture direction. Passed
            // 10/10 pre-r4 (sign-blind span); the signed
            // directional gate must fail it for every pigment.
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops,
                             hueStops: conceptHue.map { ($0.0, -$0.1) })),
                "\(color.name) reversed-hue profile fails stream gates")
            // Step hue (r4): one hard jump at u=1/3 — passed
            // 9/10 pre-r4; second-difference smoothness must bite.
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: conceptHue,
                             stepHue: true)),
                "\(color.name) step-hue profile fails stream gates")
            // Cel 3-step (r4): cross profile quantized to three
            // flat bands — passed 8/10 pre-r4 on modal share;
            // smoothness must bite.
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: conceptHue,
                             celSteps: true)),
                "\(color.name) cel-3-step profile fails stream gates")
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: conceptHue,
                             sineHue: true)),
                "\(color.name) sine-hue profile fails stream gates")
            precondition(!PaintMaterial.streamGatePasses(
                profileStats(body: body, otherHues: otherHues,
                             stops: conceptStops, hueStops: conceptHue,
                             tStrobe: true)),
                "\(color.name) t-strobe profile fails stream gates")
            // Unclamped value (r4 D-2): concept shape with hard
            // V=100 clipping. For bodies with no headroom
            // (V≥0.93) the left half is a flat plateau — clipped
            // share / stddev gates must fail it. Low-V bodies
            // have real headroom and are exempt by construction.
            if body.v >= 0.93 {
                precondition(!PaintMaterial.streamGatePasses(
                    profileStats(body: body, otherHues: otherHues,
                                 stops: conceptStops, hueStops: conceptHue,
                                 clampValue: false)),
                    "\(color.name) unclamped profile fails stream gates")
            }
        }
        print("PASS: stream gates pass concept fixture, fail hose/flat/dark/rainbow/inside-out/reversed-hue/step-hue/cel/sine-hue/t-strobe (all pigments), unclamped (V>=0.93 bodies)")

        // Stream texture slices (r4 Codex P2): segment i's slice is
        // its own [tail,head] sub-interval, increasing downstream,
        // adjacent slices sharing an edge — the old 1−(i+1)/28
        // mapping ran backwards with a jump per quad and fails
        // every assertion below.
        for (tail, head) in [(CGFloat(0), CGFloat(1)), (0.3, 1), (0, 0.55), (0.2, 0.8)] {
            var previousEnd: CGFloat? = nil
            for i in 0..<PourStreamGeometry.segmentCount {
                let slice = PourStreamGeometry.sliceRect(
                    segment: i, segments: PourStreamGeometry.segmentCount,
                    tail: tail, head: head)
                // Endpoints + uniform height pinned (r5 Codex P3):
                // zero-height and partial-coverage mappings passed
                // the adjacency-only test.
                precondition(abs(slice.height
                                 - (head - tail)
                                 / CGFloat(PourStreamGeometry.segmentCount)) < 1e-9,
                             "stream slice \(i) uniform height")
                if i == 0 {
                    precondition(abs(slice.minY - tail) < 1e-9,
                                 "first stream slice starts at tail")
                }
                precondition(slice.minY >= tail - 1e-9 && slice.maxY <= head + 1e-9,
                             "stream slice \(i) inside [\(tail),\(head)]")
                if let previousEnd {
                    precondition(abs(slice.minY - previousEnd) < 1e-9,
                                 "stream slices adjacent at \(i)")
                }
                previousEnd = slice.maxY
            }
            precondition(abs((previousEnd ?? -1) - head) < 1e-9,
                         "stream slices end at head \(head)")
        }
        print("PASS: stream texture slices increase downstream, adjacent, interval-exact")
        print("PASS: palette re-spacing neighbour ΔE (all pairs >= 30)")

        // Gallery migration validation (Dec 11): a legacy save whose
        // completedGallerySets flag was earned by a finale alone must
        // not survive load; a genuinely complete set must.
        var legacy = RetentionState()
        legacy.completedGallerySets = [4, 0]
        legacy.bestPours = [49: 6]  // finale only for set 4
        for i in 0..<10 { legacy.bestPours[i] = 6 }  // set 0 truly complete
        let legacyURL = retentionURL()
        try JSONEncoder().encode(legacy).write(to: legacyURL)
        let migrated = RetentionStore(fileURL: legacyURL)
        precondition(!migrated.isGallerySetComplete(4),
                     "finale-only gallery flag pruned on load")
        precondition(migrated.isGallerySetComplete(0),
                     "genuinely complete gallery set kept")
        precondition(migrated.completedGallerySets == [0])
        // The correction persists: a fresh load sees the pruned state.
        precondition(RetentionStore(fileURL: legacyURL).completedGallerySets == [0])
        print("PASS: gallery migration validation")

        // No new star paths: the ladder still holds exactly 150.
        precondition(progress.totalStars == 150)
        print("PASS: 50 level solutions, run recovery/undo, hints/stars, capacity, progress, duplicate/revoked grants and inventory persistence")
    }
}
