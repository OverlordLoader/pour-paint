import SwiftUI
import Combine

/// Liquid material helpers shared by the Mix Lab shapes (Dec 10
/// color lane parity with the main stage's LiquidNode/NodeTextures):
/// the same HSV-derived surface color and the same colored cylinder
/// edge shading, so a pigment reads identically in both stages.
private func surfaceColor(body: Color) -> Color {
    Color(uiColor: UIColor(body).adjusted(saturationScale: 0.8, valueScale: 1.12))
}

/// Wet-paint material fill (Dec 11 material code lane): the SAME
/// PaintMaterial field image the main stage's bands render
/// (NodeTextures.liquidMaterialImage) — vertical ramp, cylinder,
/// gloss column, hue drift. Mix Lab parity is literal pixel parity,
/// not a lookalike gradient; the old cylinderGradient + shared
/// gloss stripe reproduced the main stage's flat-body defect.
private struct MaterialFill: View {
    let pigment: Color
    /// Keyed result (r5 N1): the image is stored WITH the pigment key
    /// it was rendered for and only rendered while that key is still
    /// current. Previously an unkeyed @State image survived pigment
    /// changes (old material shown until the new task landed) and a
    /// slow stale task could land last and stick permanently — wrong
    /// paint in the one screen whose purpose is colour.
    @State private var rendered: (key: String, image: UIImage)?

    var body: some View {
        let key = NodeTextures.colorKey(UIColor(pigment))
        // Cache hit renders immediately; a miss shows the flat
        // pigment for a frame while the field renders off-main —
        // the 32,768-pixel loop never runs inside body/layout
        // (r4 D7: first-launch Mix Lab generated ~1.5M pixel ops
        // synchronously on the main thread).
        Group {
            if let image = (rendered?.key == key ? rendered?.image : nil)
                ?? NodeTextures.cachedLiquidMaterialImage(
                    body: UIColor(pigment)) {
                Image(uiImage: image).resizable()
            } else {
                pigment
            }
        }
        .task(id: key) {
            let image = await NodeTextures.liquidMaterialImageAsync(
                body: UIColor(pigment))
            // Reject canceled completions: .task(id:) cancels
            // this task when the pigment key changes, and the
            // keyed `rendered` display masks any stale image.
            // (The old colorKey(pigment) == key guard re-derived
            // the key from the same immutable pigment — x == x,
            // always true; removed r3.)
            guard !Task.isCancelled else { return }
            rendered = (key, image)
        }
    }
}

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
        // V3 §3/§5 — the objective first, then the action: the screen
        // says what to make before the first tap.
        self.message = "\(fixture.objective) \(fixture.modeLabel) — par \(fixture.par) actions."
        activateLessonForFixture(fixture)
    }

    // MARK: - First-time lessons (V3 §2)

    /// At most one lesson active, shown in the message area with Skip.
    @Published private(set) var activeLessonID: String?
    var activeLessonText: String? { activeLessonID.flatMap { LessonCatalog.text($0) } }
    private let lessons = LessonStore.shared

    /// The lesson for a freshly opened fixture: the decision-moment
    /// lesson for the inventory puzzle, the blend intro for the
    /// tutorial, the finite-supply lesson for the density puzzle.
    private func activateLessonForFixture(_ fixture: PuzzleFixture) {
        if fixture.id == BlendFixtures.inventoryAdvanced.id {
            activateLesson("mix-layer")
        } else if fixture.id == BlendFixtures.blendTutorial.id {
            activateLesson("blend-intro")
        } else if fixture.id == BlendFixtures.density12.id {
            activateLesson("supply-finite")
        }
    }

    private func activateLesson(_ id: String) {
        guard activeLessonID == nil, !lessons.isCompleted(id) else { return }
        activeLessonID = id
    }

    /// The active lesson's model event committed: mark it done.
    private func completeActiveLesson() {
        guard let id = activeLessonID else { return }
        lessons.complete(id)
        activeLessonID = nil
    }

    func skipLesson() { completeActiveLesson() }

    /// "YOUR MOVES" in modes with Swirl, "YOUR POURS" in layer mode
    /// (V3 §4: the history header names the record, never a recipe).
    var historyTitle: String {
        fixture.mode == .blend || fixture.mode == .mixThenLayer ? "YOUR MOVES" : "YOUR POURS"
    }

    // MARK: - Dose / destination validity (V3 §3)

    /// Units of room left in the cup (0 when there is no cup or the cup
    /// already holds a blend waiting to be transferred).
    var cupRoom: Int {
        guard let cap = fixture.cupCapacity, state.cupBlended == nil else { return 0 }
        return max(0, cap - state.cupUnits)
    }

    /// Units of room left on the canvas: settled bands plus, in blend
    /// mode, the unswirled mixture that will become settled bands.
    var canvasRoom: Int {
        fixture.mode == .blend
            ? max(0, fixture.canvasCapacity - state.canvas.unitCount - state.mixtureUnits)
            : max(0, fixture.canvasCapacity - state.canvas.unitCount)
    }

    var canPourToCup: Bool { fixture.cupCapacity != nil && cupRoom > 0 }
    var canPourToCanvas: Bool { canvasRoom > 0 }

    /// Why a dose cannot be poured right now (nil = valid). Invalid
    /// amounts are disabled in the UI with this reason, never silently
    /// allowed to fail on tap.
    func doseProblem(_ dose: Int) -> String? {
        let maxUnits = state.supplies.map(\.units).max() ?? 0
        if dose > maxUnits {
            return "Dose ×\(dose) needs \(dose) units — most left is \(maxUnits)."
        }
        if pourToCup, fixture.cupCapacity != nil {
            if state.cupBlended != nil {
                return "The cup holds a blend — pour it to the canvas first."
            }
            if dose > cupRoom {
                return "Only \(cupRoom) space left in the cup."
            }
        } else if dose > canvasRoom {
            return "Only \(canvasRoom) space left on the canvas."
        }
        return nil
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
        message = "\(next.objective) \(next.modeLabel) — par \(next.par) actions."
        customIngredients = []
        activeLessonID = nil
        activateLessonForFixture(next)
    }

    func pourSupply(_ index: Int) {
        guard !swirling else { return }
        let colorID = fixture.supplies[index].colorID
        let destination = pourToCup && fixture.cupCapacity != nil ? "cup" : "canvas"
        if puzzle.pourSupply(index, dose: dose, toCup: pourToCup && fixture.cupCapacity != nil) {
            // V3 §2 — the pour committed. Exception: mix-layer spans the
            // cup → canvas loop, so a cup pour does not complete it; the
            // transfer does (see pourCup). Every other lesson completes
            // on its committed pour.
            if !(activeLessonID == "mix-layer" && destination == "cup") {
                completeActiveLesson()
            }
            historyText.append("Poured \(Palette.color(id: colorID).name) ×\(dose) → \(destination)")
            message = puzzle.won ? "Masterpiece!" : "\(Palette.color(id: colorID).name) poured."
            // Both tutorial ingredients are in the vessel: teach the swirl.
            if fixture.id == BlendFixtures.blendTutorial.id,
               Set(state.canvasMixture.map(\.colorID)).count >= 2 {
                activateLesson("blend-swirl")
            } else if !lessons.isCompleted("supply-finite"),
                      fixture.id != BlendFixtures.blendTutorial.id {
                // First committed pour in a finite-supply puzzle.
                activateLesson("supply-finite")
            }
        } else {
            message = "Can't pour that — check the dose, the supply, and the room."
        }
    }

    func pourCup() {
        guard !swirling else { return }
        guard let blended = state.cupBlended else { return }
        let colorID = blended.colorID
        if puzzle.pourCupToCanvas(dose: dose) {
            // The transfer completes the mix-layer loop.
            completeActiveLesson()
            let name = colorID == -1 ? "Custom blend" : Palette.color(id: colorID).name
            historyText.append("Poured \(name) ×\(dose) → canvas")
            message = puzzle.won ? "Masterpiece!" : "\(name) layered."
            if !lessons.isCompleted("supply-finite") {
                activateLesson("supply-finite")
            }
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
                // The swirl committed: the active lesson's model event
                // happened (notably blend-swirl). Exception: mix-layer
                // spans the cup → canvas loop, so the swirl does not
                // complete it; the transfer does.
                if self.activeLessonID != "mix-layer" { self.completeActiveLesson() }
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
        // The setup stands in for two committed pours: the blend intro
        // is done, and both ingredients are in the vessel, so the swirl
        // lesson is the active teaching for this capture.
        completeActiveLesson()
        activateLesson("blend-swirl")
    }

    /// DEBUG smoke only: pour Sky ×1 + Lemon ×1, then run the REAL
    /// swirl — the timer resolves ~0.5s later to two settled Lime
    /// (green, id 3) bands + history "Swirled → Lime ×2 in the beaker"
    /// + supplies "Empty". The capture waits 8s, so the settled state
    /// is what the screenshot shows. (The game calls the color Lime;
    /// the spec's "green" is the same id 3.)
    func smokeSetupSettledBlend() {
        guard fixture.id == BlendFixtures.blendTutorial.id else { return }
        _ = puzzle.pourSupply(0, dose: 1, toCup: false)
        _ = puzzle.pourSupply(1, dose: 1, toCup: false)
        historyText = ["Poured Sky ×1 → beaker", "Poured Lemon ×1 → beaker"]
        completeActiveLesson()
        activateLesson("blend-swirl")
        swirl()
    }

    func undo() {
        guard !swirling else { return }
        if puzzle.undo() {
            // Undo is not a lesson's model event here: clear the active
            // lesson without completing it, so its trigger can fire it
            // again (a fresh pour, a restart, a reopen).
            activeLessonID = nil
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
        activeLessonID = nil
        activateLessonForFixture(fixture)
    }
}

struct BlendLabView: View {
    let fixtureID: String
    @StateObject private var session: BlendPuzzleSession
    @ObservedObject private var retention = RetentionStore.shared
    @Environment(\.dismiss) private var dismiss

    init(fixtureID: String) {
        self.fixtureID = fixtureID
        let fixture = BlendFixtures.fixture(id: fixtureID) ?? BlendFixtures.blendTutorial
        _session = StateObject(wrappedValue: BlendPuzzleSession(fixture: fixture))
    }

    var body: some View {
        ZStack {
            // The Mix Lab is the same game, not a dark flat screen:
            // the delivered studio backdrop (same art as the main
            // stage), with a mild scrim so small white text stays
            // legible over the light pool. Falls back to the equipped
            // background if the art is missing.
            if UIImage(named: "backdrop-studio") != nil {
                Image("backdrop-studio")
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                Color.black.opacity(0.18)
                    .ignoresSafeArea()
            } else {
                RetentionBackground(background: retention.equippedBackground)
            }
            // ScrollView is a safety net, not the layout: the compressed
            // columns fit the 375pt landscape height at first paint, and
            // the win state's taller target column still reaches its
            // Undo/Restart by scrolling.
            // The column headers clipped under the nav bar (the ZStack
            // background ignores the safe area, so the ScrollView's
            // automatic inset does not clear the bar): pad the content
            // by the measured top safe-area inset, so TARGET / YOUR
            // CANVAS / PAINT SUPPLY start below the bar on every device.
            GeometryReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 16) {
                        targetColumn
                        canvasColumn
                        supplyColumn
                    }
                    .padding(12)
                    .padding(.top, proxy.safeAreaInsets.top)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        // The nav bar is translucent over the dark background, so the
        // title had no contrast in light mode: a solid studio-violet
        // bar with dark content scheme (white title) fixes it, and
        // matches the other screens' inline-title pattern.
        .toolbarBackground(Color(hex: Studio.studioViolet), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        // Follow-up (Package C shots): toolbarColorScheme(.dark) did
        // NOT turn the title white in the shipped build — "Mix Lab"
        // still rendered dark-on-dark-purple at head 202f4ca. An
        // explicit principal title item with a white foreground is
        // deterministic, so the title no longer depends on the bar's
        // color-scheme plumbing.
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Mix Lab")
                    .font(.headline)
                    .foregroundColor(.white)
            }
        }
        .onAppear {
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--smoke-blend") {
                session.smokeSetupMidSwirl()
            } else if args.contains("--smoke-blend-settled") {
                session.smokeSetupSettledBlend()
            }
            #endif
        }
    }

    // MARK: - Target + history

    private var targetColumn: some View {
        // Spacing 6, not 8: in the settled win state the column holds
        // header + 150pt stack + Par + stars + message + 3 history
        // lines, and the third record wraps to a second line — at
        // spacing 8 that wrapped line ("the beaker") sat half below
        // the 375pt fold (ci-48564534657 pixels). Five gaps above the
        // history × 2pt reclaimed = 10pt, which puts the wrapped
        // line's bottom ~7pt above the fold at first paint.
        VStack(alignment: .leading, spacing: 6) {
            Text("TARGET · \(session.fixture.modeLabel.uppercased())")
                .font(.caption2.bold())
                .foregroundColor(Color(hex: 0xFFD60A))
            targetStack(colors: session.fixture.target, capacity: session.fixture.canvasCapacity)
                .frame(width: 110, height: 150)
            Text("Par \(session.fixture.par) · \(session.state.actions) actions")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
            if session.won {
                // Stars only: the status message below already reads
                // "Masterpiece!" in the win state, and the duplicate
                // headline pushed the history's third line below the
                // fold on the 375pt screen (Package C shots: "Swirled
                // → Lime ×2" started ~381pt, ~6pt under the fold).
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < session.stars ? "star.fill" : "star")
                            .foregroundColor(.yellow)
                    }
                }
            }
            // V3 §2 — the active lesson replaces the status message
            // (one lesson at a time, with Skip); the message itself wraps
            // instead of truncating. The Mix Lab column is only 150pt
            // wide, so a 66-character lesson needs three lines here —
            // the Skip button sits on its own row so the text gets the
            // full column width instead of truncating mid-sentence.
            if let lesson = session.activeLessonText {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lesson)
                        .font(.caption)
                        .foregroundColor(Color(hex: 0xFFD60A))
                        .lineLimit(3)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Skip") { session.skipLesson() }
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.8))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.15))
                        .clipShape(Capsule())
                }
            } else {
                Text(session.message)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // History only — never the future solution.
            if !session.historyText.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.historyTitle)
                        .font(.caption2.bold())
                        .foregroundColor(.white.opacity(0.6))
                    ForEach(Array(session.historyText.suffix(4).enumerated()), id: \.offset) { _, line in
                        // The record reads in full, never ellipsized:
                        // "Swirled → Lime ×2 in the beaker" wraps to a
                        // second line in this 150pt column instead of
                        // tailing off as "in the b…". The wrap adds a
                        // line, so the column spacing above (6pt) is
                        // what keeps the wrapped second line above the
                        // 375pt fold at first paint — the ScrollView
                        // only covers it by scrolling, which is not
                        // "reads in full" (ci-48564534657 pixels).
                        Text(line)
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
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

    /// Target as chunky glossy pills: one delivered band-glossy image
    /// per unit (bottom→top), in the same 110×150 card as the old flat
    /// column. The pills are the recipe; the working beaker stays one
    /// contiguous wet volume — the mock's contrast. Falls back to a
    /// flat band if a pill image is missing, so the target never
    /// renders empty.
    private func targetStack(colors: [Int], capacity: Int) -> some View {
        let unitH = 150 / CGFloat(max(capacity, 1))
        return VStack(spacing: 0) {
            ForEach(Array(colors.reversed().enumerated()), id: \.offset) { _, colorID in
                if let pill = BatchOne.bandImage(for: colorID) {
                    Image(uiImage: pill)
                        .resizable()
                        .frame(width: 110, height: unitH)
                } else {
                    Rectangle()
                        .fill(Palette.color(id: colorID).swiftUIColor)
                        .frame(width: 110, height: unitH)
                }
            }
            if colors.count < capacity {
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(width: 110, height: unitH * CGFloat(capacity - colors.count))
            }
        }
        .frame(width: 110, height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.35), lineWidth: 1.5))
    }

    /// D6 — the shared SwiftUI run-based liquid column: one contiguous
    /// fill per run (never one pill per unit), with a single top
    /// meniscus + gloss stripe. The target stack and the Mix Lab beaker
    /// both render settled liquid through this view, so the two stacks
    /// agree on the run-length model. `height` is the frame height;
    /// empty space above the fill reads as glass when it is taller
    /// than the fill (target stack); inside the beaker the caller
    /// passes exactly the fill height and draws the surface itself.
    private struct RunLiquidColumnView: View {
        let runs: [PaintCanvasRun]
        let unitHeight: CGFloat
        let width: CGFloat
        let height: CGFloat
        var showSurface: Bool = true
        /// Wet-paint ramp per run id (highlight/body/shadow) — only
        /// the BODY is used for the run fill now (Dec 10 Codex+Claude
        /// pass). The triple stays because callers pass
        /// it and the blended/floor paths still use the highlight and
        /// shadow; custom blends (-1) pass their mixed ramp.
        var rampForID: (Int) -> (highlight: Color, body: Color, shadow: Color) = {
            let c = Palette.color(id: $0)
            return (Color(hex: c.highlightHex), Color(hex: c.hex), Color(hex: c.shadowHex))
        }

        var body: some View {
            let filledH = unitHeight * CGFloat(runs.unitCount)
            return ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    ForEach(Array(runs.enumerated().reversed()), id: \.offset) { _, run in
                        // PaintMaterial field (Dec 11): the same
                        // pixels as the main stage's bands.
                        let ramp = rampForID(run.colorID)
                        MaterialFill(pigment: ramp.body)
                            .frame(height: unitHeight * CGFloat(run.units))
                    }
                    if filledH < height {
                        Rectangle()
                            .fill(Color.white.opacity(0.06))
                            .frame(height: height - filledH)
                    }
                }
                if showSurface, !runs.isEmpty {
                    // Pigmented surface: the top run's surface
                    // color (gloss is baked into the material).
                    Ellipse()
                        .fill(surfaceColor(body: rampForID(runs.last!.colorID).body))
                        .frame(width: width * 0.92, height: max(5, width * 0.05))
                        .offset(y: -filledH + 2)
                }
            }
            .frame(width: width, height: height)
        }
    }

    /// The liquid's clip: the glass tapers (LiquidNode.taperFraction
    /// per side) and the floor is an arc the bottom band hugs
    /// (LiquidNode.floorDipFraction — the Dec 10 magnitude pass: the
    /// old 3% dip did not read). The top edge follows the meniscus
    /// arc, rising `rise` at the walls, so a full beaker's surface is
    /// never clipped flat. `dip` is passed in so it matches the floor
    /// cap exactly.
    private struct TaperedBeakerShape: Shape {
        var rise: CGFloat = 4
        var dip: CGFloat = 0
        func path(in rect: CGRect) -> Path {
            let topInset = rect.width * LiquidNode.taperFraction
            let floorDip = dip > 0 ? dip : rect.width * 0.03
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                           control: CGPoint(x: rect.midX, y: rect.maxY + 2 * floorDip))
            p.addLine(to: CGPoint(x: rect.maxX - topInset, y: rect.minY - rise))
            p.addQuadCurve(to: CGPoint(x: rect.minX + topInset, y: rect.minY - rise),
                           control: CGPoint(x: rect.midX, y: rect.minY + rise))
            p.closeSubpath()
            return p
        }
    }

    /// The liquid's top surface: a lens rising at the walls (the
    /// meniscus climbing the glass), flat at the center. Filled with
    /// the top run's color; the arc below strokes the same curve white.
    private struct MeniscusCapShape: Shape {
        var rise: CGFloat
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                           control: CGPoint(x: rect.midX, y: rect.minY + 2 * rise))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.closeSubpath()
            return p
        }
    }

    private struct MeniscusArcShape: Shape {
        var rise: CGFloat
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                           control: CGPoint(x: rect.midX, y: rect.minY + 2 * rise))
            return p
        }
    }

    // MARK: - Canvas + cup
    //
    // The beaker and the mixing cup sit SIDE BY SIDE (the old stacked
    // beaker 190 + cup 90 + buttons was ~420pt tall in a 375pt screen,
    // which clipped Undo/Restart at the bottom). The row is 190pt tall,
    // so the whole screen fits at first paint.
    private var canvasColumn: some View {
        VStack(spacing: 8) {
            Text("YOUR CANVAS")
                .font(.caption2.bold())
                .foregroundColor(.white.opacity(0.6))
            HStack(alignment: .top, spacing: 12) {
                beakerView(
                    settled: session.state.canvas,
                    mixture: session.state.canvasMixture,
                    blended: nil,
                    capacity: session.fixture.canvasCapacity,
                    width: 130, height: 190)
                if session.fixture.cupCapacity != nil {
                    VStack(spacing: 8) {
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
                            Button("Pour cup →") { session.pourCup() }
                                .buttonStyle(LabButtonStyle(primary: true))
                                .disabled(session.swirling)
                                .accessibilityLabel("Pour cup to canvas, dose \(session.dose)")
                        }
                    }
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
    /// blended result as one uniform fill. The vessel is beaker
    /// v8 v2 (1280×1500 rear+front glass, letterboxed into the frame); the
    /// liquid lives in the glass's measured interior
    /// (BatchOne.beakerInteriorRect), so the paint sits inside the
    /// glass instead of painting over it. The procedural vessel (panel
    /// fill + rim + highlight + floor + ticks) is the fallback when the
    /// image is missing. One free top meniscus and one column gloss
    /// stripe over the liquid, at the real column top (V2 §4.2).
    private func beakerView(settled: [PaintCanvasRun], mixture: [Ingredient],
                            blended: Ingredient?, capacity: Int,
                            width: CGFloat, height: CGFloat) -> some View {
        let useGlass = UIImage(named: "beaker-v8-rear") != nil
        // Displayed glass size (scaledToFit, 0.853-aspect art) and the interior
        // rect inside it. In fallback mode the liquid uses the full
        // frame, exactly as before.
        let interior = BatchOne.beakerInteriorRect()
        let artSize = BatchOne.beakerImageSize
        let dispW = min(width, height * artSize.width / artSize.height)
        let dispH = min(height, width * artSize.height / artSize.width)
        let liquidW = useGlass ? dispW * interior.width : width
        // The glass rim is an ellipse: its front edge sits below the
        // interior top (measured at the rim's centre). Inset the
        // liquid's top by the rim drop + margin, so a full beaker never
        // pokes its square corners above the rim curve.
        let topInset = useGlass ? dispH * 0.03 : 0
        let liquidH = (useGlass ? dispH * interior.height : height) - topInset
        let bottomPad = useGlass ? (height - dispH) / 2 + dispH * interior.minY : 0
        // Fill headroom (Dec 10 Codex+Claude pass, shared with the
        // main stage): the liquid fills only the bottom 0.65 of the
        // interior — the old full-interior unit made a full vessel end
        // at the rim. BatchOne.fillHeadroom is the single source.
        let unitH = liquidH * BatchOne.fillHeadroom / CGFloat(max(capacity, 1))
        let mixtureUnits = mixture.reduce(0) { $0 + $1.units }
        let columnTop = unitH * CGFloat(settled.unitCount + mixtureUnits + (blended?.units ?? 0))
        // Magnitude constants shared with the SpriteKit column
        // (LiquidNode) so both stages match (Dec 10 color lane):
        // meniscus rise 5% of width, floor dip 6% split from the
        // unit height (column shifts down dip/2, bottom band center
        // height = one unit). Floors keep the smaller Mix Lab
        // vessel's curve readable: rise ≥8pt, dip ≥4pt.
        let meniscusRise = max(8, liquidW * LiquidNode.meniscusRiseFraction)
        let floorDip = max(4, liquidW * LiquidNode.floorDipFraction)
        return ZStack(alignment: .bottom) {
            if useGlass {
                // Beaker v8 rear glass behind the liquid; the
                // front glass overlays after the liquid stack
                // (below), never tinted — rim iridescence is
                // fixed art, independent of fill colour.
                Image("beaker-v8-rear")
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
            } else {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(hex: Studio.panel).opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.5), lineWidth: 2))
            }
            // The liquid container: exactly the glass interior, bottom
            // padding lifting it to the interior floor.
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    // Unswirled mixture sits ON TOP of the settled bands:
                    // rounded lobes on a circular path (V2 §6.2) — two
                    // colored clipped lobes moving along circular paths
                    // with increasing diffusion, then interpolating to the
                    // authored blend color over the final 0.2s. At 50% the
                    // lobes are visibly distinct, rounded, and mid-rotation
                    // — never flat stacked rectangles.
                    if !mixture.isEmpty {
                        mixtureLobes(mixture: mixture, unitH: unitH, width: liquidW)
                            .frame(height: unitH * CGFloat(mixtureUnits))
                    }
                    // Blended cup result: a uniform fill of the blend
                    // color with the same cylinder material as the
                    // settled runs (Dec 10 color lane parity).
                    if let blended {
                        let ramp = pigmentRamp(for: blended.colorID)
                        MaterialFill(pigment: ramp.body)
                            .frame(height: unitH * CGFloat(blended.units))
                    }
                    // Settled bands: the shared run column (one fill per
                    // run, no surface of its own — the beaker draws the
                    // single meniscus + gloss at the real column top).
                    // Custom blends (-1) take the computed custom color.
                    RunLiquidColumnView(runs: settled, unitHeight: unitH, width: liquidW,
                                        height: unitH * CGFloat(settled.unitCount),
                                        showSurface: false,
                                        rampForID: { pigmentRamp(for: $0) })
                }
                // Floor-dip split (Dec 10 color lane, same as the
                // main stage): the stack shifts down dip/2 so the
                // clip's floor arc eats into the bottom unit instead
                // of adding a bonus bowl under it — bottom band
                // center height stays one unit. The old floor cap
                // rectangle (body→shadow gradient, full dip tall)
                // made the bottom band ~3× its neighbours.
                .offset(y: floorDip / 2)
                // One free top meniscus at the real column top —
                // the SAME treatment as the main stage's LiquidNode:
                // cap in the top run's surface color (brighter,
                // still pigmented). Gloss is baked per band.
                if columnTop > 0 {
                    if let topID = blended?.colorID ?? settled.last?.colorID {
                        let ramp = pigmentRamp(for: topID)
                        MeniscusCapShape(rise: meniscusRise)
                            .fill(surfaceColor(body: ramp.body))
                            .frame(width: liquidW, height: meniscusRise)
                            .offset(y: -columnTop + floorDip / 2)
                    }
                    MeniscusArcShape(rise: meniscusRise)
                        .stroke(Color.white.opacity(0.35), lineWidth: 2.5)
                        .frame(width: liquidW, height: meniscusRise)
                        .offset(y: -columnTop + floorDip / 2)
                }
            }
            .frame(width: liquidW, height: liquidH)
            // Tapered glass, not a rounded rectangle: the liquid
            // narrows toward the top and hugs the curved floor (locked
            // concept). The clip applies to the liquid area only —
            // before the bottom padding that lifts it to the glass
            // floor — so the taper and floor sit at the right heights.
            .clipShape(TaperedBeakerShape(rise: meniscusRise, dip: floorDip))
            .padding(.bottom, bottomPad)
            if useGlass {
                Image("beaker-v8-front")
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
                    .allowsHitTesting(false)
            }
            // Fallback vessel only: the procedural foreground glass —
            // mouth rim, left highlight, curved floor, warm bottom
            // reflection, unit ticks. The delivered glass bakes all of
            // these, so they stay out of its way.
            if !useGlass {
                Ellipse()
                    .stroke(Color.white.opacity(0.55), lineWidth: 2)
                    .frame(width: width * 0.8, height: 10)
                    .offset(y: -height + 12)
                HStack {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)],
                            startPoint: .top, endPoint: .bottom))
                        .frame(width: 5, height: height - 28)
                        .padding(.leading, 5)
                    Spacer()
                }
                .padding(.vertical, 14)
                Ellipse()
                    .stroke(Color.white.opacity(0.35), lineWidth: 2)
                    .frame(width: width * 0.62, height: height * 0.09)
                Ellipse()
                    .fill(Color(hex: 0xFFD9A0).opacity(0.08))
                    .frame(width: width * 0.5, height: height * 0.05)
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
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .frame(width: width, height: height)
    }

    /// V2 §6.2 — the unswirled mixture as rounded lobes on a circular
    /// path. Each ingredient is one lobe; its angle advances a full turn
    /// as swirlProgress goes 0→1, so at 0.5 the lobes are opposite each
    /// other mid-rotation, and each lobe tumbles as it orbits. Lobes
    /// diffuse (grow + fade) as progress → 1 and interpolate toward the
    /// authored recipe output over the final 0.2s (green for the
    /// tutorial). At rest (progress 0) the lobes sit side by side, still
    /// rounded. Lobes are tall ellipses, not circles, so the mixture
    /// reads as filling the vessel instead of floating in it. The parent
    /// VStack clips to the beaker's rounded rect, so lobes never escape
    /// the glass.
    private func mixtureLobes(mixture: [Ingredient], unitH: CGFloat, width: CGFloat) -> some View {
        let totalUnits = mixture.reduce(0) { $0 + $1.units }
        let height = unitH * CGFloat(max(totalUnits, 1))
        let innerW = width - 16
        let lobeW = min(innerW * 0.46, unitH * 0.9)
        let lobeH = min(height * 0.68, unitH * 1.5)
        let radius = min((innerW - lobeW) / 2, (height - lobeH) / 2) * 0.55
        let progress = session.swirlProgress
        let outputHex = BlendRecipes.match(for: mixture).map { Palette.color(id: $0.outputColorID).hex }
            ?? meanHex(of: mixture)
        return ZStack {
            ForEach(Array(mixture.enumerated()), id: \.offset) { i, ingredient in
                let angle = 2 * Double.pi * (progress + Double(i) / Double(max(mixture.count, 1)))
                let color: Color = {
                    guard progress >= 0.8, let outputHex else {
                        return Palette.color(id: ingredient.colorID).swiftUIColor
                    }
                    let t = (progress - 0.8) / 0.2
                    return lerpedColor(fromHex: Palette.color(id: ingredient.colorID).hex,
                                       toHex: outputHex, t: t)
                }()
                Ellipse()
                    .fill(color)
                    .frame(width: lobeW, height: lobeH)
                    .rotationEffect(.degrees(angle * 180 / Double.pi))
                    .scaleEffect(1 + 0.25 * progress)
                    .opacity(1 - 0.3 * progress)
                    .offset(x: radius * CGFloat(cos(angle)), y: radius * CGFloat(sin(angle)))
            }
        }
        .frame(width: innerW, height: height)
    }

    /// Mean hex of a bag of ingredients (unit-weighted), for the
    /// no-recipe fallback: the lobes blend toward the average of what
    /// went in, never toward an invented color ID.
    private func meanHex(of ingredients: [Ingredient]) -> UInt32? {
        guard !ingredients.isEmpty else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for ingredient in ingredients {
            let hex = Palette.color(id: ingredient.colorID).hex
            let units = Double(ingredient.units)
            r += Double((hex >> 16) & 0xFF) * units
            g += Double((hex >> 8) & 0xFF) * units
            b += Double(hex & 0xFF) * units
            total += units
        }
        guard total > 0 else { return nil }
        return (UInt32(r / total) << 16) | (UInt32(g / total) << 8) | UInt32(b / total)
    }

    /// Linear interpolation between two hex colors (display only — it
    /// never becomes a color ID).
    private func lerpedColor(fromHex: UInt32, toHex: UInt32, t: Double) -> Color {
        let clamped = min(max(t, 0), 1)
        func channel(_ hex: UInt32, _ shift: UInt32) -> Double { Double((hex >> shift) & 0xFF) }
        let r = channel(fromHex, 16) + (channel(toHex, 16) - channel(fromHex, 16)) * clamped
        let g = channel(fromHex, 8) + (channel(toHex, 8) - channel(fromHex, 8)) * clamped
        let b = channel(fromHex, 0) + (channel(toHex, 0) - channel(fromHex, 0)) * clamped
        return Color(red: r / 255, green: g / 255, blue: b / 255)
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

    /// Pigment ramp for a color id: the authored highlight/body/shadow
    /// triple for a palette color; a custom blend (-1) derives the same
    /// ramp from its mixed hex, so blended paint is wet paint too.
    private func pigmentRamp(for colorID: Int) -> (highlight: Color, body: Color, shadow: Color) {
        if colorID == -1 {
            let ramp = Palette.rampHexes(bodyHex: customBlendHex())
            return (Color(hex: ramp.highlight), Color(hex: ramp.body), Color(hex: ramp.shadow))
        }
        let c = Palette.color(id: colorID)
        return (Color(hex: c.highlightHex), Color(hex: c.hex), Color(hex: c.shadowHex))
    }

    /// Unit-weighted mean hex of the custom blend's ingredients — the
    /// same bag customBlendColor() averages, as a hex for the ramp.
    private func customBlendHex() -> UInt32 {
        let ingredients = session.customIngredients.isEmpty
            ? (session.state.cup.isEmpty ? session.state.canvasMixture : session.state.cup)
            : session.customIngredients
        return meanHex(of: ingredients) ?? 0x808080
    }

    // MARK: - Supplies + controls

    private var supplyColumn: some View {
        // Compressed ~44pt (Dec 10 Codex+Claude pass): the PUZZLES
        // picker row sat ~43pt below the fold. VStack spacing 8→4,
        // tiles 56→52 with grid spacing 8→6, rack bottom padding
        // 24→18, picker minHeight 44→40 with vertical padding 4→2.
        // Tiles stay above the 44pt touch floor (52pt).
        VStack(alignment: .leading, spacing: 4) {
            Text("PAINT SUPPLY — TAP TO POUR")
                .font(.caption2.bold())
                .foregroundColor(.white.opacity(0.6))
            // The supplies share one rack background (Studio panel), so
            // the bottles read as one rack, not loose tiles.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 6)], spacing: 6) {
                ForEach(Array(session.fixture.supplies.enumerated()), id: \.offset) { index, supply in
                    let remaining = session.state.supplies[index].units
                    let tileColor = Palette.color(id: supply.colorID)
                    Button { session.pourSupply(index) } label: {
                        VStack(spacing: 2) {
                            Text(tileColor.symbol)
                                .font(.title3)
                            Text(tileColor.name)
                                .font(.caption2.bold())
                                .lineLimit(1)
                            // V3 §3 — actual remaining units; an empty
                            // slot says Empty, never "×0 left".
                            Text(remaining > 0 ? "×\(remaining) left" : "Empty")
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.7))
                        }
                        .foregroundColor(.white)
                        // A soft text shadow: the ramp's light top would
                        // wash out white text on pale pigments (Lemon).
                        .shadow(color: .black.opacity(0.35), radius: 1, x: 0, y: 1)
                        .frame(width: 52, height: 52)
                        // Wet-paint material at FULL opacity (Dec 11):
                        // the tile is a dollop of the same pigment as
                        // the main stage. The old highlight→body→shadow
                        // gradient at 0.85 opacity over the panel
                        // muted every tile to S71–78 against palette
                        // S92–97 (r3 Codex). Empty stays dimmed — that
                        // is the disabled state, not the pigment.
                        .background(
                            MaterialFill(pigment: tileColor.swiftUIColor)
                                .opacity(remaining > 0 ? 1 : 0.25)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white.opacity(0.4), lineWidth: 1))
                    }
                    .disabled(remaining <= 0 || session.swirling)
                    // VoiceOver combines color-name + quantity.
                    .accessibilityLabel("Pour \(tileColor.name), \(remaining > 0 ? "×\(remaining) left" : "empty")")
                }
            }
            // No shelf plank in the Mix Lab rack (Dec 10 color lane):
            // the glass-shelf strip sat in the rack's bottom padding
            // and its bright edge crossed the bottom row's
            // "Empty" / "×N left" text in both Mix Lab captures.
            // The rack gradient alone reads as the rack; the main
            // stage keeps its real shelves under the bottles.
            .padding(EdgeInsets(top: 8, leading: 8, bottom: 10, trailing: 8))
            .background(
                LinearGradient(
                    colors: [Color(hex: Studio.pillTop), Color(hex: Studio.pillBottom)],
                    startPoint: .top, endPoint: .bottom)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
            if session.fixture.doses.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Dose")
                            .font(.caption.bold())
                            .foregroundColor(.white.opacity(0.75))
                        ForEach(session.fixture.doses, id: \.self) { dose in
                            Button("×\(dose)") { session.dose = dose }
                                .buttonStyle(LabButtonStyle(selected: session.dose == dose))
                                // V3 §3 — invalid amounts disabled with a
                                // readable reason, never silently failing.
                                .disabled(session.doseProblem(dose) != nil || session.swirling)
                        }
                    }
                    if let problem = session.doseProblem(session.dose) {
                        Text(problem)
                            .font(.caption2)
                            .foregroundColor(.orange)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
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
                        .disabled(!session.canPourToCup || session.swirling)
                    Button("Canvas") { session.pourToCup = false }
                        .buttonStyle(LabButtonStyle(selected: !session.pourToCup))
                        .disabled(!session.canPourToCanvas || session.swirling)
                }
            }
            // NO Spacer before the picker (Dec 10 Codex+Claude pass,
            // win-state fix): the picker was bottom-aligned to the
            // TALLEST column via a Spacer, so in the win state — where
            // the target column grows tall (stars + Masterpiece +
            // YOUR MOVES) — the picker was pushed below the fold even
            // after the ~44pt compression fixed the normal state. The
            // picker now follows the supply content directly, so it is
            // visible at first paint in both states. In the normal state
            // the supply column is already the tallest, so this changes
            // nothing there.
            // Fixture picker — all three runnable puzzles, always real.
            // A horizontal row of three compact buttons: the old vertical
            // stack (3 × 36pt + header) pushed the column past the
            // 375pt screen and clipped Undo/Restart.
            VStack(alignment: .leading, spacing: 6) {
                Text("PUZZLES")
                    .font(.caption2.bold())
                    .foregroundColor(.white.opacity(0.6))
                HStack(spacing: 6) {
                    ForEach(BlendFixtures.all, id: \.id) { fixture in
                        Button {
                            session.selectFixture(fixture)
                        } label: {
                            VStack(spacing: 2) {
                                Text(fixture.displayName)
                                    .font(.caption2.bold())
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .minimumScaleFactor(0.8)
                                if fixture.id == session.fixture.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundColor(.green)
                                } else {
                                    Image(systemName: "circle")
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.3))
                                }
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(fixture.id == session.fixture.id ? 0.18 : 0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .accessibilityIdentifier("mixlab-\(fixture.id)")
                    }
                }
            }
        }
    }
}

struct LabButtonStyle: ButtonStyle {
    var primary: Bool = false
    var selected: Bool = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            // Plum buttons, shared with the main stage (Studio.plum):
            // the old orange primary did not belong to the palette.
            // Glossy pill chrome: a top white glare over the plum, so
            // the button reads as lit glass, not a flat fill.
            .background(primary ? Color(hex: Studio.plum)
                        : selected ? Color(hex: Studio.plum)
                        : Color.white.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(
                        stops: [.init(color: .white.opacity(0.16), location: 0),
                                .init(color: .white.opacity(0), location: 0.5)],
                        startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            // Disabled amounts/destinations (V3 §3) must LOOK disabled,
            // not just ignore taps.
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
    }
}
