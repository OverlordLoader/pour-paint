import SwiftUI
import Combine

/// Mix Lab (v2 spec §6.2–6.3): the playable blend / mix-then-layer /
/// density fixtures. A real screen, not a test harness: pick a puzzle,
/// pour supplies into the cup or the working beaker, swirl to blend,
/// layer the result, undo for free.
///
/// - pp_blend_tutorial: the working beaker itself blends cyan + yellow
///   into green (two transfers + one swirl).
/// - pp_inventory_advanced: blend green in the cup (1+1→2 or 2+2→4),
///   then layer it with direct pours; dose options 1/2/4.
/// - pp_density_12: 12-unit target, 8 sources, layout/density proof.
///
/// Nothing here touches ladder stars, coins or unlocks: fixtures are
/// practice puzzles with local mastery stars only.
final class BlendPuzzleSession: ObservableObject {
    @Published private(set) var fixture: PuzzleFixture
    @Published private(set) var puzzle: BlendPuzzle
    @Published private(set) var historyText: [String] = []
    @Published var dose: Int = 1
    @Published var pourToCup: Bool = true
    /// Swirl animation progress 0...1 (0.5 = two lobes mid-swirl).
    @Published var swirlProgress: Double = 0
    @Published var swirling: Bool = false
    @Published var message: String = ""
    /// Ingredients of the last Custom blend, kept for its display color
    /// (the mixture itself is consumed by the swirl).
    @Published var customIngredients: [Ingredient] = []

    private var swirlTimer: Timer?

    init(fixture: PuzzleFixture) {
        self.fixture = fixture
        self.puzzle = BlendPuzzle(fixture: fixture)
        self.pourToCup = fixture.cupCapacity != nil
        self.dose = fixture.doses.first ?? 1
        self.message = "Tap a supply to pour. \(fixture.modeLabel) — par \(fixture.par) actions."
    }

    var state: BlendPuzzleState { puzzle.state }
    var won: Bool { puzzle.won }

    var stars: Int {
        guard won else { return 0 }
        if state.actions <= fixture.par { return 3 }
        if state.actions <= fixture.par + 2 { return 2 }
        return 1
    }

    func selectFixture(_ next: PuzzleFixture) {
        swirlTimer?.invalidate()
        fixture = next
        puzzle = BlendPuzzle(fixture: next)
        historyText = []
        dose = next.doses.first ?? 1
        pourToCup = next.cupCapacity != nil
        swirlProgress = 0
        swirling = false
        message = "Tap a supply to pour. \(next.modeLabel) — par \(next.par) actions."
        customIngredients = []
    }

    func pourSupply(_ index: Int) {
        guard !swirling else { return }
        let colorID = fixture.supplies[index].colorID
        let destination = pourToCup && fixture.cupCapacity != nil ? "cup" : "canvas"
        if puzzle.pourSupply(index, dose: dose, toCup: pourToCup && fixture.cupCapacity != nil) {
            historyText.append("Poured \(Palette.color(id: colorID).name) ×\(dose) → \(destination)")
            message = puzzle.won ? "Masterpiece!" : "\(Palette.color(id: colorID).name) poured."
        } else {
            message = "Can't pour that — check the dose, the supply, and the room."
        }
    }

    func pourCup() {
        guard !swirling else { return }
        guard let blended = state.cupBlended else { return }
        let colorID = blended.colorID
        if puzzle.pourCupToCanvas(dose: dose) {
            let name = colorID == -1 ? "Custom blend" : Palette.color(id: colorID).name
            historyText.append("Poured \(name) ×\(dose) → canvas")
            message = puzzle.won ? "Masterpiece!" : "\(name) layered."
        } else {
            message = "No room on the canvas for that dose — try dose 1 or Undo."
        }
    }

    /// Animated swirl: the lobes rotate and diffuse over ~0.5s, then
    /// the model resolves (authored recipe or Custom blend).
    func swirl() {
        guard !swirling else { return }
        let hasCup = !state.cup.isEmpty
        let hasMixture = !state.canvasMixture.isEmpty
        guard hasCup || hasMixture else {
            message = "Nothing to swirl yet — pour two pigments first."
            return
        }
        swirling = true
        swirlProgress = 0
        message = "Swirling…"
        let inCup = hasCup
        let ingredients = inCup ? state.cup : state.canvasMixture
        swirlTimer?.invalidate()
        swirlTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.swirlProgress += 0.1
            if self.swirlProgress >= 1 {
                timer.invalidate()
                self.swirling = false
                self.swirlProgress = 0
                let result = inCup ? self.puzzle.swirlCup() : self.puzzle.swirlCanvas()
                switch result {
                case .blended(let colorID, let units):
                    let whereText = inCup ? "in the cup" : "in the beaker"
                    self.historyText.append("Swirled → \(Palette.color(id: colorID).name) ×\(units) \(whereText)")
                    self.message = self.puzzle.won ? "Masterpiece!" : "Blended \(Palette.color(id: colorID).name)!"
                case .custom(let units):
                    self.customIngredients = ingredients
                    self.historyText.append("Swirled → Custom blend ×\(units) (no recipe)")
                    self.message = "Custom blend — no authored recipe. Undo is free."
                case .nothing:
                    self.message = "Nothing to swirl."
                }
            }
        }
    }

    /// DEBUG smoke only: set up the blend tutorial mid-swirl so the
    /// capture shows two pigments visibly mixing (lobes at 50%).
    func smokeSetupMidSwirl() {
        guard fixture.id == BlendFixtures.blendTutorial.id else { return }
        _ = puzzle.pourSupply(0, dose: 1, toCup: false)
        _ = puzzle.pourSupply(1, dose: 1, toCup: false)
        historyText = ["Poured Sky ×1 → beaker", "Poured Lemon ×1 → beaker"]
        swirling = true
        swirlProgress = 0.5
        message = "Swirling… cyan + yellow becoming green."
    }

    func undo() {
        guard !swirling else { return }
        if puzzle.undo() {
            historyText.append("Undid last action")
            message = "Undone — supplies and canvas restored."
        }
    }

    func restart() {
        swirlTimer?.invalidate()
        swirling = false
        swirlProgress = 0
        customIngredients = []
        puzzle.restart()
        historyText = []
        message = "Fresh puzzle. Tap a supply to pour."
    }
}

struct BlendLabView: View {
    let fixtureID: String
    @StateObject private var session: BlendPuzzleSession
    @Environment(\.dismiss) private var dismiss

    init(fixtureID: String) {
        self.fixtureID = fixtureID
        let fixture = BlendFixtures.fixture(id: fixtureID) ?? BlendFixtures.blendTutorial
        _session = StateObject(wrappedValue: BlendPuzzleSession(fixture: fixture))
    }

    var body: some View {
        ZStack {
            Color(hex: 0x17102E).ignoresSafeArea()
            HStack(alignment: .top, spacing: 16) {
                targetColumn
                canvasColumn
                supplyColumn
            }
            .padding(12)
        }
        .navigationTitle("Mix Lab")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--smoke-blend") {
                session.smokeSetupMidSwirl()
            }
            #endif
        }
    }

    // MARK: - Target + history

    private var targetColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TARGET · \(session.fixture.modeLabel.uppercased())")
                .font(.caption2.bold())
                .foregroundColor(Color(hex: 0xFFD60A))
            targetStack(colors: session.fixture.target, capacity: session.fixture.canvasCapacity)
                .frame(width: 110, height: 150)
            Text("Par \(session.fixture.par) · \(session.state.actions) actions")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
            if session.won {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { i in
                            Image(systemName: i < session.stars ? "star.fill" : "star")
                                .foregroundColor(.yellow)
                        }
                    }
                    Text("Masterpiece!")
                        .font(.headline)
                        .foregroundColor(.white)
                }
            }
            Text(session.message)
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(3)
            // History only — never the future solution.
            if !session.historyText.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("POURED")
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.6))
                    ForEach(Array(session.historyText.suffix(4).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }
            }
            Spacer()
            HStack(spacing: 8) {
                Button("Undo") { session.undo() }
                    .buttonStyle(LabButtonStyle())
                    .disabled(!session.puzzle.canUndo || session.swirling)
                Button("Restart") { session.restart() }
                    .buttonStyle(LabButtonStyle())
                    .disabled(session.swirling)
            }
        }
        .frame(width: 150)
    }

    /// Contiguous stacked bands (unit heights by capacity), color-first.
    private func targetStack(colors: [Int], capacity: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(colors.enumerated().reversed()), id: \.offset) { _, colorID in
                Rectangle()
                    .fill(Palette.color(id: colorID).swiftUIColor)
                    .frame(height: 150 / CGFloat(max(capacity, 1)))
            }
            if colors.count < capacity {
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 150 / CGFloat(max(capacity, 1)) * CGFloat(capacity - colors.count))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.35), lineWidth: 1.5))
    }

    // MARK: - Canvas + cup

    private var canvasColumn: some View {
        VStack(spacing: 8) {
            Text("YOUR CANVAS")
                .font(.caption2.bold())
                .foregroundColor(.white.opacity(0.6))
            beakerView(
                settled: session.state.canvas,
                mixture: session.state.canvasMixture,
                blended: nil,
                capacity: session.fixture.canvasCapacity,
                width: 130, height: 190)
            if session.fixture.cupCapacity != nil {
                Text("MIXING CUP · cap \(session.fixture.cupCapacity ?? 0)")
                    .font(.caption2.bold())
                    .foregroundColor(.white.opacity(0.6))
                beakerView(
                    settled: [],
                    mixture: session.state.cup,
                    blended: session.state.cupBlended,
                    capacity: session.fixture.cupCapacity ?? 4,
                    width: 90, height: 90)
                if session.state.cupBlended != nil {
                    Button("Pour cup → canvas (×\(session.dose))") { session.pourCup() }
                        .buttonStyle(LabButtonStyle(primary: true))
                        .disabled(session.swirling)
                }
            }
            if session.state.cupBlended != nil || !session.state.canvasMixture.isEmpty || !session.state.cup.isEmpty {
                Button(session.swirling ? "Swirling…" : "Swirl") { session.swirl() }
                    .buttonStyle(LabButtonStyle(primary: true))
                    .disabled(session.swirling)
            }
        }
    }

    /// A beaker: settled bands bottom→top, unswirled mixture as two
    /// side-by-side lobes (rotating + diffusing while swirling), and a
    /// blended result as one uniform fill.
    private func beakerView(settled: [Int], mixture: [Ingredient],
                            blended: Ingredient?, capacity: Int,
                            width: CGFloat, height: CGFloat) -> some View {
        let unitH = height / CGFloat(max(capacity, 1))
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.white.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.5), lineWidth: 2))
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                // Unswirled mixture sits ON TOP of the settled bands:
                // lobes that rotate and diffuse while swirling.
                if !mixture.isEmpty {
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(Array(mixture.enumerated()), id: \.offset) { _, ingredient in
                            Rectangle()
                                .fill(Palette.color(id: ingredient.colorID).swiftUIColor)
                                .frame(height: unitH * CGFloat(ingredient.units))
                        }
                    }
                    .frame(height: unitH * CGFloat(mixture.reduce(0) { $0 + $1.units }))
                    .rotationEffect(.degrees(session.swirling ? session.swirlProgress * 180 : 0))
                    .opacity(session.swirling ? 1 - session.swirlProgress * 0.5 : 1)
                }
                // Blended cup result: uniform fill.
                if let blended {
                    Rectangle()
                        .fill(blended.colorID == -1 ? customBlendColor() : Palette.color(id: blended.colorID).swiftUIColor)
                        .frame(height: unitH * CGFloat(blended.units))
                }
                // Settled bands: reversed, so the bottom band (index 0)
                // renders at the bottom of the stack.
                ForEach(Array(settled.enumerated().reversed()), id: \.offset) { _, colorID in
                    Rectangle()
                        .fill(colorID == -1 ? customBlendColor() : Palette.color(id: colorID).swiftUIColor)
                        .frame(height: unitH)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            // Unit ticks (right side, at real band boundaries).
            HStack {
                Spacer()
                VStack(spacing: 0) {
                    ForEach(0..<capacity, id: \.self) { _ in
                        Rectangle()
                            .fill(Color.white.opacity(0.5))
                            .frame(width: 8, height: 1.5)
                            .frame(height: unitH, alignment: .center)
                    }
                }
                .padding(.trailing, 4)
            }
        }
        .frame(width: width, height: height)
    }

    /// Display color of a Custom blend: the mean of its ingredient
    /// colors. Display only — it never becomes a color ID.
    private func customBlendColor() -> Color {
        let ingredients = session.customIngredients.isEmpty
            ? (session.state.cup.isEmpty ? session.state.canvasMixture : session.state.cup)
            : session.customIngredients
        guard !ingredients.isEmpty else { return .gray }
        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for ingredient in ingredients {
            let hex = Palette.color(id: ingredient.colorID).hex
            let units = Double(ingredient.units)
            r += Double((hex >> 16) & 0xFF) * units
            g += Double((hex >> 8) & 0xFF) * units
            b += Double(hex & 0xFF) * units
            total += units
        }
        guard total > 0 else { return .gray }
        return Color(red: r / total / 255, green: g / total / 255, blue: b / total / 255)
    }

    // MARK: - Supplies + controls

    private var supplyColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PAINT SUPPLY — TAP TO POUR")
                .font(.caption2.bold())
                .foregroundColor(.white.opacity(0.6))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                ForEach(Array(session.fixture.supplies.enumerated()), id: \.offset) { index, supply in
                    let remaining = session.state.supplies[index].units
                    Button { session.pourSupply(index) } label: {
                        VStack(spacing: 2) {
                            Text(Palette.color(id: supply.colorID).symbol)
                                .font(.title3)
                            Text(Palette.color(id: supply.colorID).name)
                                .font(.caption2.bold())
                                .lineLimit(1)
                            Text("×\(remaining) left")
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.7))
                        }
                        .foregroundColor(.white)
                        .frame(width: 64, height: 64)
                        .background(Palette.color(id: supply.colorID).swiftUIColor.opacity(remaining > 0 ? 0.85 : 0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white.opacity(0.4), lineWidth: 1))
                    }
                    .disabled(remaining <= 0 || session.swirling)
                    .accessibilityLabel("Pour \(Palette.color(id: supply.colorID).name), \(remaining) left")
                }
            }
            if session.fixture.doses.count > 1 {
                HStack(spacing: 6) {
                    Text("Dose")
                        .font(.caption.bold())
                        .foregroundColor(.white.opacity(0.75))
                    ForEach(session.fixture.doses, id: \.self) { dose in
                        Button("×\(dose)") { session.dose = dose }
                            .buttonStyle(LabButtonStyle(selected: session.dose == dose))
                    }
                }
            }
            if session.fixture.cupCapacity != nil {
                HStack(spacing: 6) {
                    Text("Pour to")
                        .font(.caption.bold())
                        .foregroundColor(.white.opacity(0.75))
                    Button("Cup") { session.pourToCup = true }
                        .buttonStyle(LabButtonStyle(selected: session.pourToCup))
                    Button("Canvas") { session.pourToCup = false }
                        .buttonStyle(LabButtonStyle(selected: !session.pourToCup))
                }
            }
            Spacer()
            // Fixture picker — all three runnable puzzles, always real.
            VStack(alignment: .leading, spacing: 6) {
                Text("PUZZLES")
                    .font(.caption2.bold())
                    .foregroundColor(.white.opacity(0.6))
                ForEach(BlendFixtures.all, id: \.id) { fixture in
                    Button {
                        session.selectFixture(fixture)
                    } label: {
                        HStack {
                            Text(fixture.id == BlendFixtures.blendTutorial.id ? "Blend Tutorial"
                                 : fixture.id == BlendFixtures.inventoryAdvanced.id ? "Inventory · Mix + Layer"
                                 : "Density 12")
                                .font(.caption.bold())
                            Spacer()
                            if fixture.id == session.fixture.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .frame(height: 36)
                        .background(Color.white.opacity(fixture.id == session.fixture.id ? 0.18 : 0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .accessibilityIdentifier("mixlab-\(fixture.id)")
                }
            }
        }
    }
}

struct LabButtonStyle: ButtonStyle {
    var primary: Bool = false
    var selected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(primary ? Color(hex: 0xFF8A00)
                        : selected ? Color(hex: 0x9865C2)
                        : Color.white.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
