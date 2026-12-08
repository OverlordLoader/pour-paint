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

@main struct EngineRegression {
    static func main() throws {
        if CommandLine.arguments.contains("--fingerprint") {
            for i in 0..<50 {
                let level = PaintLevelGenerator.generate(index: i)
                print("\(i):\(level.target):\(level.supplyColors)")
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
        print("PASS: 50 level solutions, run recovery/undo, hints/stars, capacity, progress, duplicate/revoked grants and inventory persistence")
    }
}
