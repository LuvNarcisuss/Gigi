import AVFAudio
import PhotosUI
import SwiftUI

private enum MessageTime {
    static let plain = ISO8601DateFormatter()
    static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func date(_ value: String) -> Date { fractional.date(from: value) ?? plain.date(from: value) ?? .distantPast }

    static func label(_ value: String, short: Bool = false) -> String {
        let date = date(value)
        guard date != .distantPast else { return "" }
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(date: .abbreviated, time: short ? .omitted : .shortened)
    }
}

struct MessagesScreen: View {
    @EnvironmentObject private var app: GigiStore
    @State private var markAll = false
    private struct Conversation: Identifiable {
        let id: String
        let last: DirectMessage
        let unread: Int
    }

    private var conversations: [Conversation] {
        guard let owner = app.userID else { return [] }
        let groups = Dictionary(grouping: app.data.messages.filter { $0.senderID == owner || $0.recipientID == owner }) {
            $0.senderID == owner ? $0.recipientID : $0.senderID
        }
        return groups.compactMap { peer, messages in
            guard !app.data.blocked.contains(peer),
                  let last = messages.max(by: { MessageTime.date($0.createdAt) < MessageTime.date($1.createdAt) }) else { return nil }
            return Conversation(id: peer, last: last, unread: messages.filter { $0.recipientID == owner && !$0.read }.count)
        }.sorted { MessageTime.date($0.last.createdAt) > MessageTime.date($1.last.createdAt) }
    }

    private var friends: [Dancer] {
        let followed = Set(app.data.following)
        let blocked = Set(app.data.blocked)
        return app.data.dancers.filter { followed.contains($0.id) && !blocked.contains($0.id) && $0.id != app.userID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    DanceTitle("Messages")
                    Spacer()
                    Button {
                        if app.requireAccount() { markAll = true }
                    } label: {
                        CommunityIcon(name: "clearInbox", size: 22).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .disabled(!conversations.contains { $0.unread > 0 })
                    .accessibilityLabel("Mark all as read")
                }.padding(.horizontal, 16)
                if app.userID != nil && friends.isEmpty {
                    welcomeCard
                        .padding(.horizontal, 16)
                } else if !friends.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(app.ordered(friends, list: "inbox-contacts", tab: 2, id: \.id)) { dancer in
                                Button { app.open(.chat(dancer.id)) } label: {
                                    CommunityAvatar(dancer: dancer, size: 53)
                                        .overlay(alignment: .bottom) {
                                            CommunityIcon(name: "chatIcon", size: 18)
                                                .padding(.horizontal, 8)
                                                .background(Palette.gradient, in: Capsule()).offset(y: 4)
                                        }.padding(.bottom, 6)
                                }.accessibilityLabel("Message \(dancer.name)")
                            }
                        }.padding(.horizontal, 16)
                    }.scrollIndicators(.hidden)
                }
                if !friends.isEmpty || !conversations.isEmpty {
                    Divider().overlay(.white.opacity(0.2))
                }
                if app.userID == nil {
                    CommunityEmpty(title: "Sign in to read your messages", actionTitle: "Sign In") { _ = app.requireAccount() }
                } else if conversations.isEmpty {
                    if !friends.isEmpty {
                        CommunityEmpty(title: "No conversations yet")
                    }
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(conversations) { thread in
                            let dancer = app.data.dancers.first { $0.id == thread.id }
                            HStack(spacing: 10) {
                                Button { app.open(.creator(thread.id)) } label: { CommunityAvatar(dancer: dancer) }
                                    .accessibilityLabel("View \(dancer?.name ?? "dancer") profile")
                                Button { app.open(.chat(thread.id)) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(dancer?.name ?? "Dancer").font(.headline)
                                            Text(preview(thread.last)).font(.subheadline).foregroundStyle(.gray).lineLimit(1)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 5) {
                                            Text(MessageTime.label(thread.last.createdAt, short: true)).font(.caption).foregroundStyle(.gray)
                                            if thread.unread > 0 {
                                                Text("\(thread.unread)").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(.orange, in: Capsule())
                                            }
                                        }
                                    }.contentShape(Rectangle())
                                }.accessibilityIdentifier("messages.thread." + thread.id)
                            }.padding(.vertical, 8)
                        }
                    }.padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain).refreshable { await app.refresh(reorderLists: true) }
        .communityPage("").toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Mark all conversations as read?", isPresented: $markAll, titleVisibility: .visible) {
            Button("Mark All as Read") { app.perform("read", ["id": "all"]) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var welcomeCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome to Messages")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Follow a dancer to add your first friend.")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.8))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image("clipDancers").resizable().scaledToFit()
                    .frame(width: 74, height: 84).accessibilityHidden(true)
            }
            PrimaryButton("Find Dancers") { app.open(.community(.findDancers)) }
                .accessibilityIdentifier("messages.findDancers")
        }
        .padding(18)
        .background(LinearGradient(colors: [Color(red: 0.09, green: 0.16, blue: 0.14), Color(white: 0.09)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.mint.opacity(0.25)) }
    }

    private func preview(_ message: DirectMessage) -> String {
        switch message.kind {
        case "image": return "Photo"
        case "voice": return "Voice message"
        default: return message.text
        }
    }
}

struct FindDancersScreen: View {
    @EnvironmentObject private var app: GigiStore
    @State private var search = ""

    private var dancers: [Dancer] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let blocked = Set(app.data.blocked)
        return app.data.dancers.filter { dancer in
            dancer.id != app.userID && !dancer.isStudioPublisher && !blocked.contains(dancer.id)
                && (query.isEmpty || dancer.name.localizedCaseInsensitiveContains(query)
                    || ("@" + dancer.handle).localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if dancers.isEmpty {
                    CommunityEmpty(title: search.isEmpty ? "No dancers available yet" : "No dancers found")
                }
                ForEach(dancers) { dancer in
                    let followed = app.data.following.contains(dancer.id)
                    HStack(spacing: 10) {
                        Button { app.open(.creator(dancer.id)) } label: {
                            HStack(spacing: 10) {
                                CommunityAvatar(dancer: dancer, size: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(dancer.name).font(.headline)
                                    Text("@" + dancer.handle).font(.caption).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }
                        Button {
                            app.perform("follow", ["id": dancer.id, "enabled": String(!followed)])
                        } label: {
                            Text(followed ? "Following" : "Follow")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(followed ? Color.white : Color.black)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(followed ? Color(white: 0.24) : Palette.mint, in: Capsule())
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel((followed ? "Unfollow " : "Follow ") + dancer.name)
                    }
                    .padding(12).background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 14))
                }
            }.padding(16)
        }
        .buttonStyle(.plain)
        .communityPage("Find Dancers")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or username")
    }
}

private struct ChatPhoto: Identifiable { let id: String }

private struct ChatPreviewSelection: Identifiable {
    let id: ChatCallMode
    let owner: String
    let dancer: Dancer
}

struct ChatScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var audio = ChatAudio()
    @ObservedObject private var outbox = CommunityOutbox.shared
    @State private var text = ""
    @State private var photo: PhotosPickerItem?
    @State private var selectedPhoto: ChatPhoto?
    @State private var actionsExpanded = false
    @State private var choosingPhoto = false
    @State private var preview: ChatPreviewSelection?
    @State private var checkingPreview = false
    @FocusState private var editingMessage: Bool
    @State private var active = false
    @State private var reading = false
    let id: String
    private var peer: Dancer? { app.data.dancers.first { $0.id == id } }
    private var blocked: Bool { app.data.blocked.contains(id) }
    private var showingThread: Bool { active && app.paths[app.selectedTab].last == .chat(id) }
    private var messages: [DirectMessage] {
        guard let owner = app.userID else { return [] }
        return app.data.messages.filter {
            ($0.senderID == owner && $0.recipientID == id) || ($0.senderID == id && $0.recipientID == owner)
        }.sorted { MessageTime.date($0.createdAt) < MessageTime.date($1.createdAt) }
    }
    private var pending: [OutgoingMessage] {
        let delivered = Set(messages.map(\.id))
        return outbox.items.filter { $0.peer == id && !delivered.contains($0.id) }
    }
    private var unread: [String] { messages.filter { $0.senderID == id && !$0.read }.map(\.id) }
    private var bottomID: String? { pending.last?.id ?? messages.last?.id }

    var body: some View {
        Group {
            if app.userID == nil {
                CommunityEmpty(title: "Sign in to send a message", actionTitle: "Sign In") { _ = app.requireAccount() }
            } else if blocked || peer == nil {
                SharedRecovery(message: "This conversation is unavailable.")
            } else {
                VStack(spacing: 0) {
                    thread.disabled(checkingPreview)
                    composer
                }
            }
        }
        .communityPage("")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button { app.open(.creator(id)) } label: {
                    HStack(spacing: 7) {
                        CommunityAvatar(dancer: peer, size: 34)
                        Text(peer?.name ?? "Dancer").font(.headline).foregroundStyle(.white)
                    }
                }.disabled(blocked || peer == nil)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Profile") { app.open(.creator(id)) }
                    .font(.caption.bold()).disabled(blocked || peer == nil)
            }
        }
        .onAppear {
            active = true
            outbox.activate(app.userID)
            audio.fail = { app.fail($0) }
            markRead()
        }
        .onDisappear {
            active = false
            actionsExpanded = false
            if preview == nil { audio.close() }
        }
        .onChange(of: editingMessage) { _, editing in if editing { actionsExpanded = false } }
        .onChange(of: app.userID) { _, _ in audio.close() }
        .onChange(of: unread) { _, _ in markRead() }
        .onChange(of: messages.map(\.id)) { _, _ in outbox.reconcile(messages) }
        .onChange(of: phase) { _, new in
            if new == .background { actionsExpanded = false }
            if new != .active { audio.finishRecording(); audio.stopPlayback() }
            else { markRead() }
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
        .task(id: photo) {
            guard let photo, let owner = app.userID else { return }
            do {
                let file = try await CommunityPhoto.file(for: photo)
                guard active, !Task.isCancelled, app.userID == owner, !blocked else {
                    try? FileManager.default.removeItem(at: file)
                    return
                }
                outbox.enqueue(peer: id, kind: "image", text: "", file: file, store: app)
                self.photo = nil
            } catch { if !Task.isCancelled { app.fail(CommunityMediaError.image.localizedDescription) } }
        }
        .fullScreenCover(item: $selectedPhoto) { item in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                Artwork(item.id).ignoresSafeArea(.container)
                Button { selectedPhoto = nil } label: {
                    CommunityIcon(name: "closeIcon", size: 27)
                        .frame(width: 44, height: 44).contentShape(Rectangle()).padding()
                }.accessibilityLabel("Close photo")
            }
        }
        .fullScreenCover(item: $preview) { selection in
            ChatCallPreview(mode: selection.id, dancer: selection.dancer, owner: selection.owner)
        }
    }

    private var thread: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 13) {
                    if messages.isEmpty && pending.isEmpty { CommunityEmpty(title: "Start a conversation") }
                    ForEach(messages) { message in
                        VStack(spacing: 6) {
                            Text(MessageTime.label(message.createdAt)).font(.caption2).foregroundStyle(.gray)
                            bubble(isMine: message.senderID == app.userID) {
                                messageBody(message)
                            }
                        }.id(message.id)
                    }
                    ForEach(pending) { item in
                        VStack(alignment: .trailing, spacing: 3) {
                            bubble(isMine: true) {
                                if item.kind == "image", let file = item.file, let image = UIImage(contentsOfFile: file.path) {
                                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 180, maxHeight: 180)
                                } else { Text(item.kind == "voice" ? "Voice message" : item.text) }
                            }
                            if item.sending {
                                ProgressView().controlSize(.mini).accessibilityLabel("Sending")
                            } else {
                                HStack {
                                    Button("Discard") { outbox.discard(item.id) }
                                    Button("Retry") { outbox.send(item.id, store: app) }
                                }.font(.caption.bold()).foregroundStyle(Palette.mint).frame(minHeight: 44)
                            }
                        }.id(item.id)
                    }
                }.padding(16)
            }
            .refreshable { await app.refresh() }
            .onAppear { if let bottomID { reader.scrollTo(bottomID, anchor: .bottom) } }
            .onChange(of: bottomID) { _, last in if let last { withAnimation { reader.scrollTo(last, anchor: .bottom) } } }
        }
    }

    private func bubble<Content: View>(isMine: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            if isMine { Spacer(minLength: 40) }
            content().foregroundStyle(.black).padding(12)
                .background(isMine ? Palette.mint : .white, in: RoundedRectangle(cornerRadius: 13))
            if !isMine { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder private func messageBody(_ message: DirectMessage) -> some View {
        if message.kind == "image", let ref = message.media {
            Button { selectedPhoto = ChatPhoto(id: ref) } label: {
                Artwork(ref, fit: .fit).frame(width: 160, height: 140).clipped()
            }.accessibilityLabel("Open photo")
        } else if message.kind == "voice", let ref = message.media {
            Button {
                Task { await audio.toggle(id: message.id) { try await app.mediaURL(ref) } }
            } label: {
                Label(audio.playing == message.id ? "Stop playback" : "Voice message",
                      systemImage: audio.playing == message.id ? "stop.fill" : "waveform")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 30)
            }
        } else { Text(message.text).textSelection(.enabled) }
    }

    private var composer: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                composerInput
                if !audio.recording {
                    Button {
                        editingMessage = false
                        actionsExpanded.toggle()
                    } label: {
                        CommunityIcon(name: "addIcon", size: 40)
                            .rotationEffect(.degrees(actionsExpanded ? 45 : 0))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("chat.actions.toggle")
                    .accessibilityLabel(actionsExpanded ? "Hide chat actions" : "Show chat actions")
                    .disabled(audio.requesting || checkingPreview)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            if actionsExpanded {
                actionTray.transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .foregroundStyle(.black)
        .clipped()
        .background { Color.white.ignoresSafeArea(.container, edges: .bottom) }
        .environment(\.colorScheme, .light)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: actionsExpanded)
    }

    @ViewBuilder private var composerInput: some View {
        if let file = audio.ready {
            HStack {
                Button {
                    Task { await audio.toggle(id: file.absoluteString) { file } }
                } label: {
                    Label(audio.playing == file.absoluteString ? "Stop" : "Preview", systemImage: "waveform")
                }
                Spacer()
                Button("Discard") { audio.discardRecording() }
                Button("Send") {
                    if let file = audio.takeRecording() { outbox.enqueue(peer: id, kind: "voice", text: "", file: file, store: app) }
                }.bold()
            }.font(.subheadline).frame(minHeight: 44)
        } else {
            HStack(spacing: 5) {
                Button { microphone() } label: {
                    if audio.recording {
                        Image(systemName: "stop.circle.fill").foregroundStyle(.red).font(.title).frame(width: 44, height: 44).contentShape(Rectangle())
                    } else {
                        CommunityIcon(name: "micIcon", size: 40).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                }.disabled(audio.requesting || checkingPreview).accessibilityLabel(audio.recording ? "Stop recording" : "Record a voice message")
                if audio.recording {
                    Label("Recording…", systemImage: "waveform").font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 3) {
                        TextField("Say hi…", text: $text, axis: .vertical).lineLimit(1...4)
                            .foregroundStyle(.black).padding(.leading, 12)
                            .focused($editingMessage)
                            .accessibilityIdentifier("chat.message.draft")
                        Button { sendText() } label: {
                            CommunityIcon(name: "sendIcon", size: 22).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Send message")
                    }.background(Color(white: 0.91), in: RoundedRectangle(cornerRadius: 21))
                }
            }
        }
    }

    private var actionTray: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .top, spacing: 6) {
                Button {
                    actionsExpanded = false
                    choosingPhoto = true
                } label: {
                    trayLabel("Photo") { CommunityIcon(name: "imageIcon", size: 44) }
                }
                .accessibilityLabel("Send a photo")
                .accessibilityIdentifier("chat.actions.photo")
                if app.userID != id {
                    ForEach(ChatCallMode.allCases) { mode in
                        Button { openPreview(mode) } label: {
                            trayLabel(mode.title) {
                                Image(systemName: mode.symbol).font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(.black.opacity(0.8)).frame(width: 44, height: 44)
                                    .background(Palette.gradient, in: Circle())
                            }
                        }
                        .accessibilityIdentifier("chat.call.\(mode.rawValue)")
                    }
                }
            }
            .buttonStyle(.plain).padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 10)
        }
    }

    private func trayLabel<Icon: View>(_ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 6) {
            icon().accessibilityHidden(true)
            Text(title).font(.footnote.weight(.medium)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
    }

    private func openPreview(_ mode: ChatCallMode) {
        guard showingThread, !checkingPreview, !audio.recording, !audio.requesting, preview == nil,
              let owner = app.userID, owner != id, !blocked, peer != nil else { return }
        checkingPreview = true
        actionsExpanded = false
        editingMessage = false
        audio.stopPlayback()
        Task {
            defer { checkingPreview = false }
            do {
                try await app.verifyChatPreview(peer: id, owner: owner)
                guard showingThread, phase == .active, app.userID == owner, !blocked, let peer,
                      !audio.recording, !audio.requesting, selectedPhoto == nil else { return }
                audio.stopPlayback()
                preview = ChatPreviewSelection(id: mode, owner: owner, dancer: peer)
            } catch {
                if showingThread && app.userID == owner { app.present(error) }
            }
        }
    }

    private func sendText() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, app.requireAccount() else { return }
        guard body.unicodeScalars.count <= 4000 else { app.fail("Use up to 4,000 characters per message."); return }
        actionsExpanded = false
        outbox.enqueue(peer: id, kind: "text", text: body, file: nil, store: app)
        text = ""
    }

    private func microphone() {
        actionsExpanded = false
        if audio.recording { audio.finishRecording(); return }
        if AVAudioApplication.shared.recordPermission == .denied,
           let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url) { opened in if !opened { app.fail("Open Settings and allow microphone access for Gigi.") } }
        } else {
            Task { await audio.record() }
        }
    }

    private func markRead() {
        guard active, phase == .active, !unread.isEmpty, !blocked, !reading else { return }
        reading = true
        Task {
            defer { reading = false }
            do { try await app.mutate("read", ["id": id]) }
            catch { app.present(error) }
        }
    }
}
