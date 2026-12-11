import SwiftUI
import SpriteKit

struct GameView: View {
    /// DEBUG evidence capture only (--smoke-hide-result): suppresses
    /// the win modal so the result capture shows the completed
    /// beaker. Never set in production launches.
    static let smokeHideResult: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--smoke-hide-result")
        #else
        return false
        #endif
    }()

    let mode: GameMode
    let onNext: (() -> Void)?
    let onLevels: (() -> Void)?

    @StateObject private var engine: PaintEngine
    @State private var scene: PaintScene?
    @State private var showSettings = false
    @State private var showGallery = false
    @State private var showHintOffer = false
    @State private var showExtraPoursOffer = false
    @State private var showHintRefill = false
    @State private var showExtraPoursRefill = false
    @State private var showNoHearts = false
    @State private var transitioning = false
    @State private var adMessage: String?
    @StateObject private var winSettlement = WinSettlement()
    @ObservedObject private var store = StoreManager.shared
    @ObservedObject private var progress = ProgressStore.shared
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
    // Landscape: play field on the left, side panel on the right.
    // The scene sizes itself to the play area, not the whole screen.
    HStack(spacing: 0) {
            GeometryReader { playGeo in
                ZStack {
                    Color(hex: Studio.deepIndigo).ignoresSafeArea()
                    // The strip's height is RESERVED from the SpriteView
                    // frame (Dec 10 Codex+Claude pass): the old overlay
                    // gave the scene the full play-area height while the
                    // bar sat on top of it in the same ZStack, clipping
                    // ~26% of every "YOUR POURS" chip. The scene is now
                    // 339pt tall on an SE (375 − 36) and the strip sits
                    // in normal flow below it — nothing overlaps.
                    VStack(spacing: 0) {
                        if let scene {
                            // Keep the renderer alive; pause scene actions explicitly.
                            // A view created during navigation can initially observe an
                            // inactive phase and otherwise never draw its first frame.
                            SpriteView(scene: scene)
                                .frame(height: playGeo.size.height - PlayBottomStrip.totalHeight)
                                .accessibilityRepresentation {
                                    VStack {
                                        Text("Target, bottom to top: \(bandNames(engine.level.target))")
                                        Text("Your canvas, bottom to top: \(bandNames(engine.canvasColors))")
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
                        // A4d — the bottom control strip: Undo/Hint/+2/
                        // Restart + streak + coins/price + Gallery, in
                        // normal flow below the scene (see above).
                        // Buttons stay in SwiftUI for accessibility.
                        PlayBottomStrip(
                            engine: engine,
                            onUndo: { SoundManager.shared.play(.click); Haptics.tap(); engine.undo() },
                            onHint: {
                                SoundManager.shared.play(.click)
                                Haptics.tap()
                                // MATCH 12 — no hint allowance left: offer a rewarded
                                // refill instead of the payment sheet.
                                if engine.hintsRemaining == 0 {
                                    showHintRefill = true
                                } else if retention.freeHintsRemaining > 0 {
                                    // Package C starter grant: the first 3 hints are
                                    // free — reveal immediately, no coin button, no
                                    // ad gate for the reveal itself. The 1-star cap
                                    // still applies (shown in the hint region).
                                    useFreeHint()
                                } else {
                                    showHintOffer = true
                                }
                            },
                            onExtraPours: {
                                SoundManager.shared.play(.click)
                                Haptics.tap()
                                // MATCH 12 — no +2 allowance left: offer a rewarded
                                // refill instead of the payment sheet.
                                if engine.extraPoursRemaining == 0 {
                                    showExtraPoursRefill = true
                                } else if retention.freeExtraPoursRemaining > 0 {
                                    // Package C starter grant: the first 2 +2 uses
                                    // are free — grant immediately, no coin button,
                                    // no ad gate. Owned refills stay untouched.
                                    useFreeExtraPours()
                                } else if store.extraPoursCount > 0 {
                                    useOwnedRefill()
                                } else {
                                    showExtraPoursOffer = true
                                }
                            },
                            onRestart: { SoundManager.shared.play(.click); Haptics.tap(); engine.restart() }
                        )
                        .accessibilityHidden(engine.showWinOverlay)
                    }
                    VStack(spacing: 0) {
                        hud
                        Spacer(minLength: 0)
                    }
                    .accessibilityHidden(engine.showWinOverlay)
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
                    // Settle the win through the retention layer's single
                    // entry point (MATCH 10). Ladder stars are already
                    // recorded by the engine; coins, streak, chests and
                    // level-ups live here, once per win. The lines go
                    // through WinSettlement (a class) because the closure
                    // cannot mutate the view's @State from a struct capture.
                    engine.onWin = { [weak winSettlement, weak engine, mode] stars in
                        guard let winSettlement, let engine else { return }
                        let outcome = RetentionStore.shared.settleWin(
                            mode: mode, stars: stars, poursUsed: engine.totalPours)
                        winSettlement.lines = outcome.lines
                    }
                    // MATCH 7 — a challenge fail costs 1 heart and breaks
                    // the win streak, then shows the fail sheet.
                    engine.onChallengeFailed = { [weak winSettlement] in
                        guard let winSettlement else { return }
                        RetentionStore.shared.noteChallengeLoss()
                        winSettlement.heartAdFailed = false
                        winSettlement.challengeFailed = true
                    }
                    // MATCH 7 — entering a challenge level needs a heart.
                    if engine.isChallenge && RetentionStore.shared.challengeHearts == 0 {
                        showNoHearts = true
                    }
                    if scene == nil {
                        // The scene is sized to the play area MINUS the
                        // bottom strip (see above): the strip's 36pt is
                        // reserved, never overlaid.
                        let s = PaintScene(size: CGSize(width: playGeo.size.width,
                                                        height: playGeo.size.height - PlayBottomStrip.totalHeight),
                                           engine: engine)
                        s.scaleMode = .resizeFill
                        s.reduceMotion = reduceMotion
                        engine.onEvent = { [weak s] event in s?.handle(event) }
                        scene = s
                    }
                }
                // MATCH 7 — no hearts left on a challenge level: watch an
                // ad for +1, or go back. Attached here (not the root) so
                // it never competes with the root's payment alerts.
                .alert("No Hearts", isPresented: $showNoHearts) {
                    Button("Watch Ad for +1 Heart") {
                        AdsManager.shared.showRewarded { earned in
                            if earned {
                                _ = retention.grantChallengeHeart()
                            } else {
                                adMessage = "No ad available — try again later."
                            }
                        }
                    }
                    Button("Back to Levels", role: .cancel) { returnToLevels() }
                } message: {
                    Text("No hearts — next heart in \(retention.minutesUntilNextHeart ?? 30) min. Watch an ad for +1 heart now, or play another level.")
                }
                // MATCH 12 — allowance refills, optional and never required.
                .alert("Out of Hints", isPresented: $showHintRefill) {
                    Button("Watch Ad for +1 Hint") {
                        AdsManager.shared.showRewarded { earned in
                            if earned {
                                engine.refillHintAllowance()
                            } else {
                                adMessage = "No ad available — try again later."
                            }
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Out of hints for this level — watch an ad for +1 hint (free, optional), or Undo/Restart for free.")
                }
                .alert("Out of +2 Pours", isPresented: $showExtraPoursRefill) {
                    Button("Watch Ad for +1") {
                        AdsManager.shared.showRewarded { earned in
                            if earned {
                                engine.refillExtraPoursAllowance()
                            } else {
                                adMessage = "No ad available — try again later."
                            }
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Out of +2 pours for this level — watch an ad for +1 (free, optional), or Undo/Restart for free.")
                }
            }
            PlaySidePanel(engine: engine)
            .accessibilityHidden(engine.showWinOverlay)
        }
        // The side panel floats (inset from the screen edges): the gaps
        // around it must read as the studio wall, not the window's
        // white. deepIndigo is the V2 background top and the play
        // area's own base, so the whole screen has one violet base.
        .background(Color(hex: Studio.deepIndigo).ignoresSafeArea())
        .overlay {
            // DEBUG evidence capture (Dec 10 color lane): the
            // --smoke-hide-result launch suppresses the win modal so
            // result.png shows the completed beaker unobscured; the
            // modal gets its own capture (result-modal.png) without
            // the flag. Production builds never suppress it.
            if engine.showWinOverlay, !Self.smokeHideResult {
                winOverlay
            }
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
                winSettlement.lines = []
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: Binding(get: { winSettlement.challengeFailed },
                                    set: { winSettlement.challengeFailed = $0 })) {
            challengeFailSheet
        }
        .alert("Paint help", isPresented: Binding(get: { adMessage != nil }, set: { if !$0 { adMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(adMessage ?? "") }
        // Package C — the paid Hint/+2 alerts below only appear once the
        // starter grant is used up (freeHintsRemaining /
        // freeExtraPoursRemaining == 0). While the grant lasts, the tap
        // reveals/grants immediately with no alert at all.
        .alert("Reveal Next Band?", isPresented: $showHintOffer) {
            Button(store.removeAds ? "Reveal Hint" : "Watch Ad") {
                // MATCH 12 — a hint costs 1 allowance in addition to the
                // payment (ad or coins). Consume it up front; the hint
                // itself still reveals even if no ad was available.
                guard engine.useHintAllowance() else { showHintRefill = true; return }
                AdsManager.shared.showRewarded { _ in
                    _ = engine.revealHint()
                }
            }
            Button("Hint — 15 coins (\(retention.coins))") {
                guard engine.useHintAllowance() else { showHintRefill = true; return }
                if retention.spendCoins(CoinRules.hintCost) {
                    _ = engine.revealHint()
                } else {
                    engine.refillHintAllowance()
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
                // MATCH 12 — +2 costs 1 allowance in addition to the
                // payment. Refund it when no reward was earned.
                guard engine.useExtraPoursAllowance() else { showExtraPoursRefill = true; return }
                AdsManager.shared.showRewarded { earned in
                    if earned { engine.addPours(2) }
                    else {
                        engine.refillExtraPoursAllowance()
                        adMessage = "No reward was earned. You can always Undo or Restart for free."
                    }
                }
            }
            Button("+2 Pours — 20 coins (\(retention.coins))") {
                guard engine.useExtraPoursAllowance() else { showExtraPoursRefill = true; return }
                if retention.spendCoins(CoinRules.extraPoursCost) {
                    engine.addPours(2)
                } else {
                    engine.refillExtraPoursAllowance()
                    adMessage = "Not enough coins — you have \(retention.coins). Win levels to earn more."
                }
            }
            Button("Get More") { showSettings = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(store.removeAds
                 ? "Get +2 pours without an ad, or spend 20 earned coins."
                 : "Watch a short ad for +2 free pours, spend 20 earned coins, or grab a 10-pack in Settings.")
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
        guard engine.useExtraPoursAllowance() else { showExtraPoursRefill = true; return }
        if store.consumeExtraPours() {
            engine.addPours(StoreManager.poursPerRefill)
        } else {
            engine.refillExtraPoursAllowance()
            adMessage = store.lastError ?? "Your refill could not be used. Please open Settings and retry."
        }
    }

    /// Package C starter grant — free Hint: consume one per-attempt
    /// allowance AND one free grant use, then reveal immediately. A
    /// failed reveal refunds both, so a failed tap never eats the grant.
    private func useFreeHint() {
        guard engine.useHintAllowance() else { showHintRefill = true; return }
        guard retention.useFreeHint() else {
            engine.refillHintAllowance()
            showHintOffer = true
            return
        }
        if engine.revealHint() == nil {
            engine.refillHintAllowance()
            retention.refundFreeHint()
        }
    }

    /// Package C starter grant — free +2: consume one per-attempt
    /// allowance AND one free grant use, then grant +2 pours
    /// immediately. A failed grant refunds both.
    private func useFreeExtraPours() {
        guard engine.useExtraPoursAllowance() else { showExtraPoursRefill = true; return }
        guard retention.useFreeExtraPours() else {
            engine.refillExtraPoursAllowance()
            showExtraPoursOffer = true
            return
        }
        if !engine.addPours(2) {
            engine.refillExtraPoursAllowance()
            retention.refundFreeExtraPours()
            adMessage = "Couldn't add pours right now — Undo or Restart for free."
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
                    .background(
                        Circle().fill(LinearGradient(
                            colors: [.white.opacity(0.22), .white.opacity(0.08)],
                            startPoint: .top, endPoint: .bottom))
                    )
                    .overlay(
                        Circle().trim(from: 0.5, to: 1.0)
                            .stroke(Color.white.opacity(0.35), lineWidth: 1.5)
                            .allowsHitTesting(false)
                    )
                    .clipShape(Circle())
            }
            .accessibilityLabel("Back to levels")
            Spacer()
            VStack(spacing: 2) {
                Text(engine.displayTitle)
                    .font(.headline)
                    .foregroundColor(.white)
                // V3 §2 — while a first-time lesson is active it replaces
                // the subtitle line (same height, so the lesson never
                // covers the scene). When no lesson is active there is
                // NO subtitle: the counts were a second copy of the
                // progress (the history strip's status line is the
                // single source), and the duplicated line is dropped.
                if let lesson = engine.activeLessonText {
                    HStack(spacing: 6) {
                        Text(lesson)
                            .font(.caption)
                            .foregroundColor(Color(hex: 0xFFD60A))
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .multilineTextAlignment(.center)
                        Button("Skip") { engine.skipLesson() }
                            .font(.caption2.bold())
                            .foregroundColor(.white.opacity(0.8))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.white.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
                // Hearts + hard-limit pours live in the side panel's
                // quest card on challenge levels: this HUD line sat on
                // top of the scene's "YOUR CANVAS" label.
            }
            // The title rides in a real gradient capsule (glossy pill
            // chrome, same as the side panel), not bare text on the
            // scene.
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(
                Capsule().fill(LinearGradient(
                    colors: [Color(hex: Studio.pillTop), Color(hex: Studio.pillBottom)],
                    startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)
            )
            .overlay(
                Capsule().fill(LinearGradient(
                    stops: [.init(color: .white.opacity(0.12), location: 0),
                            .init(color: .white.opacity(0), location: 0.5)],
                    startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
            )
            .overlay(
                Capsule().stroke(Color(hex: Studio.panelEdge).opacity(0.6), lineWidth: 1)
                .allowsHitTesting(false)
            )
            Spacer()
            Button {
                SoundManager.shared.play(.click)
                Haptics.tap()
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle().fill(LinearGradient(
                            colors: [.white.opacity(0.22), .white.opacity(0.08)],
                            startPoint: .top, endPoint: .bottom))
                    )
                    .overlay(
                        Circle().trim(from: 0.5, to: 1.0)
                            .stroke(Color.white.opacity(0.35), lineWidth: 1.5)
                            .allowsHitTesting(false)
                    )
                    .clipShape(Circle())
            }
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    // MARK: - Challenge fail sheet (MATCH 7)

    /// "Challenge failed — out of pours." Retry is free — it costs no
    /// extra heart beyond the one lost on the fail. With 0 hearts left,
    /// Retry is replaced by the refill offer (ad +1, or wait for the
    /// timer); the sheet stays up so the Retry button appears as soon as
    /// a heart lands.
    private var challengeFailSheet: some View {
        NavigationStack {
            ZStack {
                Color(hex: Studio.panel).ignoresSafeArea()
                VStack(spacing: 16) {
                    Text("Challenge failed — out of pours.")
                        .font(.title3.bold())
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Text("You lost 1 heart. \(retention.challengeHearts) \(retention.challengeHearts == 1 ? "heart" : "hearts") left.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                    VStack(spacing: 12) {
                        if retention.challengeHearts > 0 {
                            Button("Retry") {
                                winSettlement.challengeFailed = false
                                engine.restart()
                            }
                            .buttonStyle(WinButtonStyle(primary: true))
                            Text("Retry is free — no extra heart.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                        } else {
                            Button("Watch Ad for +1 Heart") {
                                AdsManager.shared.showRewarded { earned in
                                    if earned {
                                        _ = retention.grantChallengeHeart()
                                    } else {
                                        winSettlement.heartAdFailed = true
                                    }
                                }
                            }
                            .buttonStyle(WinButtonStyle(primary: true))
                            if winSettlement.heartAdFailed {
                                Text("No ad available — try again later.")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                            Text("Next heart in \(retention.minutesUntilNextHeart ?? 30) min.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                        }
                        Button("Leave") {
                            winSettlement.challengeFailed = false
                            returnToLevels()
                        }
                        .buttonStyle(WinButtonStyle())
                    }
                }
                .padding(28)
            }
            .navigationTitle("Challenge Failed")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Win overlay

    private var winOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 8) {
                Text("Masterpiece!")
                    .font(.title.bold())
                    .foregroundColor(.white)
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < engine.lastStars ? "star.fill" : "star")
                            .font(.system(size: 28))
                            .foregroundColor(.yellow)
                    }
                }
                // D5(ii) — the win overlay shows total taps including
                // undone ones: that is the number the stars were graded
                // on, so "Pours N · Par N" stays truthful under the rule.
                Text("Pours: \(engine.totalPours) · Par: \(engine.par)")
                    .foregroundColor(.white.opacity(0.8))
                // V3 §2/§6 — the completion screen teaches what was
                // earned and what's next: Gallery count, palette rank,
                // artworks to the next rank. Unique completed artworks
                // only; replays never inflate it.
                Text("Gallery \(completedArtworks)/50 · Palette rank: \(PaletteRank.title(forCompleted: completedArtworks)) · \(nextRankText)")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if engine.activeLessonID == "complete-first" {
                    Text("Artwork saved to your Gallery.")
                        .font(.subheadline.bold())
                        .foregroundColor(Color(hex: 0xFFD60A))
                }
                if !winSettlement.lines.isEmpty {
                    VStack(spacing: 4) {
                        Text(winSettlement.lines[0])
                            .font(.headline)
                            .foregroundColor(Color(hex: 0xFFD60A))
                        ForEach(Array(winSettlement.lines.dropFirst().enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.85))
                                .multilineTextAlignment(.center)
                        }
                    }
                    .accessibilityIdentifier("win-coins")
                }
                // Four actions in a 2×2 grid: a single column of four
                // buttons plus the new Gallery line pushed the overlay
                // past the 375pt landscape height (title clipped at top,
                // Levels below the fold). Two rows fit with room to spare.
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        if onNext != nil {
                            Button("Next artwork") {
                                guard !transitioning else { return }
                                transitioning = true
                                SoundManager.shared.play(.click)
                                engine.completeActiveLesson()
                                AdsManager.shared.showInterstitialIfDue { onNext?() }
                            }
                            .buttonStyle(WinButtonStyle(primary: true))
                            // The UI test taps "Next": keep the identifier.
                            .accessibilityIdentifier("Next")
                            .frame(maxWidth: .infinity)
                        }
                        Button("Replay") {
                            engine.completeActiveLesson()
                            engine.restart()
                        }
                        .buttonStyle(WinButtonStyle())
                        .frame(maxWidth: .infinity)
                    }
                    HStack(spacing: 8) {
                        Button("Gallery") {
                            engine.completeActiveLesson()
                            showGallery = true
                        }
                        .buttonStyle(WinButtonStyle())
                        .frame(maxWidth: .infinity)
                        Button("Levels") {
                            guard !transitioning else { return }
                            transitioning = true
                            SoundManager.shared.play(.click)
                            engine.completeActiveLesson()
                            AdsManager.shared.showInterstitialIfDue { returnToLevels() }
                        }
                        .buttonStyle(WinButtonStyle())
                        .frame(maxWidth: .infinity)
                    }
                }
                .disabled(transitioning)
            }
            .padding(20)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color(hex: Studio.panel)))
            .padding(.horizontal, 40)
        }
        .transition(.scale.combined(with: .opacity))
        .sheet(isPresented: $showGallery) { GallerySheet() }
    }

    /// Unique completed artworks (a level counts once, however often it
    /// is replayed) — the Gallery count and the palette-rank input.
    private var completedArtworks: Int {
        (0..<PaintLevelGenerator.totalLevels).filter { progress.stars(for: $0) > 0 }.count
    }

    private var nextRankText: String {
        if let next = PaletteRank.milestones.first(where: { $0.completed > completedArtworks }) {
            return "\(next.completed - completedArtworks) artworks to next rank"
        }
        return "Master Painter — top rank"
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

/// Holds the win-settlement lines (and the challenge-fail sheet state)
/// so the engine's onWin/onChallengeFailed closures — which cannot mutate
/// a struct view's @State — can still update the live overlays.
final class WinSettlement: ObservableObject {
    @Published var lines: [String] = []
    @Published var challengeFailed = false
    @Published var heartAdFailed = false
}
