import SwiftUI
import SpriteKit

struct GameView: View {
    let mode: GameMode
    let onNext: (() -> Void)?
    let onLevels: (() -> Void)?

    @StateObject private var engine: PaintEngine
    @State private var scene: PaintScene?
    @State private var showSettings = false
    @State private var showOutOfPours = false
    @State private var showHintOffer = false
    @State private var showExtraPoursOffer = false
    @State private var transitioning = false
    @State private var adMessage: String?
    @StateObject private var winSettlement = WinSettlement()
    @ObservedObject private var store = StoreManager.shared
    @ObservedObject private var retention = RetentionStore.shared
    @ObservedObject private var ads = AdsManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(mode: GameMode, onNext: (() -> Void)? = nil, onLevels: (() -> Void)? = nil) {
        self.mode = mode
        self.onNext = onNext
        self.onLevels = onLevels
        _engine = StateObject(wrappedValue: PaintEngine(mode: mode))
    }

    init(levelIndex: Int, onNext: (() -> Void)? = nil, onLevels: (() -> Void)? = nil) {
        self.init(mode: .ladder(index: levelIndex), onNext: onNext, onLevels: onLevels)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x17102E).ignoresSafeArea()
                if let scene {
                    // Keep the renderer alive; pause scene actions explicitly.
                    // A view created during navigation can initially observe an
                    // inactive phase and otherwise never draw its first frame.
                    SpriteView(scene: scene)
                        .accessibilityRepresentation {
                            VStack {
                                Text("Target, bottom to top: \(bandNames(engine.level.target))")
                                Text("Your canvas, bottom to top: \(bandNames(engine.canvas))")
                                ForEach(engine.level.supplyColors.indices, id: \.self) { i in
                                    Button("Pour \(Palette.color(id: engine.level.supplyColors[i]).name), color \(engine.level.supplyColors[i] + 1)") {
                                        engine.tapSupply(i)
                                    }
                                    .disabled(engine.busy || engine.won)
                                }
                            }
                        }
                        .accessibilityHidden(engine.showWinOverlay)
                }
                VStack(spacing: 0) {
                    hud
                    Spacer(minLength: 0)
                    if !engine.hintText.isEmpty {
                        Text(engine.hintText).font(.caption).foregroundColor(.white)
                            .padding(6).background(.black.opacity(0.7))
                    } else if (engine.outOfPours || engine.canvas.count == canvasCapacity) && !engine.won {
                        Text("Canvas full — Undo to correct a band, or Restart.")
                            .font(.caption).foregroundColor(.white).padding(6)
                    }
                    bottomBar
                }
                .accessibilityHidden(engine.showWinOverlay)
                if engine.showWinOverlay {
                    winOverlay
                }
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ui-regression") {
                    Text("Game test state").font(.system(size: 1)).opacity(0.1)
                        .accessibilityIdentifier("game-probe")
                        .accessibilityValue(scene?.uiProbe ?? "{}")
                        .allowsHitTesting(false)
                }
                #endif
            }
            .onAppear {
                SoundManager.shared.enabled = ProgressStore.shared.soundEnabled
                // Settle the win through the retention layer. Ladder stars
                // are already recorded by the engine; coins/XP and the
                // daily/endless records live here, once per win. The text
                // goes through WinSettlement (a class) because the closure
                // cannot mutate the view's @State from a struct capture.
                engine.onWin = { [weak winSettlement, mode] stars in
                    guard let winSettlement else { return }
                    switch mode {
                    case .ladder:
                        let coins = RetentionStore.shared.recordLadderWin(stars: stars)
                        winSettlement.text = "+\(coins) coins"
                    case .daily(let date):
                        let outcome = RetentionStore.shared.recordDailyWin(date: date, stars: stars)
                        if outcome.alreadyDone {
                            winSettlement.text = "Already claimed today"
                        } else if outcome.milestoneBonus > 0 {
                            winSettlement.text = "+\(outcome.coinsEarned) coins · \(outcome.streak)-day streak! (+\(outcome.milestoneBonus) milestone)"
                        } else {
                            winSettlement.text = "+\(outcome.coinsEarned) coins · \(outcome.streak)-day streak"
                        }
                    case .endless(let number):
                        let coins = RetentionStore.shared.recordEndlessWin(number: number, stars: stars)
                        winSettlement.text = "+\(coins) coins · streak \(RetentionStore.shared.endlessCurrentStreak)"
                    }
                }
                if scene == nil {
                    let s = PaintScene(size: geo.size, engine: engine)
                    s.scaleMode = .resizeFill
                    s.reduceMotion = reduceMotion
                    engine.onEvent = { [weak s] event in s?.handle(event) }
                    scene = s
                }
                if engine.outOfPours { showOutOfPours = true }
            }
            .onDisappear {
                // Leaving an endless run unfinished breaks the endless streak.
                if case .endless = mode, !engine.won {
                    RetentionStore.shared.noteEndlessAbandoned()
                }
            }
            .onChange(of: showSettings) { _, _ in syncScenePause() }
            .onChange(of: ads.presentingAd) { _, _ in syncScenePause() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                scene?.isPaused = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                syncScenePause()
            }
            .onChange(of: reduceMotion) { _, value in scene?.reduceMotion = value }
            .onChange(of: engine.won) { _, won in
                if won {
                    AdsManager.shared.recordLevelCompleted()
                } else {
                    winSettlement.text = ""
                }
            }
            .onChange(of: engine.outOfPours) { _, out in
                if out { showOutOfPours = true }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .alert("Paint help", isPresented: Binding(get: { adMessage != nil }, set: { if !$0 { adMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(adMessage ?? "") }
            .alert("Out of Pours", isPresented: $showOutOfPours) {
                Button(store.removeAds ? "Get +2 Pours" : "Watch Ad (+2 Pours)") {
                    AdsManager.shared.showRewarded { earned in
                        if earned { engine.addPours(2) }
                        else { adMessage = "No reward was earned. You can always Undo or Restart for free." }
                    }
                }
                Button("+2 Pours — 20 coins (\(retention.coins))") {
                    if retention.spendCoins(CoinRules.extraPoursCost) {
                        engine.addPours(2)
                    } else {
                        adMessage = "Not enough coins — you have \(retention.coins). Win levels to earn more."
                    }
                }
                if store.extraPoursCount > 0 {
                    Button("Use Extra Pours (\(store.extraPoursCount))") {
                        useOwnedRefill()
                    }
                } else {
                    Button("Get More") { showSettings = true }
                }
                Button("Restart Level") { engine.restart() }
                Button("Undo Last Pour") { engine.undo() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(store.removeAds
                     ? "Get +2 pours without an ad, or Undo or Restart for free. Extra pours do not remove incorrect paint."
                     : "Watch a short ad for +2 pours, use a refill, or Undo or Restart for free. Extra pours do not remove incorrect paint.")
            }
            .alert("Reveal Next Band?", isPresented: $showHintOffer) {
                Button(store.removeAds ? "Reveal Hint" : "Watch Ad") {
                    AdsManager.shared.showRewarded { _ in
                        // Graceful offline: the hint still reveals if no ad
                        // was available, and it always counts against stars.
                        _ = engine.revealHint()
                    }
                }
                Button("Hint — 15 coins (\(retention.coins))") {
                    if retention.spendCoins(CoinRules.hintCost) {
                        _ = engine.revealHint()
                    } else {
                        adMessage = "Not enough coins — you have \(retention.coins). Win levels to earn more."
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(store.removeAds
                     ? "Reveal the next band or which band to undo. Using a hint caps this level at 1 star."
                     : "Watch a short ad to reveal the next band or which band to undo, or spend 15 earned coins. Using a hint caps this level at 1 star.")
            }
            .alert("No Extra Pours", isPresented: $showExtraPoursOffer) {
                Button(store.removeAds ? "Get +2 Pours" : "Watch Ad (+2 Pours)") {
                    AdsManager.shared.showRewarded { earned in
                        if earned { engine.addPours(2) }
                        else { adMessage = "No reward was earned. You can always Undo or Restart for free." }
                    }
                }
                Button("+2 Pours — 20 coins (\(retention.coins))") {
                    if retention.spendCoins(CoinRules.extraPoursCost) {
                        engine.addPours(2)
                    } else {
                        adMessage = "Not enough coins — you have \(retention.coins). Win levels to earn more."
                    }
                }
                Button("Get More") { showSettings = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(store.removeAds
                     ? "Get +2 pours without an ad, or spend 20 earned coins. Using extra pours caps this level at 1 star."
                     : "Watch a short ad for +2 free pours, spend 20 earned coins, or grab a 10-pack in Settings. Using extra pours caps this level at 1 star.")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func bandNames(_ colors: [Int]) -> String {
        colors.isEmpty ? "Empty" : colors.map { "\(Palette.color(id: $0).name), color \($0 + 1)" }.joined(separator: ", ")
    }

    private func returnToLevels() {
        if let onLevels { onLevels() } else { dismiss() }
    }

    private func syncScenePause() {
        scene?.isPaused = showSettings || ads.presentingAd || UIApplication.shared.applicationState != .active
    }

    private func useOwnedRefill() {
        guard !engine.busy, engine.canAddPours(StoreManager.poursPerRefill) else { return }
        if store.consumeExtraPours() {
            engine.addPours(StoreManager.poursPerRefill)
        } else {
            adMessage = store.lastError ?? "Your refill could not be used. Please open Settings and retry."
        }
    }

    // MARK: - HUD

    private var hud: some View {
        HStack {
            Button {
                SoundManager.shared.play(.click)
                Haptics.tap()
                returnToLevels()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title2.bold())
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.15))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Back to levels")
            Spacer()
            VStack(spacing: 2) {
                Text(engine.displayTitle)
                    .font(.headline)
                    .foregroundColor(.white)
                Text("\(engine.poursLeft) pours left · Par \(engine.par)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
            }
            Spacer()
            CoinPill(coins: retention.coins)
            Button {
                SoundManager.shared.play(.click)
                Haptics.tap()
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.15))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    // MARK: - Bottom controls

    private var bottomBar: some View {
        HStack(spacing: 8) {
            controlButton(icon: "arrow.uturn.backward", label: "Undo",
                          disabled: !engine.canUndo) { engine.undo() }
            controlButton(icon: "lightbulb.fill", label: "Hint",
                          disabled: engine.busy || engine.won) { showHintOffer = true }
            extraPoursButton
            controlButton(icon: "arrow.counterclockwise", label: "Restart",
                          disabled: engine.busy || engine.won) { engine.restart() }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    /// Extra Pours booster: uses an owned refill (+2 pours), or offers a
    /// rewarded ad / the store when empty. Never a dead button.
    private var extraPoursButton: some View {
        let disabled = engine.busy || engine.won
        return Button {
            SoundManager.shared.play(.click)
            Haptics.tap()
            if store.extraPoursCount > 0 {
                useOwnedRefill()
            } else {
                showExtraPoursOffer = true
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 4) {
                    Image(systemName: "drop.fill").font(.title2.bold())
                    Text("+2 Pours").font(.caption.bold())
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Color.white.opacity(disabled ? 0.06 : 0.16))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .opacity(disabled ? 0.45 : 1)
                if store.extraPoursCount > 0 {
                    Text("\(store.extraPoursCount)")
                        .font(.caption2.bold())
                        .foregroundColor(Color(hex: 0x2B1B4D))
                        .padding(6)
                        .background(Color(hex: 0xFFD60A))
                        .clipShape(Circle())
                        .offset(x: 8, y: -8)
                }
            }
        }
        .disabled(disabled)
    }

    private func controlButton(icon: String, label: String, disabled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title2.bold())
                Text(label).font(.caption.bold())
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color.white.opacity(disabled ? 0.06 : 0.16))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .opacity(disabled ? 0.45 : 1)
        }
        .disabled(disabled)
    }

    // MARK: - Win overlay

    private var winOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Masterpiece!")
                    .font(.largeTitle.bold())
                    .foregroundColor(.white)
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < engine.lastStars ? "star.fill" : "star")
                            .font(.system(size: 40))
                            .foregroundColor(.yellow)
                    }
                }
                Text("Pours: \(engine.poursUsed) · Par: \(engine.par)")
                    .foregroundColor(.white.opacity(0.8))
                if !winSettlement.text.isEmpty {
                    Text(winSettlement.text)
                        .font(.headline)
                        .foregroundColor(Color(hex: 0xFFD60A))
                        .accessibilityIdentifier("win-coins")
                }
                VStack(spacing: 12) {
                    Button("Replay") { engine.restart() }
                        .buttonStyle(WinButtonStyle())
                    if onNext != nil {
                        Button("Next") {
                            guard !transitioning else { return }
                            transitioning = true
                            SoundManager.shared.play(.click)
                            AdsManager.shared.showInterstitialIfDue { onNext?() }
                        }
                        .buttonStyle(WinButtonStyle(primary: true))
                    }
                    Button("Levels") {
                        guard !transitioning else { return }
                        transitioning = true
                        SoundManager.shared.play(.click)
                        AdsManager.shared.showInterstitialIfDue { returnToLevels() }
                    }
                    .buttonStyle(WinButtonStyle())
                }
                .disabled(transitioning)
            }
            .padding(28)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0x2B1B4D)))
            .padding(.horizontal, 40)
        }
        .transition(.scale.combined(with: .opacity))
    }
}

struct WinButtonStyle: ButtonStyle {
    var primary: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(primary ? Color(hex: 0xFF8A00) : Color.white.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

/// Holds the win-settlement line ("+20 coins · 3-day streak") so the
/// engine's onWin closure — which cannot mutate a struct view's @State —
/// can still update the live win overlay.
final class WinSettlement: ObservableObject {
    @Published var text = ""
}
