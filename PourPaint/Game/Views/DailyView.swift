import SwiftUI
import UniformTypeIdentifiers

/// A rendered result-card image that ShareLink can transfer: UIImage
/// itself is not Transferable, so the PNG data is the representation.
/// (The Package C share card failed to compile until this wrapper was
/// added — the engine step failed first, so the build never ran.)
private struct ShareableResultImage: Transferable {
    let image: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            item.image.pngData() ?? Data()
        }
    }
}

/// MATCH 1 — Daily Painting screen.
///
/// One new painting a day, same for everyone (UTC date-seeded). Shows the
/// target up front, the streak, this week's paintings, and the reward-track
/// strip. Dense and colorful: target card, week strip, streak flame, and
/// the track all share the screen.
struct DailyView: View {
    @ObservedObject private var retention = RetentionStore.shared
    @State private var showRewards = false
    @State private var shareImage: UIImage?

    private var today: Date { Date() }
    private var todaysLevel: PaintLevel { PaintLevelGenerator.generateDaily(date: today) }
    private var doneToday: Bool { retention.isDailyDone(date: today) }
    private var starsToday: Int { retention.dailyStars(for: today) }
    /// Pours on today's win for the share card; the level's par when the
    /// win predates pour recording (older saves).
    private var poursToday: Int { retention.dailyPours(for: today) ?? todaysLevel.par }

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                // Landscape: painting + play on the left, week strip and
                // rewards link on the right, instead of one tall column.
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 8) {
                        header
                        targetCard
                        playButton
                        // MATCH 17 — shareable daily result card, after
                        // completion only: date, stars, pours, streak —
                        // never the target sequence or solution.
                        if doneToday {
                            shareSection
                        }
                        Text("Tap Play, then pour bottom to top.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .frame(maxWidth: 340)
                    VStack(spacing: 16) {
                        weekStrip
                        rewardStrip
                        Spacer(minLength: 8)
                    }
                    .frame(maxWidth: 300)
                }
                .padding()
            }
        }
        .navigationTitle("Daily Painting")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Daily Painting").font(.headline).foregroundColor(.white)
            }
            ToolbarItem(placement: .primaryAction) {
                CoinPill(coins: retention.coins)
            }
        }
        .navigationDestination(isPresented: $showRewards) { RewardTrackView() }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text(DailyPuzzle.displayDate(for: today))
                .font(.subheadline.bold())
                .foregroundColor(.white.opacity(0.8))
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                    .foregroundColor(.orange)
                Text("\(retention.dailyStreak)-day streak")
                    .font(.headline)
                    .foregroundColor(.white)
                if retention.dailyBestStreak > retention.dailyStreak {
                    Text("· best \(retention.dailyBestStreak)")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            Text("One painting a day — the same one for everyone.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))
                .multilineTextAlignment(.center)
        }
    }

    private var targetCard: some View {
        VStack(spacing: 6) {
            HStack {
                Text("TODAY'S PAINTING")
                    .font(.caption.bold())
                    .foregroundColor(Color(hex: Studio.panel).opacity(0.7))
                Spacer()
                if doneToday {
                    StarRow(stars: starsToday)
                }
            }
            HStack(alignment: .bottom, spacing: 20) {
                MiniPaintTube(colors: todaysLevel.target,
                              style: retention.equippedTubeStyle,
                              finish: retention.equippedFinish,
                              // Band 16pt: the 5-band tube + stats + coin
                              // row + Play button must fit the 375pt height
                              // at first paint (26pt pushed Play below it).
                              tubeWidth: 64, bandHeight: 16, showNumbers: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(todaysLevel.target.count) bands · \(todaysLevel.supplyColors.count) paint colors")
                        .font(.headline)
                        .foregroundColor(Color(hex: Studio.panel))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text("Par \(todaysLevel.par) · \(todaysLevel.pourLimit) pours")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: Studio.panel).opacity(0.75))
                }
                Spacer()
            }
            // Full-width row: in the narrow column this wrapped mid-phrase
            // ("+40 coins for a 3-" / "star finish").
            HStack {
                if doneToday {
                    Label("Completed — nice work!", systemImage: "checkmark.circle.fill")
                        .font(.caption.bold())
                        .foregroundColor(Color(hex: 0x0A7A3D))
                } else {
                    Label("+\(CoinRules.coinsForWin(stars: 3) + CoinRules.dailyCompletionBonus) coins for a 3-star finish",
                          systemImage: "dollarsign.circle.fill")
                        .font(.caption.bold())
                        .foregroundColor(Color(hex: 0x8A5A00))
                }
                Spacer()
            }
            // (No dots row: the supply colors are already in the tube
            // above and in the stats line, and the row pushed Play below
            // the fold.)
        }
        .padding(10)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }

    private var weekStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("THIS WEEK'S PAINTINGS")
                .font(.caption.bold())
                .foregroundColor(.white.opacity(0.8))
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { back in
                    let day = DailyPuzzle.date(daysAgo: 6 - back, from: today)
                    let level = PaintLevelGenerator.generateDaily(date: day)
                    let isToday = back == 6
                    let done = retention.isDailyDone(date: day)
                    VStack(spacing: 4) {
                        MiniPaintTube(colors: level.target,
                                      tubeWidth: 26, bandHeight: 10, tubePadding: 4)
                            .opacity(isToday ? 1 : 0.85)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isToday ? Color(hex: 0xFFD60A) : Color.clear, lineWidth: 2)
                            )
                        if done {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.yellow)
                        } else if isToday {
                            Text("TODAY")
                                .font(.system(size: 8, weight: .black))
                                .foregroundColor(Color(hex: 0xFFD60A))
                        } else {
                            Text("·")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.4))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private var playButton: some View {
        NavigationLink(value: Route.dailyGame) {
            HStack {
                Image(systemName: "paintbrush.fill")
                Text(doneToday ? "Play Again (no extra coins)" : "Play Today's Painting")
                    .font(.title3.bold())
            }
            .foregroundColor(Color(hex: Studio.panel))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color(hex: 0xFFD60A))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .accessibilityIdentifier("daily-play")
    }

    /// The result card + ShareLink. The shared item is the rendered card
    /// image (ImageRenderer); when rendering is unavailable it falls back
    /// to the share text — both carry date/stars/pours/streak and neither
    /// carries the target sequence.
    private var shareSection: some View {
        VStack(spacing: 8) {
            DailyResultCardView(date: today, stars: starsToday, pours: poursToday,
                                streak: retention.dailyStreak)
            if let image = shareImage {
                ShareLink(item: ShareableResultImage(image: image),
                          preview: SharePreview("Daily Painting — \(DailyPuzzle.displayDate(for: today))",
                                                image: Image(uiImage: image))) {
                    Label("Share Result", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundColor(Color(hex: Studio.panel))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                }
                .accessibilityIdentifier("daily-share")
            } else {
                ShareLink(item: DailyShareCard.text(date: today, stars: starsToday,
                                                    pours: poursToday, streak: retention.dailyStreak)) {
                    Label("Share Result", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundColor(Color(hex: Studio.panel))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                }
                .accessibilityIdentifier("daily-share")
            }
        }
        .onAppear { renderShareCard() }
    }

    private func renderShareCard() {
        let card = DailyResultCardView(date: today, stars: starsToday, pours: poursToday,
                                       streak: retention.dailyStreak)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        shareImage = renderer.uiImage
    }

    private var rewardStrip: some View {
        Button { showRewards = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "gift.fill")
                    .font(.title2)
                    .foregroundColor(Color(hex: 0xFFD60A))
                VStack(alignment: .leading, spacing: 2) {
                    Text("7-Day Rewards")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("Day \(retention.rewardTrackDay) of 7 — claim today's gift, day 7 is a chest.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundColor(.white.opacity(0.6))
            }
            .padding(14)
            .background(Color.white.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .accessibilityIdentifier("daily-rewards-link")
    }
}
