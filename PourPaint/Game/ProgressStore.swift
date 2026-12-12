import Foundation
import Combine

/// Persists level progress locally. No accounts, no network, no tracking.
final class ProgressStore: ObservableObject {
    static let shared = ProgressStore()

    /// How many levels are unlocked (1-based count; level indexes are 0-based).
    @Published private(set) var unlocked: Int
    @Published private(set) var stars: [Int: Int]
    @Published var soundEnabled: Bool {
        didSet { defaults.set(soundEnabled, forKey: Keys.sound) }
    }
    /// Fast pour: the pour animation runs ~0.4s instead of ~0.8s.
    @Published var fastPour: Bool {
        didSet { defaults.set(fastPour, forKey: Keys.fastPour) }
    }
    /// Color-ID accessibility mode (v2 spec §4.2): when ON, bands,
    /// target and supply pills carry their color number. Default OFF —
    /// color-first, with a distinct shape per color instead.
    @Published var colorIDsEnabled: Bool {
        didSet { defaults.set(colorIDsEnabled, forKey: Keys.colorIDs) }
    }
    private let defaults: UserDefaults

    private enum Keys {
        static let unlocked = "pourpaint.unlocked"
        static let stars = "pourpaint.stars"
        static let sound = "pourpaint.sound"
        static let fastPour = "pourpaint.fast-pour"
        static let colorIDs = "pourpaint.color-ids"
        static let generationVersion = "pourpaint.generation-version"
        static let runPrefix = "pourpaint.run."
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Generation migration (r3): a save stamped before the
        // current generation (absent stamp = generation 1) may
        // hold partial runs against re-rolled level targets.
        // Clear only the in-progress runs (pourpaint.run.*);
        // stars/unlocked here and coins in RetentionStore are
        // untouched. Stamp the current generation so this runs
        // once. PaintEngine additionally refuses to restore a
        // run whose own generationVersion is stale.
        let savedGeneration = defaults.object(forKey: Keys.generationVersion) as? Int
        if SaveGeneration.shouldClearPartial(savedVersion: savedGeneration) {
            for key in defaults.dictionaryRepresentation().keys
            where key.hasPrefix(Keys.runPrefix) {
                defaults.removeObject(forKey: key)
            }
            defaults.set(SaveGeneration.current, forKey: Keys.generationVersion)
        }
        let saved = defaults.integer(forKey: Keys.unlocked)
        self.unlocked = saved <= 0 ? 1 : min(saved, PaintLevelGenerator.totalLevels)
        if let data = defaults.data(forKey: Keys.stars),
           let decoded = try? JSONDecoder().decode([Int: Int].self, from: data) {
            self.stars = decoded.filter { (0..<PaintLevelGenerator.totalLevels).contains($0.key) && (1...3).contains($0.value) }
        } else {
            self.stars = [:]
        }
        self.soundEnabled = defaults.object(forKey: Keys.sound) as? Bool ?? true
        self.fastPour = defaults.object(forKey: Keys.fastPour) as? Bool ?? false
        self.colorIDsEnabled = defaults.object(forKey: Keys.colorIDs) as? Bool ?? false
    }

    func stars(for level: Int) -> Int { stars[level] ?? 0 }

    var totalStars: Int { stars.values.reduce(0, +) }

    /// Endless mode unlocks once the 50 handcrafted levels are done —
    /// level 50 (index 49) won at least once.
    var hasCompletedLevel50: Bool { stars[PaintLevelGenerator.totalLevels - 1, default: 0] >= 1 }

#if DEBUG
    /// Simulator-smoke only: unlock everything so the endless screens can
    /// be captured without playing 50 levels first. Never in release.
    func debugUnlockAll() {
        unlocked = PaintLevelGenerator.totalLevels
        stars[PaintLevelGenerator.totalLevels - 1] = 3
        save()
        objectWillChange.send()
    }
#endif

    func recordWin(level: Int, stars earned: Int) {
        guard (0..<PaintLevelGenerator.totalLevels).contains(level), (1...3).contains(earned) else { return }
        if earned > (stars[level] ?? 0) {
            stars[level] = earned
        }
        if level + 1 < PaintLevelGenerator.totalLevels {
            unlocked = max(unlocked, min(level + 2, PaintLevelGenerator.totalLevels))
        }
        save()
        objectWillChange.send()
    }

    func resetAll() {
        unlocked = 1
        stars = [:]
        save()
        objectWillChange.send()
    }

    private func save() {
        defaults.set(unlocked, forKey: Keys.unlocked)
        if let data = try? JSONEncoder().encode(stars) {
            defaults.set(data, forKey: Keys.stars)
        }
    }
}
