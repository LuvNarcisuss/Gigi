import AVFAudio
import AVFoundation
import SwiftUI

@MainActor
final class CommunityOutbox: ObservableObject {
    static let shared = CommunityOutbox()
    @Published private var contents = ChatArchive.Contents()
    @Published private var sending: Set<String> = []
    private var owner: String?
    private var archive: ChatArchive?
    private var generation = UUID()
    private let archiveRoot: URL?

    init(archiveRoot: URL? = nil) { self.archiveRoot = archiveRoot }

    func activate(_ account: String?, store: GigiStore? = nil) {
        if owner != account {
            generation = UUID()
            owner = account
            archive = nil
            sending = []
            contents = ChatArchive.Contents()
        }
        guard let account, archive == nil else { return }
        do {
            let archive = try ChatArchive(owner: account, root: archiveRoot)
            let saved = try archive.load()
            archive.cleanAttachments(keeping: saved.messages)
            self.archive = archive
            contents = saved
        } catch {
            store?.fail("Your saved messages could not be opened. Unlock your iPhone and try again.")
        }
    }

    func draft(for peer: String, owner: String?) -> String {
        guard owner != nil, self.owner == owner else { return "" }
        return contents.drafts[peer] ?? ""
    }

    func pending(for peer: String, owner: String?) -> [OutgoingMessage] {
        guard owner != nil, self.owner == owner else { return [] }
        return contents.messages.filter { $0.peer == peer }
    }

    func localPeers(owner: String?) -> Set<String> {
        guard owner != nil, self.owner == owner else { return [] }
        return Set(contents.drafts.keys).union(contents.messages.map(\.peer))
    }

    func setDraft(_ text: String, peer: String, store: GigiStore) {
        activate(store.userID, store: store)
        guard let archive, draft(for: peer, owner: store.userID) != text else { return }
        var next = contents
        next.drafts[peer] = text.isEmpty ? nil : text
        do { try commit(next, to: archive) }
        catch { store.fail("Your message draft could not be saved. Try again.") }
    }

    @discardableResult
    func enqueue(peer: String, kind: String, text: String, file: URL?, store: GigiStore) -> Bool {
        guard store.requireAccount() else { return false }
        activate(store.userID, store: store)
        guard let archive, canSend(to: peer, store: store) else { return false }
        let item = OutgoingMessage(id: UUID().uuidString.lowercased(), peer: peer, kind: kind, text: text)
        var next = contents
        next.messages.append(item)
        if kind == "text" { next.drafts[peer] = nil }
        do {
            if let file { try archive.stage(file, for: item) }
            try commit(next, to: archive)
        } catch {
            archive.cleanAttachments(keeping: contents.messages)
            store.fail("Your outgoing message could not be saved. Try again.")
            return false
        }
        send(item.id, store: store)
        return true
    }

    func attachment(for item: OutgoingMessage) -> URL? { archive?.attachment(for: item) }
    func isSending(_ id: String) -> Bool { sending.contains(id) }

    private func canSend(to peer: String, store: GigiStore) -> Bool {
        owner != nil && store.userID == owner && peer != owner && !store.data.blocked.contains(peer)
            && store.data.dancers.first(where: { $0.id == peer })?.canMessage == true
    }

    func send(_ id: String, store: GigiStore) {
        guard let archive, let item = contents.messages.first(where: { $0.id == id }),
              canSend(to: item.peer, store: store), sending.insert(id).inserted else { return }
        let session = generation
        Task {
            defer { if generation == session { sending.remove(id) } }
            do {
                guard session == generation, canSend(to: item.peer, store: store) else { return }
                var fields = ["id": id, "recipientID": item.peer, "kind": item.kind, "text": item.text]
                if let reference = item.reference {
                    fields["media"] = reference
                } else if let file = archive.attachment(for: item) {
                    let reference = try await store.upload(file, kind: item.kind)
                    guard generation == session, owner == store.userID,
                          let index = contents.messages.firstIndex(where: { $0.id == id }) else { return }
                    var next = contents
                    next.messages[index].reference = reference
                    try commit(next, to: archive)
                    fields["media"] = reference
                }
                guard session == generation, canSend(to: item.peer, store: store) else { return }
                try await store.mutate("message", fields)
                guard session == generation, owner == store.userID else { return }
                try remove([id], from: archive)
            } catch {
                guard session == generation, owner == store.userID,
                      contents.messages.contains(where: { $0.id == id }) else { return }
                store.present(error)
            }
        }
    }

    func reconcile(_ messages: [DirectMessage], store: GigiStore) {
        guard let archive, let owner, store.userID == owner else { return }
        let accepted = Set(messages.lazy.filter { $0.senderID == owner }.map(\.id))
        do { try remove(accepted, from: archive) }
        catch { store.fail("Your sent messages could not be cleared from this iPhone. Try again.") }
    }

    func discard(_ id: String, store: GigiStore) {
        guard !sending.contains(id), let archive, store.userID == owner else { return }
        do { try remove([id], from: archive) }
        catch { store.fail("Your outgoing message could not be discarded. Try again.") }
    }

    private func remove(_ ids: Set<String>, from archive: ChatArchive) throws {
        guard contents.messages.contains(where: { ids.contains($0.id) }) else { return }
        var next = contents
        next.messages.removeAll { ids.contains($0.id) }
        try commit(next, to: archive)
        archive.cleanAttachments(keeping: next.messages)
    }

    private func commit(_ next: ChatArchive.Contents, to archive: ChatArchive) throws {
        try archive.save(next)
        contents = next
    }
}

@MainActor
final class ChatAudio: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var recording = false
    @Published private(set) var requesting = false
    @Published private(set) var ready: URL?
    @Published private(set) var playing: String?
    private var recorder: AVAudioRecorder?
    private var player: AVPlayer?
    private var playbackObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var generation = UUID()
    var fail: ((String) -> Void)?

    func record() async {
        guard !recording, !requesting, ready == nil else { return }
        requesting = true
        defer { requesting = false }
        let token = generation
        let granted = await AVAudioApplication.requestRecordPermission()
        guard generation == token else { return }
        guard granted else { fail?("Allow microphone access in Settings to record a voice message."); return }
        stopPlayback()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let device = try AVAudioRecorder(url: file, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000
            ])
            device.delegate = self
            guard device.prepareToRecord(), device.record(forDuration: 60) else { throw CommunityMediaError.recording }
            recorder = device
            recording = true
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path)
        } catch {
            try? FileManager.default.removeItem(at: file)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            fail?(CommunityMediaError.recording.localizedDescription)
        }
    }

    func finishRecording() { recorder?.stop() }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in
            guard self.recorder === recorder else { return }
            self.recorder = nil
            self.recording = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            if flag { self.ready = recorder.url }
            else { try? FileManager.default.removeItem(at: recorder.url); self.fail?(CommunityMediaError.recording.localizedDescription) }
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        audioRecorderDidFinishRecording(recorder, successfully: false)
    }

    func takeRecording() -> URL? {
        stopPlayback()
        let file = ready
        ready = nil
        return file
    }

    func discardRecording() {
        if let file = takeRecording() { try? FileManager.default.removeItem(at: file) }
    }

    func toggle(id: String, source: () async throws -> URL) async {
        if playing == id { stopPlayback(); return }
        guard !recording else { return }
        stopPlayback()
        playing = id
        do {
            let url = try await source()
            guard playing == id else { return }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
            let item = AVPlayerItem(url: url)
            let newPlayer = AVPlayer(playerItem: item)
            player = newPlayer
            playbackObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                guard item.status == .failed else { return }
                Task { @MainActor in
                    guard self?.playing == id else { return }
                    self?.stopPlayback()
                    self?.fail?(CommunityMediaError.playback.localizedDescription)
                }
            }
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    if self?.playing == id { self?.stopPlayback() }
                }
            }
            newPlayer.play()
        } catch {
            guard playing == id else { return }
            stopPlayback()
            fail?(CommunityMediaError.playback.localizedDescription)
        }
    }

    func stopPlayback() {
        let ownedPlayer = player != nil
        playing = nil
        player?.pause()
        player = nil
        playbackObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        if ownedPlayer { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    func close() {
        generation = UUID()
        if let device = recorder {
            recorder = nil
            device.stop()
            try? FileManager.default.removeItem(at: device.url)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        recording = false
        discardRecording()
    }
}
