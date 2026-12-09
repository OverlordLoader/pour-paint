import Foundation

// MARK: - Package C (MATCH 13-18)
//
// Weekly race, Pigment Codex, themed sets, achievements, shareable
// daily result card, offline play. All state lives on-device in
// RetentionStore / ProgressStore — no accounts, no sign-in, no network
// calls (MATCH 18). Stars are never sold and never granted here; the
// weekly race counts stars won by playing, the Codex fills only by
// playing, achievements pay coins (never stars).

// MARK: - MATCH 13: Weekly race

/// The weekly race: stars won this week (Monday 00:00 local reset) pay
/// three milestone chests, once per week each. The standings view shows
/// this week vs previous weeks only — no fake players, no prizes for
/// rank. Thresholds (CoinRules.weeklyRaceMilestones: 15 / 35 / 60):
/// a daily win pays 3 stars, so dailies alone are 21/week; 15 is a few
/// days of play, 35 is dailies all week plus ~5 ladder wins, 60 is
/// dailies all week plus ~13 ladder wins (~2/day). Reachable in a week
/// of real play, not trivial — and replay farming adds nothing, because
/// RetentionStore counts only new/improved stars per win.
enum WeeklyRace {
    /// "yyyy-MM-dd" of the Monday starting `date`'s week, local time.
    static func weekKey(for date: Date, calendar: Calendar = .current) -> String {
        let monday = weekStart(for: date, calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: monday)
    }

    /// The Monday 00:00 (local) starting `date`'s week.
    static func weekStart(for date: Date, calendar: Calendar = .current) -> Date {
        var cal = calendar
        let weekday = cal.component(.weekday, from: date) // 1 = Sunday ... 7 = Saturday
        let daysSinceMonday = (weekday + 5) % 7
        let startOfDay = cal.startOfDay(for: date)
        return cal.date(byAdding: .day, value: -daysSinceMonday, to: startOfDay) ?? startOfDay
    }

    /// "Week of Dec 7" for a week key. Falls back to the raw key when
    /// it cannot be parsed (never a crash on stored data).
    static func displayWeek(for key: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: key) else { return key }
        formatter.dateFormat = "'Week of' MMM d"
        return formatter.string(from: date)
    }

    /// Stars still needed for a milestone, or 0 when reached.
    static func starsToGo(milestone index: Int, weeklyStars: Int) -> Int {
        guard CoinRules.weeklyRaceMilestones.indices.contains(index) else { return 0 }
        return max(0, CoinRules.weeklyRaceMilestones[index].stars - weeklyStars)
    }
}

// MARK: - MATCH 15: Themed sets as the map structure

/// The 50 ladder levels grouped into three themed sets. The Gallery
/// sheet's 10-level Gallery sets (Package B) are a different grouping
/// and are untouched. A themed set completes when every level in it is
/// completed (any stars); the reward is claimable once per set (see
/// RetentionStore.claimThemedSetReward). This is the map structure +
/// reward only — the Gallery-as-a-place is Package D.
enum ThemedSet {
    /// (name, 0-based level range, levels label). Sunset 1-17, Ocean
    /// 18-34, Galaxy 35-50.
    static let all: [(name: String, range: ClosedRange<Int>, label: String)] = [
        ("Sunset", 0...16, "Levels 1–17"),
        ("Ocean", 17...33, "Levels 18–34"),
        ("Galaxy", 34...49, "Levels 35–50"),
    ]

    /// Themed-set index (0-2) for a ladder index.
    static func set(for level: Int) -> Int {
        switch level {
        case 0...16: return 0
        case 17...33: return 1
        default: return 2
        }
    }

    /// True when every level in the set is completed (any stars).
    static func isComplete(set: Int, completedLevels: Set<Int>) -> Bool {
        guard all.indices.contains(set) else { return false }
        return all[set].range.allSatisfy { completedLevels.contains($0) }
    }

    /// Completed count in the set (for the per-set progress line).
    static func completedCount(set: Int, completedLevels: Set<Int>) -> Int {
        guard all.indices.contains(set) else { return 0 }
        return all[set].range.filter { completedLevels.contains($0) }.count
    }
}

// MARK: - MATCH 16: Achievements

/// The live inputs an achievement condition reads. Built by the view
/// from RetentionStore + ProgressStore; the catalog itself stays pure
/// so the engine tests can evaluate it without UI.
struct AchievementProgress {
    var totalWins: Int = 0
    var totalStars: Int = 0
    var artistLevel: Int = 1
    var dailyStreak: Int = 0
    var dailyCompletedCount: Int = 0
    var codexFoundCount: Int = 0
    var themedSetsCompleted: Set<Int> = []
    var endlessBestStreak: Int = 0
}

/// One named on-device achievement: clear condition, 25 coins once.
/// Conditions use only mechanics that already exist and are tracked
/// (level wins, stars, Artist level, streak, daily completions, Codex
/// discoveries, set completions, endless streak). No Perfect mechanics
/// — Perfect pours are Package D.
struct Achievement: Identifiable {
    let id: String
    let name: String
    let description: String
    let isEarned: (AchievementProgress) -> Bool
}

enum Achievements {
    /// The full list (12). Order is display order.
    static let catalog: [Achievement] = [
        Achievement(id: "first-win", name: "First Masterpiece",
                    description: "Win your first level.") { $0.totalWins >= 1 },
        Achievement(id: "ten-wins", name: "Ten Masterpieces",
                    description: "Win 10 levels in total.") { $0.totalWins >= 10 },
        Achievement(id: "fifty-stars", name: "Fifty Stars",
                    description: "Collect 50 stars.") { $0.totalStars >= 50 },
        Achievement(id: "artist-2", name: "Rising Artist",
                    description: "Reach Artist Level 2.") { $0.artistLevel >= 2 },
        Achievement(id: "artist-5", name: "Studio Artist",
                    description: "Reach Artist Level 5.") { $0.artistLevel >= 5 },
        Achievement(id: "streak-3", name: "Three Days Running",
                    description: "Reach a 3-day daily streak.") { $0.dailyStreak >= 3 },
        Achievement(id: "streak-7", name: "A Week of Paint",
                    description: "Reach a 7-day daily streak.") { $0.dailyStreak >= 7 },
        Achievement(id: "daily-7", name: "Daily Devotee",
                    description: "Complete 7 Daily Paintings.") { $0.dailyCompletedCount >= 7 },
        Achievement(id: "codex-5", name: "Pigment Hunter",
                    description: "Discover 5 pigments in the Pigment Codex.") { $0.codexFoundCount >= 5 },
        Achievement(id: "codex-10", name: "Master of Pigments",
                    description: "Discover all 10 pigments in the Pigment Codex.") { $0.codexFoundCount >= 10 },
        Achievement(id: "set-complete", name: "Set Collector",
                    description: "Complete any themed set (Sunset, Ocean, or Galaxy).") { !$0.themedSetsCompleted.isEmpty },
        Achievement(id: "endless-5", name: "Endless Runner",
                    description: "Reach a 5-win endless streak.") { $0.endlessBestStreak >= 5 },
    ]

    /// (achievement, earned) for the current progress, in display order.
    static func statuses(for progress: AchievementProgress) -> [(achievement: Achievement, earned: Bool)] {
        catalog.map { ($0, $0.isEarned(progress)) }
    }
}

// MARK: - MATCH 17: Shareable daily result card

/// The daily result card: date, stars, pours, streak — and NEVER the
/// target sequence or solution. The text form is what gets shared when
/// no rendered image is available; the rendered card (DailyResultCardView)
/// shows the same fields and no target colors.
enum DailyShareCard {
    /// Share text. Contains the date, stars, pours and streak; names no
    /// palette color and encodes no target sequence. The anti-spoiler
    /// test asserts exactly that.
    static func text(date: Date, stars: Int, pours: Int, streak: Int) -> String {
        let starGlyphs = String(repeating: "★", count: max(0, min(3, stars)))
            + String(repeating: "☆", count: max(0, 3 - max(0, min(3, stars))))
        return """
        Pour Paint — Daily Painting
        \(DailyPuzzle.displayDate(for: date))
        \(starGlyphs) \(stars) stars · \(pours) pours · \(streak)-day streak
        Can you paint it too?
        """
    }

    /// Anti-spoiler check: the shared text must not name any palette
    /// color and must not contain a target color sequence. Used by the
    /// engine test; the view shares only text built by `text(...)`.
    static func containsSolution(_ text: String) -> Bool {
        Palette.all.contains { text.contains($0.name) }
    }
}
