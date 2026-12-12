import Foundation

/// MATCH 3 — Coins: the ONE spendable currency in Pour Paint.
/// Earned only by playing. There is no second spendable currency: no gems,
/// no paid currency, no IAP grant of coins. Do not invent one.
///
/// Sources: level wins (by stars), daily completion, streak milestones,
/// reward-track days and the day-7 chest, challenge/Masterpiece chests
/// (Package B). Sinks: cosmetics (Package A) and help — hints and extra
/// pours (Package A); more sinks arrive with later packages.
enum CoinRules {
    /// Level / daily / endless win, by stars: 1 star = 10, 2 = 15, 3 = 20.
    static func coinsForWin(stars: Int) -> Int { 5 + 5 * max(1, min(3, stars)) }

    /// XP hook for Package B's Artist level. Accrued on every win; no
    /// level-up UI reads it yet. 1 star = 15, 2 = 20, 3 = 25.
    static func xpForWin(stars: Int) -> Int { 10 + 5 * max(1, min(3, stars)) }

    /// Extra coins for completing the Daily Painting, on top of the win coins.
    static let dailyCompletionBonus = 20

    /// Streak milestones pay once, when the streak first reaches the day.
    /// 3-day = 25, 7-day = 60, 14-day = 120, 30-day = 250.
    static let streakMilestones: [Int: Int] = [3: 25, 7: 60, 14: 120, 30: 250]

    /// Package C — starter grant (Henry decision Dec 9, corrected
    /// minutes after the free-pricing call): the first 3 hints and the
    /// first 2 +2 uses are FREE, on-device, until used up. The grant
    /// gates PRICE only — the per-attempt allowances (MATCH 12: 2 hints /
    /// 1 +2 per attempt, refillable via rewarded video) still gate
    /// frequency. Once the grant is exhausted, the paid prices below
    /// apply (ad or coins, as before).
    static let freeHintGrant = 3
    static let freeExtraPoursGrant = 2

    /// Coin cost of a hint once the starter grant is used up.
    static let hintCost = 15

    /// Coin cost of +2 pours once the starter grant is used up.
    static let extraPoursCost = 20

    /// Reward-track coins for days 1-6, in order.
    static let rewardTrackCoins: [Int] = [10, 15, 20, 25, 30, 40]

    /// Day-7 chest: coins, plus one cosmetic (see RetentionStore).
    static let chestCoins = 100

    /// Extra coins the day-7 chest pays when the whole cosmetic
    /// collection is already owned (no cosmetic left to grant).
    static let chestBonusCoinsWhenCollectionComplete = 50

    // MARK: - Package B (MATCH 7-9)

    /// Challenge chest (MATCH 7): coins, plus the first unowned
    /// cosmetic — or the bonus below when the collection is complete.
    static let challengeChestCoins = 50
    static let challengeChestBonusCoinsWhenCollectionComplete = 25

    /// Masterpiece chest (MATCH 8): coins, plus the first unowned
    /// cosmetic — or the bonus below when the collection is complete.
    /// A 3-star Masterpiece win adds the star bonus on top.
    static let masterpieceChestCoins = 75
    static let masterpieceChestBonusCoinsWhenCollectionComplete = 25
    static let masterpieceThreeStarBonus = 25

    /// Artist level curve (MATCH 9): cumulative XP to reach Artist
    /// level L (L >= 1) is 50*L*(L-1) — L2=100, L3=300, L4=600,
    /// L5=1000. Going from L to L+1 always needs 100*L XP.
    static func cumulativeXP(forLevel level: Int) -> Int {
        guard level > 1 else { return 0 }
        return 50 * level * (level - 1)
    }

    /// Artist level for a lifetime XP total. 0-99 XP = L1, 100-299 = L2,
    /// 300-599 = L3, 600-999 = L4, ...
    static func artistLevel(forXP xp: Int) -> Int {
        guard xp > 0 else { return 1 }
        var level = 1
        while cumulativeXP(forLevel: level + 1) <= xp { level += 1 }
        return level
    }

    /// XP earned inside the current Artist level.
    static func xpIntoLevel(forXP xp: Int) -> Int {
        xp - cumulativeXP(forLevel: artistLevel(forXP: xp))
    }

    /// XP still needed to reach the next Artist level (100 * L to go
    /// from L to L+1).
    static func xpForNextLevel(forXP xp: Int) -> Int {
        let level = artistLevel(forXP: xp)
        return 100 * level - xpIntoLevel(forXP: xp)
    }

    /// Coins for reaching a new Artist level: 20 + 10 * newLevel.
    static func artistLevelUpCoins(forLevel level: Int) -> Int { 20 + 10 * level }

    /// Every 5th Artist level ALSO grants the first unowned cosmetic —
    /// or this many bonus coins when the collection is complete.
    static let artistLevelMilestoneBonusCoins = 50

    // MARK: - Package C (MATCH 13-16)

    /// Weekly-race milestone chests (MATCH 13): stars in the week ->
    /// coins, paid once per week each. Thresholds 15 / 35 / 60: a daily
    /// win pays 3 stars, so dailies alone are 21/week; 15 is a few days
    /// of play, 35 is dailies all week plus ~5 ladder wins, 60 is
    /// dailies all week plus ~13 ladder wins (~2/day) — reachable in a
    /// week of real play, not trivial. Only new/improved stars count
    /// (replay farming the same stars adds nothing — see RetentionStore).
    static let weeklyRaceMilestones: [(stars: Int, coins: Int)] = [
        (15, 25), (35, 50), (60, 100),
    ]

    /// Themed-set completion reward (MATCH 15): coins, plus the first
    /// unowned cosmetic — or the bonus below when the collection is
    /// complete. Same pattern as the Masterpiece chest (75).
    static let themedSetChestCoins = 75
    static let themedSetChestBonusCoinsWhenCollectionComplete = 25

    /// Coin reward per achievement (MATCH 16), paid once each.
    static let achievementRewardCoins = 25
}
