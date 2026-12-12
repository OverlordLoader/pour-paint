import SwiftUI

enum Route: Hashable {
    case levels
    case game(Int)
    case daily
    case dailyGame
    case rewards
    case shop
    case endlessHub
    case endlessGame(Int)
    case stats
    /// Mix Lab fixture (v2 spec §6.3): "pp_blend_tutorial",
    /// "pp_inventory_advanced" or "pp_density_12".
    case blendLab(String)
    /// Package C screens.
    case weeklyRace
    case codex
    case achievements
}

struct ContentView: View {
    @State private var path: [Route] = []
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var retention = RetentionStore.shared
    @State private var showHowTo = false
    @State private var showSettings = false
    @State private var soundOn = ProgressStore.shared.soundEnabled

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        // Hermetic UI tests: the smoke launches run first on the same
        // simulator and persist state (UserDefaults + retention file) —
        // --smoke-unlock-all left level 50 "won", so the endless-locked
        // assertion failed. Reset first, before any smoke handling.
        if args.contains("--ui-reset") {
            ProgressStore.shared.resetAll()
            RetentionStore.shared.resetAll()
            AdsManager.shared.resetAdCountersForTests()
            LessonStore.shared.resetAll()
        }
        if args.contains("--smoke-unlock-all") {
            ProgressStore.shared.debugUnlockAll()
        }
        // Deterministic reference scenario (Dec 10 Codex+Claude pass):
        // --smoke-reference makes every generated level the concept's
        // recipe (6 supplies 3×2, target [4,0,3,4,5,2]) so the pour
        // and settled captures are judged against the same state the
        // locked concept shows — not Level 50's 8-supply state. Set
        // here, before any GameView creates its engine.
        if args.contains("--smoke-reference") {
            PaintLevelGenerator.debugReferenceLevel = true
        }
        // Package C seeding (DEBUG only, never production): exhaust the
        // starter grant for the paid-state capture; record today's daily
        // win for the share-card capture; seed the race/Codex/
        // achievements captures with mid-progress state.
        if args.contains("--smoke-pricing-paid") {
            RetentionStore.shared.debugExhaustFreeGrants()
        }
        if args.contains("--smoke-daily-done") {
            _ = RetentionStore.shared.recordDailyWin(date: Date(), stars: 3)
        }
        if args.contains("--smoke-weekly-race") || args.contains("--smoke-codex")
            || args.contains("--smoke-achievements") {
            RetentionStore.shared.debugSeedPackageC()
        }
        if let position = args.firstIndex(of: "--smoke-level"),
           args.indices.contains(position + 1),
           let level = Int(args[position + 1]),
           (0..<PaintLevelGenerator.totalLevels).contains(level) {
            _path = State(initialValue: [.levels, .game(level)])
        } else if args.contains("--smoke-blend") || args.contains("--smoke-blend-settled") {
            _path = State(initialValue: [.blendLab(BlendFixtures.blendTutorial.id)])
        } else if args.contains("--smoke-density") {
            _path = State(initialValue: [.blendLab(BlendFixtures.density12.id)])
        } else if args.contains("--smoke-inventory") {
            _path = State(initialValue: [.blendLab(BlendFixtures.inventoryAdvanced.id)])
        } else if args.contains("--smoke-daily") {
            _path = State(initialValue: [.daily])
        } else if args.contains("--smoke-rewards") {
            _path = State(initialValue: [.rewards])
        } else if args.contains("--smoke-shop") {
            _path = State(initialValue: [.shop])
        } else if args.contains("--smoke-endless") {
            _path = State(initialValue: [.levels, .endlessHub])
        } else if args.contains("--smoke-endless-game") {
            _path = State(initialValue: [.levels, .endlessGame(1)])
        } else if args.contains("--smoke-stats") {
            _path = State(initialValue: [.stats])
        } else if args.contains("--smoke-weekly-race") {
            _path = State(initialValue: [.levels, .weeklyRace])
        } else if args.contains("--smoke-codex") {
            _path = State(initialValue: [.levels, .codex])
        } else if args.contains("--smoke-achievements") {
            _path = State(initialValue: [.levels, .achievements])
        }
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                RetentionBackground(background: retention.equippedBackground)
                // Landscape: title + Play on the left, daily card +
                // shortcuts on the right, instead of one tall column.
                HStack(spacing: 28) {
                    VStack(spacing: 18) {
                        Spacer()
                        TitleArtView()
                        Text("Pour Paint")
                            .font(.system(size: 56, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                        Text("Study the target. Pour the masterpiece.")
                            .foregroundColor(.white.opacity(0.75))
                        Button {
                            SoundManager.shared.play(.click)
                            Haptics.tap()
                            path.append(.levels)
                        } label: {
                            Text("Play")
                                .font(.title2.bold())
                                .foregroundColor(Color(hex: Studio.panel))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(Color(hex: 0xFFD60A))
                                .clipShape(RoundedRectangle(cornerRadius: 20))
                        }
                        Spacer()
                    }
                    .frame(maxWidth: 300)
                    VStack(spacing: 16) {
                        Spacer()
                        Button {
                            SoundManager.shared.play(.click)
                            Haptics.tap()
                            path.append(.daily)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "flame.fill")
                                    .foregroundColor(.orange)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Daily Painting")
                                        .font(.headline)
                                        .foregroundColor(.white)
                                    Text(retention.isDailyDone()
                                         ? "Done today · \(retention.dailyStreak)-day streak"
                                         : "\(DailyPuzzle.shortDisplayDate(for: Date())) · \(retention.dailyStreak)-day streak")
                                        .font(.caption)
                                        .foregroundColor(.white.opacity(0.75))
                                }
                                Spacer()
                                if retention.isDailyDone() {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                } else {
                                    Image(systemName: "chevron.right")
                                        .foregroundColor(.white.opacity(0.6))
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                        }
                        .accessibilityIdentifier("home-daily")
                        HStack(spacing: 28) {
                            Button("How to play") {
                                SoundManager.shared.play(.click)
                                showHowTo = true
                            }
                            .foregroundColor(.white.opacity(0.85))
                            Button {
                                SoundManager.shared.play(.click)
                                Haptics.tap()
                                path.append(.shop)
                            } label: {
                                Image(systemName: "bag.fill")
                                    .foregroundColor(.white.opacity(0.85))
                            }
                            .accessibilityLabel("Paint Shop")
                            Button {
                                SoundManager.shared.play(.click)
                                Haptics.tap()
                                path.append(.rewards)
                            } label: {
                                Image(systemName: "gift.fill")
                                    .foregroundColor(.white.opacity(0.85))
                            }
                            .accessibilityLabel("7-Day Rewards")
                            Button {
                                SoundManager.shared.play(.click)
                                Haptics.tap()
                                path.append(.stats)
                            } label: {
                                Image(systemName: "chart.bar.fill")
                                    .foregroundColor(.white.opacity(0.85))
                            }
                            .accessibilityLabel("Artist Stats")
                            .accessibilityIdentifier("home-stats")
                            Button {
                                toggleSound()
                            } label: {
                                Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                    .foregroundColor(.white.opacity(0.85))
                            }
                            .accessibilityLabel(soundOn ? "Mute sound" : "Enable sound")
                            Button {
                                SoundManager.shared.play(.click)
                                Haptics.tap()
                                showSettings = true
                            } label: {
                                Image(systemName: "gearshape.fill")
                                    .foregroundColor(.white.opacity(0.85))
                            }
                            .accessibilityLabel("Settings")
                        }
                        HStack(spacing: 12) {
                            HStack(spacing: 6) {
                                Image(systemName: "star.fill")
                                    .foregroundColor(.yellow)
                                    .font(.caption)
                                Text("\(progress.totalStars) stars collected")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.6))
                            }
                            CoinPill(coins: retention.coins)
                        }
                        Spacer()
                    }
                    .frame(maxWidth: 300)
                }
                .padding()
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .levels:
                    LevelSelectView(onPlayLevel: { i in path.append(.game(i)) })
                case .game(let i):
                    GameView(levelIndex: i,
                             onNext: i + 1 < PaintLevelGenerator.totalLevels
                                ? { path = [.levels, .game(i + 1)] } : nil,
                             onLevels: { path = [.levels] })
                        .id(i)
                case .daily:
                    DailyView()
                case .dailyGame:
                    GameView(mode: .daily(date: Date()),
                             onLevels: { path = [.daily] })
                        .id("daily-\(DailyPuzzle.dateString(for: Date()))")
                case .rewards:
                    RewardTrackView()
                case .shop:
                    ShopView()
                case .endlessHub:
                    EndlessView()
                case .endlessGame(let n):
                    GameView(mode: .endless(number: n),
                             onNext: { path = [.levels, .endlessGame(n + 1)] },
                             onLevels: { path = [.levels, .endlessHub] })
                        .id("endless-\(n)")
                case .stats:
                    StatsView()
                case .blendLab(let id):
                    BlendLabView(fixtureID: id)
                case .weeklyRace:
                    WeeklyRaceView()
                case .codex:
                    PigmentCodexView()
                case .achievements:
                    AchievementsView()
                }
            }
            .sheet(isPresented: $showHowTo) { howToSheet }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
        .tint(Color(hex: 0xFFD60A))
        .onAppear {
            soundOn = ProgressStore.shared.soundEnabled
            SoundManager.shared.enabled = soundOn
        }
        .onChange(of: progress.soundEnabled) { _, value in soundOn = value }
    }

    private func toggleSound() {
        soundOn.toggle()
        ProgressStore.shared.soundEnabled = soundOn
        SoundManager.shared.enabled = soundOn
        if soundOn { SoundManager.shared.play(.click) }
        Haptics.tap()
    }

    private var howToSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                howToRow(number: "1",
                         title: "Study the target artwork",
                         detail: "Your canvas must match its color bands exactly, bottom to top.")
                howToRow(number: "2",
                         title: "Tap a paint tube to pour",
                         detail: "Each tap adds one band of that color. Pours are limited — plan ahead!")
                howToRow(number: "3",
                         title: "Undo is free, hints cap stars at one",
                         detail: "Match the target within par pours for 3 stars. No timers, no failing — undo anytime.")
                Spacer()
            }
            .padding()
            .navigationTitle("How to play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showHowTo = false }
                }
            }
        }
    }

    private func howToRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(number)
                .font(.title2.bold())
                .foregroundColor(Color(hex: Studio.panel))
                .frame(width: 40, height: 40)
                .background(Color(hex: 0xFFD60A))
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundColor(.secondary)
            }
        }
    }
}

/// Decorative title art: a target tube next to a canvas tube mid-pour.
/// The bands are the Batch 1 glossy bands, so the home screen shows the
/// same paint the game pours.
struct TitleArtView: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 26) {
            miniTube(colors: [2, 5, 0], label: "TARGET")
            miniTube(colors: [2, 5], label: "YOU")
                .offset(y: -10)
        }
    }

    private func miniTube(colors: [Int], label: String) -> some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.caption2.bold())
                .foregroundColor(.white.opacity(0.6))
            MiniPaintTube(colors: colors, tubeWidth: 52, bandHeight: 24, tubePadding: 8)
        }
    }
}
