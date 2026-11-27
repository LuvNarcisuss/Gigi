import StoreKit
import SwiftUI

struct WalletScreen: View {
    @EnvironmentObject private var app: GigiStore
    @ObservedObject private var purchases = GigiPurchases.shared
    @State private var selection: Int?

    private var selected: CoinPack? { CoinPack.slots.first { $0.id == selection } }

    private var canContinue: Bool {
        guard !purchases.loading, let identifier = selected?.productID else { return false }
        return purchases.products[identifier] != nil && !purchases.busyProducts.contains(identifier)
    }

    var body: some View {
        VStack(spacing: 0) {
            Image("walletBanner").resizable().scaledToFit()
                .overlay(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("My Coins").font(.headline)
                        Text(app.data.balance.formatted()).font(.system(size: 29, weight: .heavy, design: .rounded))
                    }.foregroundStyle(.black).padding(.leading, 24)
                }.padding(.horizontal, 16).padding(.top, 10)
            Text("Use Coins to unlock posting and send gifts.")
                .font(.footnote).padding(.vertical, 14)
            VStack(spacing: 0) {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 13), count: 3), spacing: 14) {
                        ForEach(CoinPack.slots) { slot in tile(slot) }
                    }.padding(16)
                }
                .refreshable {
                    await app.refresh()
                    purchases.loadCatalog(store: app)
                    purchases.retryTransactions(refreshReceipt: true)
                }
                if !purchases.busyProducts.isEmpty {
                    Button("Check Pending Purchases") { purchases.retryTransactions(refreshReceipt: true) }
                        .font(.subheadline.bold()).foregroundStyle(.black).frame(minHeight: 44)
                }
                PrimaryButton("Continue") {
                    if let selected { purchases.buy(selected) }
                }.disabled(!canContinue)
                    .padding(16)
            }
            .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22))
        }
        .communityPage("Wallet").onAppear { purchases.loadCatalog(store: app) }
    }

    private func tile(_ slot: CoinPack) -> some View {
        let product = slot.productID.flatMap { purchases.products[$0] }
        let available = product != nil && (slot.quantity ?? 0) > 0
        return Button { selection = slot.id } label: {
            VStack(spacing: 4) {
                if let count = slot.quantity, available { Text(count.formatted()).font(.title3.bold()) }
                Image("coin").resizable().scaledToFit().frame(width: 35, height: 35)
                    .opacity(available ? 1 : 0.52)
                if let product, let price = localizedPrice(product), available {
                    Text(price).font(.caption.weight(.medium)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(.black, in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, minHeight: 100)
            .foregroundStyle(.black).background(CommunityStyle.tile, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(selection == slot.id ? Palette.mint : .clear, lineWidth: 3) }
        }
        .disabled(!available)
        .accessibilityLabel(available ? "\(slot.quantity ?? 0) Coins, \(product.flatMap(localizedPrice) ?? "")" : "Coin pack")
        .accessibilityAddTraits(selection == slot.id ? [.isSelected] : [])
    }

    private func localizedPrice(_ product: SKProduct) -> String? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = product.priceLocale
        return formatter.string(from: product.price)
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
            ScrollView {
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
                    .padding(18).foregroundStyle(.black)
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
