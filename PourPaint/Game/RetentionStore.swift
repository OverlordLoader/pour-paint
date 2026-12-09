import Foundation
import Combine

/// The retention layer's persisted state. One JSON document, written
/// atomically (crash-safe: a torn write leaves the previous document
/// intact). No accounts, no network, no tracking — on-device only.
struct RetentionState: Codable {
    var coins: Int = 0
    var lifetimeCoinsEarned: Int = 0
    /// XP hook for Package B's Artist level. Accrued on every win; no
    /// level-up UI reads it yet.
    var artistXP: Int = 0

    // Daily Painting (MATCH 1)
    var dailyLastCompletedDate: String? = nil   // "yyyy-MM-dd" UTC
    var dailyStreak: Int = 0
    var dailyBestStreak: Int = 0
    var dailyCompletedDates: Set<String> = []
    var dailyStarsEarned: [String: Int] = [:]   // date -> stars (1...3)

    // Daily reward track (MATCH 2)
    var rewardTrackDay: Int = 1                 // next day to claim, 1...7
    var rewardLastClaimDate: String? = nil
    var rewardClaimedDates: Set<String> = []

    // Cosmetic shop (MATCH 5)
    var ownedCosmeticIDs: Set<String> = Cosmetics.defaultOwnedIDs
    var equippedTubeStyleID: String = "tube-classic"
    var equippedBackgroundID: String = "bg-starlit"
    var equippedFinishID: String = "finish-glossy"

    // Endless levels (MATCH 6)
    var endlessBestStreak: Int = 0
    var endlessCurrentStreak: Int = 0
    var endlessTotalStars: Int = 0
    var endlessPlayed: Int = 0
    var endlessBestLevel: Int = 0               // highest endless # completed
}

struct DailyWinOutcome {
    let alreadyDone: Bool
    let coinsEarned: Int
    let streak: Int
    let milestoneBonus: Int
    let stars: Int
}

struct ClaimOutcome {
    let alreadyClaimed: Bool
    let description: String
    let coinsEarned: Int
    let cosmeticGranted: Cosmetic?
}

/// Owns coins, the daily streak, the 7-day reward track, cosmetic
/// ownership/equipment, endless records, and the Artist-XP hook.
/// Stars are NEVER touched here — see the STARS INVARIANT in Models.swift.
final class RetentionStore: ObservableObject {
    static let shared = RetentionStore()

    @Published private(set) var state: RetentionState
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        let url = fileURL ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("pourpaint-retention.json")
        self.fileURL = url
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(RetentionState.self, from: data) {
            self.state = decoded
        } else {
            self.state = RetentionState()
        }
    }

    // MARK: - Read accessors (views read these; state stays private)

    var coins: Int { state.coins }
    var artistXP: Int { state.artistXP }
    var dailyStreak: Int { state.dailyStreak }
    var dailyBestStreak: Int { state.dailyBestStreak }
    var rewardTrackDay: Int { state.rewardTrackDay }
    var rewardLastClaimDate: String? { state.rewardLastClaimDate }
    var endlessBestStreak: Int { state.endlessBestStreak }
    var endlessCurrentStreak: Int { state.endlessCurrentStreak }
    var endlessTotalStars: Int { state.endlessTotalStars }
    var endlessPlayed: Int { state.endlessPlayed }
    var endlessBestLevel: Int { state.endlessBestLevel }

    /// Next endless level to play: one past the highest completed.
    var nextEndlessNumber: Int { state.endlessBestLevel + 1 }

    var equippedTubeStyle: Cosmetic {
        Cosmetics.cosmetic(id: state.equippedTubeStyleID) ?? Cosmetics.tubeStyles[0]
    }
    var equippedBackground: Cosmetic {
        Cosmetics.cosmetic(id: state.equippedBackgroundID) ?? Cosmetics.backgrounds[0]
    }
    var equippedFinish: Cosmetic {
        Cosmetics.cosmetic(id: state.equippedFinishID) ?? Cosmetics.finishes[0]
    }

    func isOwned(_ cosmetic: Cosmetic) -> Bool { state.ownedCosmeticIDs.contains(cosmetic.id) }
    func isEquipped(_ cosmetic: Cosmetic) -> Bool {
        switch cosmetic.kind {
        case .tubeStyle: return state.equippedTubeStyleID == cosmetic.id
        case .background: return state.equippedBackgroundID == cosmetic.id
        case .finish: return state.equippedFinishID == cosmetic.id
        }
    }

    func isDailyDone(date: Date = Date()) -> Bool {
        state.dailyCompletedDates.contains(DailyPuzzle.dateString(for: date))
    }

    func dailyStars(for date: Date) -> Int {
        state.dailyStarsEarned[DailyPuzzle.dateString(for: date)] ?? 0
    }

    // MARK: - Coins

    @discardableResult
    func earnCoins(_ amount: Int) -> Bool {
        guard amount > 0, state.coins <= Int.max - amount else { return false }
        state.coins += amount
        state.lifetimeCoinsEarned += amount
        save()
        return true
    }

    /// Returns false (and changes nothing) when the balance is short or
    /// the amount is not positive. No negative balances, ever.
    @discardableResult
    func spendCoins(_ amount: Int) -> Bool {
        guard amount > 0, state.coins >= amount else { return false }
        state.coins -= amount
        save()
        return true
    }

    private func addXP(_ amount: Int) {
        guard amount > 0, state.artistXP <= Int.max - amount else { return }
        state.artistXP += amount
    }

    // MARK: - Win settlement (MATCH 3 + MATCH 6)

    /// A normal ladder win. Coins + XP hook. Stars are recorded by
    /// PaintEngine/ProgressStore, never here.
    @discardableResult
    func recordLadderWin(stars: Int) -> Int {
        let coins = CoinRules.coinsForWin(stars: stars)
        earnCoins(coins)
        addXP(CoinRules.xpForWin(stars: stars))
        save()
        return coins
    }

    /// A Daily Painting win. Pays win coins + the daily bonus + any streak
    /// milestone. Second completion of the same day pays nothing.
    func recordDailyWin(date: Date, stars: Int) -> DailyWinOutcome {
        let today = DailyPuzzle.dateString(for: date)
        if state.dailyCompletedDates.contains(today) {
            return DailyWinOutcome(alreadyDone: true, coinsEarned: 0,
                                   streak: state.dailyStreak, milestoneBonus: 0, stars: stars)
        }
        let newStreak: Int
        if let last = state.dailyLastCompletedDate,
           DailyPuzzle.isYesterday(last, relativeTo: date) {
            newStreak = state.dailyStreak + 1
        } else {
            newStreak = 1
        }
        let milestone = CoinRules.streakMilestones[newStreak] ?? 0
        let coins = CoinRules.coinsForWin(stars: stars)
            + CoinRules.dailyCompletionBonus + milestone
        state.dailyLastCompletedDate = today
        state.dailyStreak = newStreak
        state.dailyBestStreak = max(state.dailyBestStreak, newStreak)
        state.dailyCompletedDates.insert(today)
        state.dailyStarsEarned[today] = max(1, min(3, stars))
        earnCoins(coins)
        addXP(CoinRules.xpForWin(stars: stars))
        save()
        return DailyWinOutcome(alreadyDone: false, coinsEarned: coins,
                               streak: newStreak, milestoneBonus: milestone, stars: stars)
    }

    /// An endless win. Pays win coins + XP hook, extends the endless
    /// streak, and banks stars in the endless total — never the ladder.
    @discardableResult
    func recordEndlessWin(number: Int, stars: Int) -> Int {
        let coins = CoinRules.coinsForWin(stars: stars)
        state.endlessCurrentStreak += 1
        state.endlessBestStreak = max(state.endlessBestStreak, state.endlessCurrentStreak)
        state.endlessTotalStars += max(1, min(3, stars))
        state.endlessPlayed += 1
        state.endlessBestLevel = max(state.endlessBestLevel, number)
        earnCoins(coins)
        addXP(CoinRules.xpForWin(stars: stars))
        save()
        return coins
    }

    /// Quitting an endless run without winning breaks the endless streak.
    /// (Restarting inside the run does not — only leaving the game view.)
    func noteEndlessAbandoned() {
        guard state.endlessCurrentStreak > 0 else { return }
        state.endlessCurrentStreak = 0
        save()
    }

    // MARK: - Daily reward track (MATCH 2)

    /// One claim per calendar day; a missed day costs nothing — the track
    /// waits for the player (no streak reset). Day 7 is a chest: coins +
    /// the first unowned cosmetic in catalog order, or bonus coins when
    /// the whole collection is already owned.
    func claimRewardTrack(date: Date) -> ClaimOutcome {
        let today = DailyPuzzle.dateString(for: date)
        if state.rewardLastClaimDate == today {
            return ClaimOutcome(alreadyClaimed: true,
                                description: "Already claimed today — come back tomorrow.",
                                coinsEarned: 0, cosmeticGranted: nil)
        }
        let day = state.rewardTrackDay
        var coins = 0
        var cosmetic: Cosmetic? = nil
        let description: String
        if day < 7 {
            coins = CoinRules.rewardTrackCoins[day - 1]
            description = "Day \(day) reward: \(coins) coins."
        } else if let first = Cosmetics.all.first(where: { !state.ownedCosmeticIDs.contains($0.id) }) {
            coins = CoinRules.chestCoins
            cosmetic = first
            state.ownedCosmeticIDs.insert(first.id)
            description = "Day 7 chest: \(coins) coins + \(first.name) unlocked!"
        } else {
            coins = CoinRules.chestCoins + CoinRules.chestBonusCoinsWhenCollectionComplete
            description = "Day 7 chest: \(coins) coins — your collection is complete!"
        }
        state.rewardLastClaimDate = today
        state.rewardClaimedDates.insert(today)
        state.rewardTrackDay = day >= 7 ? 1 : day + 1
        earnCoins(coins)
        save()
        return ClaimOutcome(alreadyClaimed: false, description: description,
                            coinsEarned: coins, cosmeticGranted: cosmetic)
    }

    // MARK: - Cosmetic shop (MATCH 5)

    /// Buy with earned coins. False when already owned or short on coins.
    /// Never grants stars; never touches the ladder.
    @discardableResult
    func buyCosmetic(id: String) -> Bool {
        guard let item = Cosmetics.cosmetic(id: id),
              !state.ownedCosmeticIDs.contains(id),
              spendCoins(item.price) else { return false }
        state.ownedCosmeticIDs.insert(id)
        save()
        return true
    }

    /// Equip an owned cosmetic. False when not owned.
    @discardableResult
    func equipCosmetic(id: String) -> Bool {
        guard let item = Cosmetics.cosmetic(id: id),
              state.ownedCosmeticIDs.contains(id) else { return false }
        switch item.kind {
        case .tubeStyle: state.equippedTubeStyleID = id
        case .background: state.equippedBackgroundID = id
        case .finish: state.equippedFinishID = id
        }
        save()
        return true
    }

    // MARK: - Persistence

    /// Wipe all retention state back to a fresh install (coins, streaks,
    /// reward track, shop ownership/equipment, endless records, XP).
    /// Used by the `--ui-reset` launch argument so UI tests start hermetic
    /// instead of inheriting whatever the smoke launches persisted.
    func resetAll() {
        state = RetentionState()
        save()
    }

    private func save() {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
