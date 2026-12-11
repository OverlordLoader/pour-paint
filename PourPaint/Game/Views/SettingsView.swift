import SwiftUI

/// Store screen: Remove Ads, Extra Pours booster pack, Restore Purchases.
/// Every row does something real — no dead UI (Apple review rule).
struct SettingsView: View {
    @ObservedObject private var store = StoreManager.shared
    @ObservedObject private var progress = ProgressStore.shared
    @State private var tipsReplayed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: 0x17102E).ignoresSafeArea()
                List {
                    Section("Sound") {
                        Toggle("Sound effects", isOn: $progress.soundEnabled)
                            .onChange(of: progress.soundEnabled) { _, value in SoundManager.shared.enabled = value }
                    }
                    Section("Gameplay") {
                        Toggle("Fast pour animations", isOn: $progress.fastPour)
                    }
                    Section {
                        Toggle("Color ID numbers on paint", isOn: $progress.colorIDsEnabled)
                        Text("Off by default: paint is color-first, with a distinct shape per color. Turn on to show each color's number on bands, targets and supply tubes.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } header: {
                        Text("Accessibility").foregroundColor(.white.opacity(0.6))
                    }
                    Section {
                        // V3 §2 — Replay: clears every completed lesson
                        // ID (including skipped ones) so the short
                        // first-time tips show again at their trigger.
                        Button("Replay first-time tips") {
                            LessonStore.shared.resetAll()
                            tipsReplayed = true
                        }
                        if tipsReplayed {
                            Text("First-time tips will show again at the start of each lesson's level.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } header: {
                        Text("Help").foregroundColor(.white.opacity(0.6))
                    }
                    // r4: while purchases are disabled the store
                    // sections are not rendered at all — no
                    // prices, no tappable dead rows advertising
                    // unavailable products (r7 Claude D-11).
                    if StoreManager.purchasesEnabled {
                        Section {
                            removeAdsRow
                            boosterRow
                        } header: {
                            Text("Pour Paint Plus").foregroundColor(.white.opacity(0.6))
                        }
                        Section {
                            restoreRow
                        }
                        Section {
                            if let message = store.statusMessage { Text(message) }
                            Button("Refresh Store") { Task { await store.requestProducts() } }
                                .disabled(store.loadingProducts || store.purchaseInProgress)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                // Landscape: keep the list a readable column, not
                // edge-to-edge across a wide screen.
                .frame(maxWidth: 560)
                if store.purchaseInProgress {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(1.5)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        SoundManager.shared.play(.click)
                        dismiss()
                    }
                    .foregroundColor(Color(hex: 0xFFD60A))
                }
            }
            // r4: skip the product-load task entirely while
            // purchases are disabled (requestProducts also guards).
            .task {
                if StoreManager.purchasesEnabled {
                    await store.requestProducts()
                }
            }
            .alert("Store", isPresented: errorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
        .tint(Color(hex: 0xFFD60A))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { store.lastError != nil },
            set: { if !$0 { store.lastError = nil } }
        )
    }

    // MARK: - Rows

    private var removeAdsRow: some View {
        Button {
            guard !store.removeAds,
                  let product = store.removeAdsProduct else { return }
            SoundManager.shared.play(.click)
            Haptics.tap()
            Task { await store.purchase(product) }
        } label: {
            HStack {
                Image(systemName: "nosign")
                    .font(.title2)
                    .foregroundColor(Color(hex: 0xFFD60A))
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remove Ads").font(.headline)
                    Text("No more ads, ever. One-time purchase.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if store.removeAds {
                    Text("Owned")
                        .font(.subheadline.bold())
                        .foregroundColor(.green)
                } else if let product = store.removeAdsProduct {
                    Text(product.displayPrice)
                        .font(.subheadline.bold())
                        .foregroundColor(Color(hex: 0xFF8A00))
                } else if store.loadingProducts {
                    ProgressView().scaleEffect(0.8)
                } else {
                    Text("Unavailable").font(.caption)
                }
            }
            .padding(.vertical, 4)
        }
        .disabled(store.removeAds || store.removeAdsProduct == nil || store.purchaseInProgress)
    }

    private var boosterRow: some View {
        Button {
            guard let product = store.extraPoursPackProduct else { return }
            SoundManager.shared.play(.click)
            Haptics.tap()
            Task { await store.purchase(product) }
        } label: {
            HStack {
                Image(systemName: "drop.fill")
                    .font(.title2)
                    .foregroundColor(Color(hex: 0x7DD3FC))
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Extra Pours Pack").font(.headline)
                    Text("10 refills — each adds +2 pours to the current level. You own \(store.extraPoursCount).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if let product = store.extraPoursPackProduct {
                    Text(product.displayPrice)
                        .font(.subheadline.bold())
                        .foregroundColor(Color(hex: 0xFF8A00))
                } else if store.loadingProducts {
                    ProgressView().scaleEffect(0.8)
                } else {
                    Text("Unavailable").font(.caption)
                }
            }
            .padding(.vertical, 4)
        }
        .disabled(store.extraPoursPackProduct == nil || store.purchaseInProgress)
    }

    private var restoreRow: some View {
        Button {
            SoundManager.shared.play(.click)
            Haptics.tap()
            Task { await store.restorePurchases() }
        } label: {
            HStack {
                Image(systemName: "arrow.clockwise.circle")
                    .font(.title2)
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Restore Purchases").font(.headline)
                    Text("Already bought Remove Ads? Tap to restore it.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)
        }
    }
}
