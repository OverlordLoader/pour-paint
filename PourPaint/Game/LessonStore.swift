import Foundation
import Combine

// MARK: - First-time teaching (V3 §2)
//
// One short inline lesson at a time, shown where the player is already
// looking (the HUD lesson line in GameView, the message area in Mix Lab).
// A lesson advances ONLY when its actual model event commits — never on a
// timer or a decorative animation. Completed lesson IDs persist per save
// (UserDefaults); a skipped lesson counts as completed for that save, and
// Settings' "Replay first-time tips" clears the whole set so every lesson
// — including skipped ones — can be seen again.

/// Exact V3 §2 copy. Do not paraphrase: the words are the teaching.
enum LessonCatalog {
    static let copy: [String: String] = [
        "layer-first": "Build the picture from the bottom up.",
        "layer-order": "Each pour becomes a layer. Order matters.",
        "blend-intro": "Green isn't on the rack. Make it by blending.",
        "blend-swirl": "Swirl to blend the paints.",
        "supply-finite": "Each bottle has a limited amount. Save enough for later layers.",
        "mix-layer": "Make the missing color in the cup, then pour it into your artwork.",
        "order-undo": "Layers stay in the order you pour them. Undo your last move if needed.",
        "complete-first": "Artwork saved to your Gallery.",
    ]

    static func text(_ id: String) -> String? { copy[id] }
}

/// Completed-lesson persistence. The engine and the Mix Lab session each
/// hold one (injected, so tests can isolate a suite); the shared instance
/// backs Settings' replay button and ContentView's --ui-reset branch.
final class LessonStore: ObservableObject {
    static let shared = LessonStore()

    private let defaults: UserDefaults
    private let key = "pourpaint.lessons.completed"
    @Published private(set) var completed: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.completed = Set(defaults.stringArray(forKey: key) ?? [])
    }

    func isCompleted(_ id: String) -> Bool { completed.contains(id) }

    func complete(_ id: String) {
        guard completed.insert(id).inserted else { return }
        defaults.set(Array(completed), forKey: key)
    }

    /// Clears every completed ID so all lessons (including skipped ones)
    /// show again. Used by Settings' replay button and --ui-reset.
    func resetAll() {
        completed = []
        defaults.removeObject(forKey: key)
    }
}
