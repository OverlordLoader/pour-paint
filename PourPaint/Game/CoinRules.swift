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

    /// Coin cost of a hint (reveal next band) bought with coins.
    static let hintCost = 15

    /// Coin cost of +2 pours bought with coins.
    static let extraPoursCost = 20

    /// Reward-track coins for days 1-6, in order.
    static let rewardTrackCoins: [Int] = [10, 15, 20, 25, 30, 40]

    /// Day-7 chest: coins, plus one cosmetic (see RetentionStore).
    static let chestCoins = 100

    /// Extra coins the day-7 chest pays when the whole cosmetic
    /// collection is already owned (no cosmetic left to grant).
    static let chestBonusCoinsWhenCollectionComplete = 50
}
