import Foundation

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
            for color in e.level.target.dropFirst(e.canvas.count) {
                e.tapSupply(e.level.supplyColors.firstIndex(of: color)!)
            }
        }
        for index in 0..<50 {
            let e = engine(index)
            let level = e.level
            precondition(level.target.count <= canvasCapacity)
            precondition(Set(level.supplyColors) == Set(level.target))
            e.tapSupply(-1)
            precondition(e.canvas.isEmpty)
            e.tapSupply(level.supplyColors.firstIndex(of: level.target[0])!)
            let resumed = engine(index)
            precondition(resumed.canvas == e.canvas && resumed.poursUsed == 1 && resumed.canUndo)
            resumed.undo()
            precondition(resumed.canvas.isEmpty && resumed.poursUsed == 0)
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
        precondition(!full.won && full.canvas.count == canvasCapacity)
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
        // Extra moves past par (via free undo/redo) never block a 3-star
        // win, and +2 pours no longer caps stars by itself.
        let over = engine(0)
        let overWrong = over.level.supplyColors.first { $0 != over.level.target[0] }!
        for _ in 0..<3 { over.tapSupply(over.level.supplyColors.firstIndex(of: overWrong)!) }
        for _ in 0..<3 { over.undo() }
        for _ in 0..<3 { over.tapSupply(over.level.supplyColors.firstIndex(of: overWrong)!) }
        for _ in 0..<3 { over.undo() }
        precondition(over.addPours(2) && over.pourLimit == over.level.pourLimit + 2)
        solve(over)
        precondition(over.won && over.lastStars == 3)
        // A full wrong canvas is recoverable by free undo — never a loss.
        // Level 0's budget is 6, so a full canvas is also out of standard
        // moves; undoing and solving still earns 3 stars.
        let stuck = engine(0)
        let stuckWrong = stuck.level.supplyColors.first { $0 != stuck.level.target[0] }!
        for _ in 0..<canvasCapacity { stuck.tapSupply(stuck.level.supplyColors.firstIndex(of: stuckWrong)!) }
        precondition(!stuck.won && stuck.canvas.count == canvasCapacity && stuck.outOfPours)
        for _ in 0..<canvasCapacity { stuck.undo() }
        precondition(stuck.canvas.isEmpty && stuck.poursUsed == 0)
        solve(stuck)
        precondition(stuck.won && stuck.lastStars == 3)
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
        precondition(Set(dailyA.supplyColors) == Set(dailyA.target))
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
        print("PASS: 50 level solutions, run recovery/undo, hints/stars, capacity, progress, duplicate/revoked grants and inventory persistence")
    }
}
