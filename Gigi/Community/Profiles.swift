import PhotosUI
import SwiftUI

struct ProfileScreen: View {
    @EnvironmentObject private var app: GigiStore

    var body: some View {
        Group {
            if let id = app.userID, let dancer = app.data.dancers.first(where: { $0.id == id }) {
                MemberProfile(dancer: dancer, own: true)
            } else if app.userID == nil {
                CommunityEmpty(title: "Sign in to see your profile", actionTitle: "Sign In") { _ = app.requireAccount() }
            } else if !app.loadedSnapshot {
                ProgressView().tint(Palette.mint).accessibilityLabel("Loading profile")
            } else {
                SharedRecovery(message: "Your profile is unavailable.")
            }
        }
        .communityPage("").toolbar(.hidden, for: .navigationBar)
    }
}

struct CreatorScreen: View {
    @EnvironmentObject private var app: GigiStore
    let id: String
    @State private var hidingProfile = false

    var body: some View {
        Group {
            if !app.data.blocked.contains(id), let dancer = app.data.dancers.first(where: { $0.id == id }) {
                MemberProfile(dancer: dancer, own: app.userID == id) { hidingProfile = $0 }
            } else if hidingProfile {
                ProgressView().tint(Palette.mint)
            } else {
                SharedRecovery(message: "This profile is unavailable.")
            }
        }
        .communityPage("")
    }
}

private enum ProfileCollection: String, CaseIterable {
    case videos = "Videos", photos = "Photos", saved = "Saved", myPosts = "My Posts"
}

private enum SafetyPanel { case actions, report }

private struct MemberProfile: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    let dancer: Dancer
    let own: Bool
    var changingVisibility: ((Bool) -> Void)? = nil
    @State private var collection = ProfileCollection.videos
    @State private var safety: SafetyPanel?
    @State private var confirmBlock = false
    @State private var changing = false

    private var works: [Work] {
        let visible = app.data.works.filter { !app.data.blocked.contains($0.authorID) }
        switch collection {
        case .saved: return visible.filter { $0.status == "approved" && app.data.saved.contains($0.id) }
        case .myPosts: return visible.filter { $0.authorID == dancer.id }
        default:
            let kind = collection == .videos ? "video" : "photo"
            return visible.filter { $0.authorID == dancer.id && $0.status == "approved" && $0.kind == kind }
        }
    }

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    cover
                    VStack(alignment: .leading, spacing: 13) {
                        identity
                        if own { shortcuts } else { relations }
                        collectionBar
                        if works.isEmpty {
                            CommunityEmpty(title: emptyLabel)
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(works) { work in
                                    CommunityWorkTile(work: work, showReview: collection == .myPosts)
                                    if collection == .myPosts {
                                        let receipts = (app.data.giftReceipts ?? []).filter { $0.workID == work.id }
                                        if !receipts.isEmpty {
                                            MemberGiftReceipts(receipts: receipts)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .refreshable { await app.refresh() }
            if let safety { safetyPanel(safety) }
        }
        .navigationBarBackButtonHidden(!own)
        .toolbar(own ? .automatic : .hidden, for: .navigationBar)
        .confirmationDialog("Block \(dancer.name)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { update("block", ["id": dancer.id]) { dismiss() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You will no longer see each other's works or be able to follow or message each other.") }
    }

    private var cover: some View {
        Color(white: 0.14)
            .frame(height: own ? 235 : 365)
            .overlay { Artwork(dancer.cover ?? dancer.avatar) }
            .clipped()
            .overlay(alignment: .top) {
                HStack {
                    if own {
                        DanceTitle("Profile")
                    } else {
                        Button { dismiss() } label: {
                            CommunityIcon(name: "backIcon", size: 24).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Back")
                    }
                    Spacer()
                    if own {
                        Button { app.open(.community(.settings)) } label: {
                            CommunityIcon(name: "settingsIcon").frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Settings")
                    } else {
                        Button {
                            if app.requireAccount() { safety = .actions }
                        } label: {
                            CommunityIcon(name: "moreIcon", size: 24).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("More actions")
                    }
                }
                .foregroundStyle(.white).padding(.horizontal, 14).padding(.top, 6)
                .background(LinearGradient(colors: [.black.opacity(0.58), .clear], startPoint: .top, endPoint: .bottom))
            }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 12) {
                CommunityAvatar(dancer: dancer, size: own ? 78 : 72, square: own)
                if !own {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(dancer.name).font(.headline)
                            if let city = dancer.city, !city.isEmpty { Text(city).font(.caption).foregroundStyle(Palette.lime) }
                        }
                        Text(handle).font(.subheadline).foregroundStyle(Palette.lime)
                    }
                }
                Spacer()
                if own {
                    Button { app.open(.community(.editProfile)) } label: {
                        HStack(spacing: 6) {
                            CommunityIcon(name: "editIcon", size: 16)
                            Text("Edit").font(.subheadline.bold())
                        }.foregroundStyle(.black).padding(.horizontal, 11).padding(.vertical, 6)
                            .background(.white, in: RoundedRectangle(cornerRadius: 5)).frame(minHeight: 44)
                    }
                }
            }.padding(.top, own ? -32 : -22)
            if own {
                HStack {
                    Text(dancer.name).font(.title2.bold())
                    Spacer()
                    Text(handle).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                HStack(spacing: 18) {
                    Button { app.open(.community(.members(.following))) } label: {
                        relationshipCount("Following", count: app.data.following.count, color: Palette.mint)
                    }
                    Button { app.open(.community(.members(.followers))) } label: {
                        relationshipCount("Followers", count: app.data.followers.count, color: Palette.lime)
                    }
                }
            }
            if !dancer.bio.isEmpty { Text(dancer.bio).font(.subheadline).foregroundStyle(.white.opacity(0.86)) }
        }
    }

    private var handle: String { dancer.handle.hasPrefix("@") ? dancer.handle : "@\(dancer.handle)" }

    private func relationshipCount(_ label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 5) {
            Text(label).font(.footnote)
            Text(count.formatted()).font(.subheadline.bold()).foregroundStyle(color)
        }.frame(minHeight: 44)
    }

    private var shortcuts: some View {
        VStack(spacing: 8) {
            Button { app.open(.wallet) } label: {
                RoundedRectangle(cornerRadius: 12).fill(Palette.gradient).frame(height: 66)
                    .overlay { Image("walletBanner").resizable().scaledToFill().clipped() }.clipped()
                    .overlay(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("My Wallet").font(.headline.bold())
                            Text("\(app.data.balance) Coins").font(.caption)
                        }.padding(.leading, 54).foregroundStyle(.black)
                    }
            }
            HStack(spacing: 10) {
                Button { app.open(.community(.checkIn)) } label: { Image("checkInCard").resizable().scaledToFit() }
                    .accessibilityLabel("Daily check-in")
                Button { app.open(.community(.backpack)) } label: { Image("backpackCard").resizable().scaledToFit() }
                    .accessibilityLabel("Backpack")
            }
            VStack(spacing: 0) {
                Button { app.open(.community(.members(.blocked))) } label: { shortcutRow("Blocked Accounts", "blockedIcon") }
                Divider().overlay(.white.opacity(0.16))
                Button { app.open(.community(.language)) } label: { shortcutRow("Language", "languageIcon") }
            }
            .padding(.horizontal, 12).background(CommunityStyle.panel, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }

    private func shortcutRow(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            CommunityIcon(name: icon, size: 20)
            Text(title).font(.subheadline)
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
        }.frame(minHeight: 49).contentShape(Rectangle())
    }

    private var relations: some View {
        HStack(spacing: 10) {
            let followed = app.data.following.contains(dancer.id)
            Button {
                if app.requireAccount() { update("follow", ["id": dancer.id, "enabled": String(!followed)]) }
            } label: {
                HStack(spacing: 6) {
                    CommunityIcon(name: followed ? "followCheck" : "followPlus", size: 20)
                    Text(followed ? "Following" : "Follow")
                }
                    .frame(maxWidth: .infinity, minHeight: 46).background(Palette.mint, in: RoundedRectangle(cornerRadius: 10))
            }.disabled(changing)
            Button {
                if app.requireAccount() { app.open(.chat(dancer.id)) }
            } label: {
                HStack(spacing: 6) {
                    CommunityIcon(name: "chatIcon", size: 20)
                    Text("Message")
                }.frame(maxWidth: .infinity, minHeight: 46)
                    .background(Palette.lime, in: RoundedRectangle(cornerRadius: 10))
            }
        }.foregroundStyle(.black).font(.subheadline.weight(.semibold))
    }

    private var collectionBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 18) {
                ForEach(own ? ProfileCollection.allCases : [.videos, .photos], id: \.self) { choice in
                    Button { collection = choice } label: {
                        if collection == choice { DanceTitle(choice.rawValue) }
                        else { Text(choice.rawValue).font(.headline.bold()).foregroundStyle(.gray) }
                    }.frame(minHeight: 44)
                }
            }
        }.scrollIndicators(.hidden)
    }

    private var emptyLabel: String {
        switch collection {
        case .saved: return "No saved works yet"
        case .myPosts: return "No posts yet"
        case .videos: return "No videos yet"
        case .photos: return "No photos yet"
        }
    }

    private func update(_ action: String, _ fields: [String: String], after: @escaping () -> Void = {}) {
        guard !changing else { return }
        changing = true
        let hidesProfile = action == "block" || action == "report"
        if hidesProfile { changingVisibility?(true) }
        Task {
            defer { changing = false }
            do { try await app.mutate(action, fields); after() }
            catch {
                if hidesProfile { changingVisibility?(false) }
                app.present(error)
            }
        }
    }

    @ViewBuilder
    private func safetyPanel(_ panel: SafetyPanel) -> some View {
        Color.black.opacity(0.58).ignoresSafeArea().onTapGesture { safety = nil }
        VStack(spacing: 10) {
            VStack(spacing: 9) {
                switch panel {
                case .actions:
                    HStack(spacing: 22) {
                        safetyButton("Block", icon: "minus.circle.fill", color: .orange) {
                            safety = nil
                            confirmBlock = true
                        }
                        safetyButton("Report", icon: "exclamationmark.circle.fill", color: .yellow) { safety = .report }
                    }.padding(10)
                case .report:
                    Text("Report Type").font(.headline)
                    ForEach(["Sexual Content", "Abusive Language", "Religious Discrimination", "Incorrect Content", "Gender Discrimination"], id: \.self) { reason in
                        Button {
                            safety = nil
                            update("report", ["id": dancer.id, "kind": "account", "reason": reason]) {
                                dismiss()
                                app.notice("Report received", "Your report was submitted for review.")
                            }
                        } label: {
                            Text(reason).font(.subheadline).frame(maxWidth: .infinity, minHeight: 44)
                                .background(.white, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
            .padding(16).foregroundStyle(.black)
            .background(LinearGradient(colors: [Palette.lime, .white], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 16))
            Button { safety = nil } label: {
                CommunityIcon(name: "closeIcon", size: 24).frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Close")
        }.padding(.horizontal, 40)
    }

    private func safetyButton(_ label: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title).foregroundStyle(color)
                Text(label).font(.footnote).foregroundStyle(.white)
            }.frame(maxWidth: .infinity, minHeight: 84).background(.black, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

enum MemberListKind: String { case following = "Following", followers = "Followers", blocked = "Blocked Accounts" }

struct MemberList: View {
    @EnvironmentObject private var app: GigiStore
    let kind: MemberListKind
    @State private var unblock: Dancer?

    private var ids: [String] {
        switch kind {
        case .following: return app.data.following
        case .followers: return app.data.followers
        case .blocked: return app.data.blocked
        }
    }

    var body: some View {
        ScrollView {
            if ids.isEmpty {
                CommunityEmpty(title: "No \(kind.rawValue.lowercased()) yet")
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(ids, id: \.self) { id in
                        let profile = app.data.dancers.first { $0.id == id }
                        HStack {
                            Button {
                                if kind != .blocked { app.open(.creator(id)) }
                            } label: {
                                HStack {
                                    CommunityAvatar(dancer: profile, size: 43)
                                    Text(profile?.name ?? "Dancer").font(.subheadline.weight(.semibold))
                                    Spacer()
                                }.contentShape(Rectangle())
                            }.disabled(kind == .blocked)
                            Button {
                                if kind == .blocked {
                                    unblock = profile ?? Dancer(id: id, name: "this dancer", handle: "", bio: "")
                                } else { app.open(.chat(id)) }
                            } label: {
                                CommunityIcon(name: kind == .blocked ? "trashIcon" : "chatIcon", size: 23)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }.accessibilityLabel(kind == .blocked ? "Unblock" : "Message")
                        }
                        .padding(10).background(CommunityStyle.panel, in: RoundedRectangle(cornerRadius: 10))
                    }
                }.padding()
            }
        }
        .buttonStyle(.plain).communityPage(kind.rawValue)
        .confirmationDialog("Unblock \(unblock?.name ?? "this dancer")?",
                            isPresented: Binding(get: { unblock != nil }, set: { if !$0 { unblock = nil } }),
                            presenting: unblock) { dancer in
            Button("Unblock") { app.perform("unblock", ["id": dancer.id]) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct MemberGiftReceipts: View {
    @EnvironmentObject private var app: GigiStore
    let receipts: [GiftReceipt]

    var body: some View {
        DisclosureGroup("Gifts received · \(receipts.reduce(0) { $0 + $1.quantity })") {
            ForEach(receipts, id: \.id) { receipt in
                HStack {
                    CommunityIcon(name: "gift\(receipt.gift)", size: 35)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(GiftsScreen.names.indices.contains(receipt.gift) ? GiftsScreen.names[receipt.gift] : "Gift")
                            .font(.subheadline.weight(.semibold))
                        Text(app.data.dancers.first { $0.id == receipt.senderID }?.name ?? "Dancer").font(.caption)
                    }
                    Spacer()
                    Text("×\(receipt.quantity)").monospacedDigit()
                }
                .padding(.vertical, 4)
            }
        }.padding(12).background(CommunityStyle.panel, in: RoundedRectangle(cornerRadius: 11))
    }
}

enum CommunityRoute: Hashable {
    case settings, editProfile, checkIn, backpack, chooseGiftClip, language, members(MemberListKind)
}

struct CommunityDestination: View {
    @EnvironmentObject private var app: GigiStore
    let route: CommunityRoute

    @ViewBuilder var body: some View {
        switch route {
        case .settings: CommunitySettings()
        case .editProfile:
            if let dancer = app.data.dancers.first(where: { $0.id == app.userID }) {
                EditMemberProfile(dancer: dancer)
            } else { SharedRecovery(message: "Your profile is unavailable.").communityPage("Edit Profile") }
        case .checkIn: CheckInScreen()
        case .backpack: BackpackScreen()
        case .chooseGiftClip: GiftClipPicker()
        case .language: CommunityLanguage()
        case .members(let kind): MemberList(kind: kind)
        }
    }
}
