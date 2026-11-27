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

    private var contacts: [Dancer] {
        var seen = Set<String>()
        return (conversations.map(\.id) + app.data.following).compactMap { id in
            guard seen.insert(id).inserted, !app.data.blocked.contains(id) else { return nil }
            return app.data.dancers.first { $0.id == id }
        }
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
                if !contacts.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(contacts) { dancer in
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
                Divider().overlay(.white.opacity(0.2))
                if app.userID == nil {
                    CommunityEmpty(title: "Sign in to read your messages", actionTitle: "Sign In") { _ = app.requireAccount() }
                } else if conversations.isEmpty {
                    CommunityEmpty(title: "No conversations yet")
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
                                }
                            }.padding(.vertical, 8)
                        }
                    }.padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain).refreshable { await app.refresh() }
        .communityPage("").toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Mark all conversations as read?", isPresented: $markAll, titleVisibility: .visible) {
            Button("Mark All as Read") { app.perform("read", ["id": "all"]) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func preview(_ message: DirectMessage) -> String {
        switch message.kind {
        case "image": return "Photo"
        case "voice": return "Voice message"
        default: return message.text
        }
    }
}

private struct ChatPhoto: Identifiable { let id: String }

struct ChatScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var audio = ChatAudio()
    @ObservedObject private var outbox = CommunityOutbox.shared
    @State private var text = ""
    @State private var photo: PhotosPickerItem?
    @State private var selectedPhoto: ChatPhoto?
    @State private var active = false
    @State private var reading = false
    let id: String
    private var peer: Dancer? { app.data.dancers.first { $0.id == id } }
    private var blocked: Bool { app.data.blocked.contains(id) }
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
                    thread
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
        .onDisappear { active = false; audio.close() }
        .onChange(of: unread) { _, _ in markRead() }
        .onChange(of: messages.map(\.id)) { _, _ in outbox.reconcile(messages) }
        .onChange(of: phase) { _, new in
            if new != .active { audio.finishRecording(); audio.stopPlayback() }
            else { markRead() }
        }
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
        .sheet(item: $selectedPhoto) { item in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                Artwork(item.id, fit: .fit).padding(12)
                Button { selectedPhoto = nil } label: {
                    CommunityIcon(name: "closeIcon", size: 27)
                        .frame(width: 44, height: 44).contentShape(Rectangle()).padding()
                }.accessibilityLabel("Close photo")
            }.presentationDragIndicator(.visible)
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
        VStack(spacing: 5) {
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
                    }.disabled(audio.requesting).accessibilityLabel(audio.recording ? "Stop recording" : "Record a voice message")
                    if audio.recording {
                        Label("Recording…", systemImage: "waveform").font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        HStack(spacing: 3) {
                            TextField("Say hi…", text: $text, axis: .vertical).lineLimit(1...4)
                                .foregroundStyle(.black).padding(.leading, 12)
                            Button { sendText() } label: {
                                CommunityIcon(name: "sendIcon", size: 22).frame(width: 44, height: 44).contentShape(Rectangle())
                            }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Send message")
                        }.background(Color(white: 0.91), in: RoundedRectangle(cornerRadius: 21))
                        PhotosPicker(selection: $photo, matching: .images) {
                            CommunityIcon(name: "imageIcon", size: 40).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("Send a photo")
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .foregroundStyle(.black).background(.white).environment(\.colorScheme, .light)
    }

    private func sendText() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, app.requireAccount() else { return }
        guard body.unicodeScalars.count <= 4000 else { app.fail("Use up to 4,000 characters per message."); return }
        outbox.enqueue(peer: id, kind: "text", text: body, file: nil, store: app)
        text = ""
    }

    private func microphone() {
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
