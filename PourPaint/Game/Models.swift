import Foundation

/// Number of bands the canvas tube holds. No target ever exceeds this.
let canvasCapacity = 6

// MARK: - Model

/// One pour adds a single band of the tapped supply color onto the canvas.
struct PaintPour: Equatable {
    let supplyIndex: Int
    let color: Int
}

/// A generated level: replicate `target` (color ids, bottom -> top) in the
/// player's canvas tube, within `pourLimit` pours.
struct PaintLevel {
    let index: Int             // 0-based
    let target: [Int]          // color ids, bottom -> top
    let supplyColors: [Int]    // unique color ids, one supply tube each
    let par: Int               // pours for 3 stars (== target.count)
    let pourLimit: Int         // hard cap; grows by +2 per reward/booster
}

// MARK: - Rules (single source of truth)

/// A pour is legal while the canvas has room and pours remain.
func legalCanvasPour(canvas: [Int], poursUsed: Int, pourLimit: Int) -> Bool {
    canvas.count < canvasCapacity && poursUsed < pourLimit
}

func applyCanvasPour(canvas: inout [Int], color: Int) {
    canvas.append(color)
}

func canvasMatches(_ canvas: [Int], target: [Int]) -> Bool {
    canvas == target
}

/// Length of the correct prefix: how many bottom bands already match the
/// target. Used by the "reveal next band" hint.
func correctPrefixLength(canvas: [Int], target: [Int]) -> Int {
    var n = 0
    for (a, b) in zip(canvas, target) {
        if a == b { n += 1 } else { break }
    }
    return n
}

/// One encoded record keeps inventory and delivery IDs consistent on relaunch.
struct PaintPurchaseLedger: Codable {
    var refills = 0
    var delivered: Set<UInt64> = []
    // Optional for compatibility with ledgers created before refund tracking.
    var revokedIDs: Set<UInt64>?

    mutating func recordRevocation(id: UInt64) -> Bool {
        var ids = revokedIDs ?? []
        let inserted = ids.insert(id).inserted
        revokedIDs = ids
        return inserted
    }

    mutating func grant(id: UInt64, quantity: Int, revoked: Bool) -> Bool {
        guard !revoked, revokedIDs?.contains(id) != true, quantity > 0, !delivered.contains(id),
              refills <= Int.max - quantity else { return false }
        delivered.insert(id)
        refills += quantity
        return true
    }

    mutating func consume() -> Bool {
        guard refills > 0 else { return false }
        refills -= 1
        return true
    }

    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

struct PaintTurn: Codable {
    let canvas: [Int]
    let poursUsed: Int
}

struct PaintRun: Codable {
    let target: [Int]
    let canvas: [Int]
    let poursUsed: Int
    let pourLimit: Int
    let hintsUsed: Int
    let usedExtraHelp: Bool
    let history: [PaintTurn]

    func isValid(for level: PaintLevel) -> Bool {
        target == level.target && canvas.count <= canvasCapacity &&
        canvas.allSatisfy { level.supplyColors.contains($0) } &&
        poursUsed == canvas.count && pourLimit >= level.pourLimit &&
        poursUsed <= pourLimit && hintsUsed >= 0 &&
        (pourLimit == level.pourLimit || usedExtraHelp) &&
        history.count == canvas.count && history.enumerated().allSatisfy { i, turn in
            turn.canvas == Array(canvas.prefix(i)) && turn.poursUsed == i
        }
    }
}
