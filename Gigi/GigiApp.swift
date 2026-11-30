import SwiftUI

@main
struct GigiApp: App {
    @StateObject private var app = GigiStore()
    var body: some Scene {
        WindowGroup {
            GigiEntryFlow().environmentObject(app).preferredColorScheme(.dark).tint(Palette.mint)
        }
    }
}

private struct GigiEntryFlow: View {
    @EnvironmentObject private var app: GigiStore
    private enum EntryStage: Equatable { case welcome, account, community }
    @State private var stage = EntryStage.welcome
    @Environment(\.scenePhase) private var phase
    @State private var sharedWork: String?

    private struct SharedDestination: Equatable {
        let id: String
        let viewer: String
    }

    private var sharedDestination: SharedDestination? {
        guard communityActive, let sharedWork, let viewer = app.userID else { return nil }
        return SharedDestination(id: sharedWork, viewer: viewer)
    }

    var body: some View {
        entryPage
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Color.black.ignoresSafeArea(.container) }
            .task { await app.restore() }
            .task(id: app.userID) {
                CommunityOutbox.shared.activate(app.userID, store: app)
                GigiPurchases.shared.start(store: app)
            }
            .onChange(of: communityActive) { _, active in app.setActive(active) }
            .onOpenURL { url in
                guard url.scheme?.lowercased() == "gigi" else { return }
                sharedWork = SharedWorkURL.workID(in: url)
                if sharedWork == nil { app.fail("This work link is invalid.") }
            }
            .task(id: sharedDestination) {
                guard let destination = sharedDestination else { return }
                let refreshed = await app.refresh()
                guard !Task.isCancelled, destination == sharedDestination else { return }
                sharedWork = nil
                guard refreshed else { return }
                guard app.data.works.contains(where: {
                    $0.id == destination.id && $0.status == "approved" && !app.data.blocked.contains($0.authorID)
                }) else {
                    app.fail("This work is unavailable.")
                    return
                }
                if app.paths[app.selectedTab].last != .work(destination.id) {
                    app.open(.work(destination.id))
                }
            }
            .onChange(of: app.userID) { previous, current in
                if previous != nil && current == nil && stage == .community {
                    sharedWork = nil
                    stage = .account
                }
            }
    }

    private var communityActive: Bool { stage == .community && phase == .active }

    @ViewBuilder private var entryPage: some View {
        switch stage {
        case .welcome:
            WelcomeScreen { stage = .account }.disabled(!app.restored)
        case .account:
            NavigationStack {
                AccountEntry(enterCommunity: {
                    if app.userID != nil { stage = .community }
                }, close: { stage = .welcome })
                    .toolbar(.hidden, for: .navigationBar)
            }
        case .community:
            communityPage
        }
    }

    @ViewBuilder private var communityPage: some View {
        if app.loadedSnapshot {
            GigiShell()
        } else if app.initialLoadFailed {
            VStack(spacing: 16) {
                Image("emptyState").resizable().scaledToFit().frame(width: 100, height: 90)
                Button("Try Again") { Task { await app.refresh() } }
                Button("Sign Out") { app.logout() }
            }
        } else {
            ProgressView().accessibilityLabel("Loading Gigi")
        }
    }
}

private struct GigiShell: View {
    @EnvironmentObject private var app: GigiStore
    private let tabs = ["Home", "Clips", "Messages", "Profile"]
    private let normal = ["homeTab","clipsTab","messagesTab","profileTab"]
    private let selected = ["homeSelected","clipsSelected","messagesSelected","profileSelected"]

    var body: some View {
        TabView(selection: $app.selectedTab) {
            ForEach(tabs.indices, id: \.self) { i in
                NavigationStack(path: $app.paths[i]) {
                    root(i)
                        .background { SafetyReceiptAnchor { app.showSafetyReceipt(tab: i, route: nil) } }
                        .toolbar(.hidden, for:.navigationBar)
                        .safeAreaInset(edge:.bottom, spacing:0) { dock }
                        .navigationDestination(for: Route.self) { route in
                            destination(route).background { SafetyReceiptAnchor { app.showSafetyReceipt(tab: i, route: route) } }
                        }
                }.tag(i).toolbar(.hidden, for: .tabBar)
            }
        }.background(.black).environment(\.colorScheme,.dark)
    }
    private var dock: some View {
        HStack(spacing:0) {
            ForEach(tabs.indices, id: \.self) { i in
                Button {
                    if app.selectedTab == i { app.paths[i] = [] }
                    else { app.selectedTab = i }
                } label: {
                    Image(app.selectedTab == i ? selected[i] : normal[i])
                        .resizable().scaledToFit().frame(width:28,height:28)
                        .frame(maxWidth:.infinity,minHeight:51)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(tabs[i]).accessibilityAddTraits(app.selectedTab == i ? .isSelected : [])
            }
        }.buttonStyle(.plain).padding(.top,3)
            .background(Color.white.ignoresSafeArea(edges:.bottom))
    }
    @ViewBuilder private func root(_ i: Int) -> some View {
        switch i { case 0: HomeScreen(); case 1: ClipsScreen(); case 2: MessagesScreen(); default: ProfileScreen() }
    }
    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .work(let id): WorkScreen(id:id)
        case .player(let id): PlayerScreen(id:id)
        case .creator(let id): CreatorScreen(id:id)
        case .chat(let id): ChatScreen(id:id)
        case .composer(let challenge): ComposerScreen(challengeID:challenge)
        case .challenge(let id): ChallengeScreen(id:id)
        case .wallet: WalletScreen()
        case .gifts(let id): GiftsScreen(id:id)
        case .community(let route): CommunityDestination(route:route)
        case .terms: AgreementReader(document:.terms)
        case .privacy: AgreementReader(document:.privacy)
        }
    }
}
