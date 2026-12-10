import SwiftUI

/// MATCH 2 — 7-day reward track.
///
/// A visible 7-day track; claiming each day; day 7 pays a chest (coins +
/// a cosmetic, or bonus coins when the collection is complete). One claim
/// per day, no buying days, and a missed day costs nothing — the track
/// waits for the player.
struct RewardTrackView: View {
    @ObservedObject private var retention = RetentionStore.shared
    @State private var claimMessage: String? = nil
    @State private var showClaimAlert = false

    var body: some View {
        ZStack {
            RetentionBackground(background: retention.equippedBackground)
            ScrollView {
                VStack(spacing: 10) {
                    header
                    // Landscape: days 1-4 left, days 5-7 + note right.
                    HStack(alignment: .top, spacing: 14) {
                        VStack(spacing: 6) {
                            ForEach(1...4, id: \.self) { day in
                                dayRow(day)
                            }
                        }
                        VStack(spacing: 6) {
                            ForEach(5...7, id: \.self) { day in
                                dayRow(day)
                            }
                            note
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding()
            }
        }
        .navigationTitle("7-Day Rewards")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("7-Day Rewards").font(.headline).foregroundColor(.white)
            }
            ToolbarItem(placement: .primaryAction) {
                CoinPill(coins: retention.coins)
            }
        }
        .alert("Reward claimed", isPresented: $showClaimAlert) {
            Button("Nice!", role: .cancel) {}
        } message: {
            Text(claimMessage ?? "")
        }
    }

    private var header: some View {
        // Compact: the tall icon + two-line subtitle pushed day 4 and the
        // day-7 chest below the 375pt fold. All 7 days must read at first
        // paint, so the header is one icon row + one short line.
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "gift.fill")
                    .font(.system(size: 28))
                    .foregroundColor(Color(hex: 0xFFD60A))
                Text("Claim one gift a day.")
                    .font(.headline)
                    .foregroundColor(.white)
            }
            Text("Day 7 is a chest: 100 coins + a cosmetic. Miss a day and nothing is lost.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.top, 4)
    }

    private func rewardDescription(day: Int) -> String {
        if day < 7 { return "\(CoinRules.rewardTrackCoins[day - 1]) coins" }
        // Title already says "Day 7 Chest"; keep the line short so it
        // never truncates ("Chest: 100 coins + cosm…").
        return "100 coins + cosmetic"
    }

    private func dayRow(_ day: Int) -> some View {
        let todayString = DailyPuzzle.dateString(for: Date())
        let isCurrent = day == retention.rewardTrackDay
        let claimedToday = retention.rewardLastClaimDate == todayString
        let canClaim = isCurrent && !claimedToday
        // Claimed = an earlier day in this cycle, or day 7 just claimed
        // today (the cycle already reset to day 1).
        let claimed = day < retention.rewardTrackDay
            || (day == 7 && retention.rewardTrackDay == 1 && claimedToday)
        return HStack(spacing: 14) {
            if day == 7 {
                ZStack {
                    Circle()
                        .fill(Color(hex: 0xFFD60A))
                        .frame(width: 40, height: 40)
                    Image(systemName: "gift.fill")
                        .font(.title3)
                        .foregroundColor(Color(hex: Studio.panel))
                }
            } else {
                // Coin disc, not "Day N" text: the old label duplicated the
                // title beside it and the two ran together ("Day 3Day 3").
                Text("C")
                    .font(.system(size: 18, weight: .black))
                    .foregroundColor(Color(hex: Studio.panel))
                    .frame(width: 40, height: 40)
                    .background(Color(hex: 0xFFD60A))
                    .clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(day == 7 ? "Day 7 Chest" : "Day \(day)")
                    .font(.headline)
                    .foregroundColor(.white)
                Text(rewardDescription(day: day))
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer()
            if claimed {
                Label("Claimed", systemImage: "checkmark.circle.fill")
                    .font(.caption.bold())
                    .foregroundColor(.green)
                    .accessibilityIdentifier("reward-day-\(day)-claimed")
            } else if canClaim {
                Button("Claim") {
                    let outcome = retention.claimRewardTrack(date: Date())
                    claimMessage = outcome.description
                    showClaimAlert = true
                    SoundManager.shared.play(.win)
                    Haptics.complete()
                }
                .font(.headline)
                .foregroundColor(Color(hex: Studio.panel))
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Color(hex: 0xFFD60A))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("reward-claim-day-\(day)")
            } else {
                // Locked future day: a lock, not a third "Day N" label.
                Image(systemName: "lock.fill")
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.45))
                    .padding(10)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
                    .accessibilityIdentifier("reward-day-\(day)-locked")
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .background(day == 7
                    ? Color(hex: 0xFFD60A).opacity(0.16)
                    : Color.white.opacity(isCurrent ? 0.18 : 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(isCurrent ? Color(hex: 0xFFD60A) : Color.clear, lineWidth: 2)
        )
    }

    private var note: some View {
        Text("Rewards are earned by opening the game — days are never for sale, and a chest is never doubled or sold.")
            .font(.caption)
            .foregroundColor(.white.opacity(0.6))
            .multilineTextAlignment(.center)
    }
}
