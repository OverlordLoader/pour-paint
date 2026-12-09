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

    // Challenge hearts (MATCH 7) — lives exist ONLY on challenge levels.
    // Normal levels can never be lost, so they never cost a heart.
    var challengeHearts: Int = 3               // max 3
    var challengeHeartsRefillAt: Date? = nil    // when the next heart refills

    // Once-per-level chests (MATCH 7-8)
    var challengeChestsClaimed: Set<Int> = []   // ladder index
    var masterpieceChestsClaimed: Set<Int> = [] // ladder index
    var completedGallerySets: Set<Int> = []     // set index 0-4

    // Win streak + best pours (MATCH 10)
    var winStreak: Int = 0
    var bestWinStreak: Int = 0
    var totalWins: Int = 0
    var bestPours: [Int: Int] = [:]             // ladder index -> fewest pours

    // Artist level-up rewards paid (MATCH 9): level-ups paid through.
    // Level 1 is the starting level, so this starts at 1 (no reward).
    var artistLevelRewardsPaidThrough: Int = 1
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
/// ownership/equipment, endless records, the Artist-XP hook, challenge
/// hearts, once-per-level chests, the win streak and per-level best pours.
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

    // MARK: - Package B read accessors (MATCH 7-10)

    static let maxChallengeHearts = 3
    static let challengeHeartRefillInterval: TimeInterval = 30 * 60

    /// Hearts, with the refill clock advanced to now first (1 heart
    /// per 30 minutes while below max).
    var challengeHearts: Int {
        refillHearts(asOf: Date())
        return state.challengeHearts
    }

    /// Whole minutes until the next heart refills, or nil when full.
    var minutesUntilNextHeart: Int? {
        refillHearts(asOf: Date())
        guard state.challengeHearts < Self.maxChallengeHearts,
              let refillAt = state.challengeHeartsRefillAt else { return nil }
        return max(1, Int(ceil(refillAt.timeIntervalSince(Date()) / 60)))
    }

    var winStreak: Int { state.winStreak }
    var bestWinStreak: Int { state.bestWinStreak }
    var totalWins: Int { state.totalWins }
    var lifetimeCoinsEarned: Int { state.lifetimeCoinsEarned }
    var bestPours: [Int: Int] { state.bestPours }
    var completedGallerySets: Set<Int> { state.completedGallerySets }

    func bestPours(for level: Int) -> Int? { state.bestPours[level] }
    func isGallerySetComplete(_ set: Int) -> Bool { state.completedGallerySets.contains(set) }

    /// Artist level from lifetime XP (MATCH 9).
    var artistLevel: Int { CoinRules.artistLevel(forXP: state.artistXP) }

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

    // MARK: - Challenge hearts (MATCH 7)

    /// Advance the refill clock to `date`: +1 heart per 30 minutes
    /// while below max. Driven by the lazy read (real time) and by
    /// tests (controllable clock via this method).
    func refillHearts(asOf date: Date) {
        guard state.challengeHearts < Self.maxChallengeHearts else {
            if state.challengeHeartsRefillAt != nil {
                state.challengeHeartsRefillAt = nil
                save()
            }
            return
        }
        guard let refillAt = state.challengeHeartsRefillAt else {
            state.challengeHeartsRefillAt = date.addingTimeInterval(Self.challengeHeartRefillInterval)
            save()
            return
        }
        var hearts = state.challengeHearts
        var next = refillAt
        var changed = false
        while hearts < Self.maxChallengeHearts && next <= date {
            hearts += 1
            next = next.addingTimeInterval(Self.challengeHeartRefillInterval)
            changed = true
        }
        guard changed else { return }
        state.challengeHearts = hearts
        state.challengeHeartsRefillAt = hearts >= Self.maxChallengeHearts ? nil : next
        save()
    }

    /// A rewarded ad grants +1 heart (up to max). Returns the new count.
    /// When the refill timer was already running, it keeps running for
    /// the next heart; it clears only at max.
    @discardableResult
    func grantChallengeHeart() -> Int {
        refillHearts(asOf: Date())
        guard state.challengeHearts < Self.maxChallengeHearts else { return state.challengeHearts }
        state.challengeHearts += 1
        if state.challengeHearts >= Self.maxChallengeHearts {
            state.challengeHeartsRefillAt = nil
        }
        save()
        return state.challengeHearts
    }

    /// A challenge loss costs 1 heart (if any remain) and breaks the
    /// win streak. Normal levels cannot be lost, so only a challenge
    /// loss resets the streak. When a heart is lost and no refill timer
    /// is running, one starts (next heart in 30 minutes).
    func noteChallengeLoss(asOf date: Date = Date()) {
        refillHearts(asOf: date)
        if state.challengeHearts > 0 {
            state.challengeHearts -= 1
        }
        if state.challengeHearts < Self.maxChallengeHearts,
           state.challengeHeartsRefillAt == nil {
            state.challengeHeartsRefillAt = date.addingTimeInterval(Self.challengeHeartRefillInterval)
        }
        state.winStreak = 0
        save()
    }

    // MARK: - Artist level-ups (MATCH 9)

    /// Pay every unclaimed Artist level-up reward, in order. Coins are
    /// 20 + 10 * newLevel; every 5th level ALSO grants the first unowned
    /// cosmetic (or +50 coins when the collection is complete). Returns
    /// one display line per level-up paid ("Artist Level 3! +50 coins").
    /// Level-ups are paid once — `artistLevelRewardsPaidThrough` tracks it.
    @discardableResult
    func collectArtistLevelUps() -> [String] {
        let level = CoinRules.artistLevel(forXP: state.artistXP)
        var lines: [String] = []
        while state.artistLevelRewardsPaidThrough < level {
            let newLevel = state.artistLevelRewardsPaidThrough + 1
            state.artistLevelRewardsPaidThrough = newLevel
            let coins = CoinRules.artistLevelUpCoins(forLevel: newLevel)
            earnCoins(coins)
            var line = "Artist Level \(newLevel)! +\(coins) coins"
            if newLevel % 5 == 0 {
                if let first = Cosmetics.all.first(where: { !state.ownedCosmeticIDs.contains($0.id) }) {
                    state.ownedCosmeticIDs.insert(first.id)
                    line += " + \(first.name)"
                } else {
                    earnCoins(CoinRules.artistLevelMilestoneBonusCoins)
                    line += " +\(CoinRules.artistLevelMilestoneBonusCoins) coins"
                }
            }
            lines.append(line)
        }
        if !lines.isEmpty { save() }
        return lines
    }

    // MARK: - Win settlement (MATCH 10)

    /// The single settlement entry point for every win. Calls the
    /// existing record methods internally (their signatures are unchanged
    /// — tests use them), then streak/best-pours/chests/level-ups, and
    /// returns the total coins paid plus display lines for the win
    /// overlay (e.g. "+20 coins", "🏆 7-win streak", "Challenge chest!
    /// +50 coins + Vintage Glass", "Artist Level 3! +50 coins").
    /// A second daily completion pays 0 and says so.
    func settleWin(mode: GameMode, stars: Int, poursUsed: Int) -> (coins: Int, lines: [String]) {
        var coins = 0
        var lines: [String] = []
        switch mode {
        case .ladder(let index):
            let winCoins = recordLadderWin(stars: stars)
            coins += winCoins
            lines.append("+\(winCoins) coins")
            noteWinStreak()
            if let best = state.bestPours[index] {
                state.bestPours[index] = min(best, poursUsed)
            } else {
                state.bestPours[index] = poursUsed
            }
            if state.winStreak >= 2 { lines.append("🏆 \(state.winStreak)-win streak") }
            let kind = PaintLevelGenerator.kind(for: index)
            if kind.isChallenge, !state.challengeChestsClaimed.contains(index) {
                // Level 30 is both: it pays the challenge chest, not a
                // second Masterpiece chest.
                state.challengeChestsClaimed.insert(index)
                let (chestCoins, granted) = openChest(
                    coins: CoinRules.challengeChestCoins,
                    bonusCoins: CoinRules.challengeChestBonusCoinsWhenCollectionComplete)
                coins += chestCoins
                lines.append("Challenge chest! +\(chestCoins) coins" + (granted.map { " + \($0.name)" } ?? ""))
            } else if kind.isMasterpiece, !state.masterpieceChestsClaimed.contains(index) {
                state.masterpieceChestsClaimed.insert(index)
                let (chestCoins, granted) = openChest(
                    coins: CoinRules.masterpieceChestCoins,
                    bonusCoins: CoinRules.masterpieceChestBonusCoinsWhenCollectionComplete)
                var total = chestCoins
                var line = "Masterpiece chest! +\(chestCoins) coins" + (granted.map { " + \($0.name)" } ?? "")
                if stars == 3 {
                    earnCoins(CoinRules.masterpieceThreeStarBonus)
                    total += CoinRules.masterpieceThreeStarBonus
                    line += " · +\(CoinRules.masterpieceThreeStarBonus) 3-star bonus"
                }
                coins += total
                lines.append(line)
            }
            if kind.isMasterpiece {
                let set = PaintLevelGenerator.gallerySet(for: index)
                if state.completedGallerySets.insert(set).inserted {
                    lines.append("Gallery Set \(set + 1) complete!")
                }
            }
        case .daily(let date):
            let outcome = recordDailyWin(date: date, stars: stars)
            if outcome.alreadyDone {
                return (0, ["Already claimed today — no coins this time."])
            }
            coins += outcome.coinsEarned
            lines.append("+\(outcome.coinsEarned) coins · \(outcome.streak)-day streak")
            if outcome.milestoneBonus > 0 {
                lines.append("Streak milestone! +\(outcome.milestoneBonus) coins")
            }
            noteWinStreak()
            if state.winStreak >= 2 { lines.append("🏆 \(state.winStreak)-win streak") }
        case .endless(let number):
            let winCoins = recordEndlessWin(number: number, stars: stars)
            coins += winCoins
            lines.append("+\(winCoins) coins · endless streak \(state.endlessCurrentStreak)")
            noteWinStreak()
            if state.winStreak >= 2 { lines.append("🏆 \(state.winStreak)-win streak") }
        }
        lines.append(contentsOf: collectArtistLevelUps())
        save()
        return (coins, lines)
    }

    /// Win streak: consecutive wins since the last challenge loss.
    /// Every win (ladder/daily/endless) increments it; only a challenge
    /// loss (noteChallengeLoss) resets it — normal levels cannot be lost.
    private func noteWinStreak() {
        state.winStreak += 1
        state.totalWins += 1
        state.bestWinStreak = max(state.bestWinStreak, state.winStreak)
    }

    /// A chest: base coins + the first unowned cosmetic in catalog
    /// order, or base + bonus coins when the collection is complete.
    /// Returns the coins paid and the cosmetic granted, if any.
    private func openChest(coins baseCoins: Int, bonusCoins: Int) -> (coins: Int, cosmetic: Cosmetic?) {
        if let first = Cosmetics.all.first(where: { !state.ownedCosmeticIDs.contains($0.id) }) {
            state.ownedCosmeticIDs.insert(first.id)
            earnCoins(baseCoins)
            return (baseCoins, first)
        }
        let total = baseCoins + bonusCoins
        earnCoins(total)
        return (total, nil)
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
    /// reward track, shop ownership/equipment, endless records, XP,
    /// challenge hearts, chests, Gallery sets, win streak, best pours).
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
