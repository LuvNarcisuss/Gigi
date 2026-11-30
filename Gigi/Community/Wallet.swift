import StoreKit
import SwiftUI

struct WalletScreen: View {
    private struct Offer {
        let pack: CoinPack
        let price: String
        let owner: String
    }
    @EnvironmentObject private var app: GigiStore
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var purchases = GigiPurchases.shared
    @State private var selection: Int?
    @State private var offer: Offer?
    @State private var confirming = false
    @State private var showingHistory = false

    private var selectedOffer: Offer? {
        guard !purchases.pending, !purchases.preparing, purchases.catalog != .loading,
              let pack = CoinPack.slots.first(where: { $0.id == selection }),
              let price = purchases.products[pack.productID]?.gigiPrice, let owner = app.userID else { return nil }
        return Offer(pack: pack, price: price, owner: owner)
    }

    var body: some View {
        VStack(spacing: 0) {
            Image("walletBanner").resizable().scaledToFit()
                .overlay(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(purchases.isLocalSession ? "StoreKit Test Coins" : "My Coins").font(.headline)
                        Text(purchases.isLocalSession ? purchases.testBalance?.formatted() ?? "—" : app.data.balance.formatted())
                            .font(.system(size: 29, weight: .heavy, design: .rounded))
                            .accessibilityIdentifier("wallet.balance")
                        if purchases.isLocalSession {
                            Text("Account balance · \(app.data.balance.formatted()) Coins")
                                .font(.caption).accessibilityIdentifier("wallet.accountBalance")
                        }
                    }.foregroundStyle(.black).padding(.leading, 24)
                }.padding(.horizontal, 16).padding(.vertical, 10)
            VStack(spacing: 0) {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                        ForEach(CoinPack.slots) { pack in tile(pack) }
                    }.padding(16)
                    if purchases.catalog == .loading {
                        ProgressView().tint(.black).accessibilityLabel("Loading coin packs")
                    } else if purchases.catalog != .ready {
                        Button("Reload Coin Packs") { Task { await purchases.loadCatalog() } }
                            .frame(minHeight: 44)
                    }
                }
                .refreshable {
                    await purchases.loadCatalog()
                    await app.refresh()
                    purchases.retryTransactions(manual: true)
                }
                if purchases.pending {
                    if purchases.deferred { Text("Awaiting purchase approval").font(.footnote) }
                    Button("Check Pending Purchases") { purchases.retryTransactions(manual: true) }.frame(minHeight: 44)
                }
                PrimaryButton(purchases.preparing ? "Preparing Checkout…" : "Continue") {
                    guard let selectedOffer else { return }
                    offer = selectedOffer
                    confirming = true
                }.disabled(selectedOffer == nil)
                    .padding(16)
            }
            .foregroundStyle(.black)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                    .fill(.white).ignoresSafeArea(.container, edges: .bottom)
            }
        }
        .communityPage("Wallet")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Activity") { showingHistory = true }
            }
        }
        .fullScreenCover(isPresented: $showingHistory) { WalletActivityScreen() }
        .alert("Confirm Purchase", isPresented: $confirming, presenting: offer) { order in
            Button("Cancel", role: .cancel) {}
            Button("Buy") { purchases.buy(order.pack, price: order.price, owner: order.owner) }
        } message: { order in
            Text("Add \(order.pack.quantity.formatted()) Coins for \(order.price)?")
        }
        .task {
            purchases.start(store: app)
            await purchases.loadCatalog()
        }
        .onDisappear { purchases.cancelPreparation() }
        .onChange(of: phase) { _, state in
            if state == .background { purchases.cancelPreparation() }
            if state == .active { purchases.retryTransactions() }
        }
        .onChange(of: purchases.catalog) { _, phase in
            if phase == .failed { app.fail("The App Store could not load coin packs. Tap Reload Coin Packs to retry.") }
            if phase == .timedOut { app.fail("The App Store took too long to respond. Tap Reload Coin Packs to retry.") }
        }
    }

    private func tile(_ pack: CoinPack) -> some View {
        let price = purchases.products[pack.productID]?.gigiPrice
        let selected = selection == pack.id && price != nil
        let status = price ?? (purchases.catalog == .loading ? "…" : "Unavailable")
        return Button { selection = pack.id } label: {
            VStack(spacing: 5) {
                Image("coin").resizable().scaledToFit().frame(width: 34, height: 34)
                Text(pack.quantity.formatted()).font(.headline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                Text(status).font(.caption.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(.black, in: Capsule())
            }
            .padding(.vertical, 7).frame(maxWidth: .infinity, minHeight: 100)
            .foregroundStyle(.black).background(CommunityStyle.tile, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(selected ? Palette.mint : .clear, lineWidth: 3) }
            .opacity(price == nil ? 0.65 : 1)
        }
        .buttonStyle(.plain).disabled(price == nil || purchases.preparing || purchases.pending)
        .accessibilityIdentifier("wallet.pack.\(pack.quantity)")
        .accessibilityLabel("\(pack.quantity.formatted()) Coins, \(status)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

private struct WalletActivityScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [WalletEntry]?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if let entries, !entries.isEmpty {
                    List(entries) { entry in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(title(for: entry.operation))
                                if let date = danceDate(entry.date) {
                                    Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(entry.coins.formatted(.number.sign(strategy: .always()))).fontWeight(.semibold)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("wallet.entry.\(entry.id)")
                    }
                } else if failed {
                    Button("Try Again") { Task { await load() } }
                } else if entries == nil { ProgressView() }
                else { Text("No coin activity yet").foregroundStyle(.secondary) }
            }
            .navigationTitle("Recent Coin Activity")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func title(for operation: String) -> String {
        switch operation {
        case "purchase": return "Coin purchase"
        case "checkIn": return "Daily check-in"
        case "gift": return "Gift sent"
        case "publish": return "Posting unlock"
        default: return "Wallet adjustment"
        }
    }

    private func load() async {
        do { entries = try await app.walletActivity(); failed = false }
        catch { if !Task.isCancelled { failed = true; app.present(error) } }
    }
}

struct BackpackScreen: View {
    @EnvironmentObject private var app: GigiStore

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Image("coin").resizable().scaledToFit().frame(width: 74, height: 74)
                Text(app.data.balance.formatted()).font(.title2.bold())
                Text("Available Coins").font(.subheadline)
            }
            .foregroundStyle(.black).padding(18).frame(maxWidth: .infinity)
            .background(Palette.lime, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 2) }
            Spacer()
            Button { app.open(.community(.chooseGiftClip)) } label: {
                Text("Use Coins for Gifts").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 54)
                    .background(Palette.gradient, in: Capsule())
            }
        }.padding(16).communityPage("Backpack")
    }
}

struct GiftClipPicker: View {
    @EnvironmentObject private var app: GigiStore
    private var clips: [Work] {
        app.data.works.filter { $0.kind == "video" && $0.status == "approved" && $0.authorID != app.userID && !app.data.blocked.contains($0.authorID) }
    }

    var body: some View {
        ScrollView {
            if clips.isEmpty {
                CommunityEmpty(title: "No clips for gifts yet", actionTitle: "Refresh") { Task { await app.refresh() } }
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(clips) { clip in
                        Button { app.open(.gifts(clip.id)) } label: {
                            HStack {
                                Artwork(clip.cover).frame(width: 80, height: 66).clipped()
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(clip.caption).lineLimit(2)
                                    Text(app.data.dancers.first { $0.id == clip.authorID }?.name ?? "Dancer")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                CommunityIcon(name: "giftIcon")
                            }.padding(8).background(CommunityStyle.panel, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.padding(16)
            }
        }.buttonStyle(.plain).communityPage("Choose a Clip")
    }
}

struct CheckInScreen: View {
    @EnvironmentObject private var app: GigiStore
    @State private var claiming = false
    @State private var now = Date()
    @Environment(\.scenePhase) private var phase

    private var claimedToday: Bool {
        guard let day = app.data.lastCheckIn else { return false }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withDashSeparatorInDate]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return String(day.prefix(10)) == formatter.string(from: now)
    }

    private var claimedInCycle: Int {
        let count = max(0, app.data.checkInCount)
        if count > 0 && count.isMultiple(of: 8) && claimedToday { return 8 }
        return count % 8
    }

    var body: some View {
        VStack(spacing: 0) {
            CoverScrollView { viewport in
                VStack(spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Check in daily").font(.system(.title, design: .rounded, weight: .black))
                            Text("Day \(min(claimedInCycle + (claimedToday ? 0 : 1), 8)) of 8").font(.subheadline)
                        }
                        Spacer()
                        Image("calendarArt").resizable().scaledToFill().frame(width: 110, height: 112).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 17))
                    }
                    .padding(18).padding(.top, viewport.safeAreaInsets.top).foregroundStyle(.black)
                    .background(LinearGradient(colors: [.yellow.opacity(0.9), Palette.lime, Palette.mint], startPoint: .bottomLeading, endPoint: .topTrailing))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                        ForEach(1...8, id: \.self) { day in dayTile(day) }
                    }.padding(.horizontal, 12)
                }
            }.refreshable { await app.refresh(); now = Date() }
            PrimaryButton(claimedToday ? "Claimed" : claiming ? "Claiming…" : "Claim \((claimedInCycle + 1) * 10) Coins") {
                guard !claiming, app.requireAccount() else { return }
                claiming = true
                Task {
                    defer { claiming = false }
                    do { try await app.mutate("checkIn", [:]); now = Date() }
                    catch { app.present(error) }
                }
            }.disabled(claimedToday || claiming).padding(16)
        }
        .communityPage("Daily Check-In")
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                now = Date()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func dayTile(_ day: Int) -> some View {
        let claimed = day <= claimedInCycle
        let eligible = day == claimedInCycle + 1 && !claimedToday
        return VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 11).fill(claimed ? Palette.mint : eligible ? .white : CommunityStyle.tile)
                VStack(spacing: 3) {
                    Image("coin").resizable().scaledToFit().frame(width: 35, height: 35)
                    if claimed { Image("checkDay").resizable().scaledToFit().frame(width: 14, height: 14) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).opacity(claimed || eligible ? 1 : 0.25)
                Text("Day \(day)").font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 3)
                    .background(claimed || eligible ? Palette.lime : .gray.opacity(0.55), in: Capsule())
            }.foregroundStyle(.black).aspectRatio(0.84, contentMode: .fit)
            Text("\(day * 10)").font(.footnote.bold())
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel("Day \(day), \(day * 10) Coins\(claimed ? ", claimed" : "")")
    }
}
