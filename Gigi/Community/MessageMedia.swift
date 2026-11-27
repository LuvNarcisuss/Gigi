import AVFAudio
import AVFoundation
import SwiftUI

struct OutgoingMessage: Identifiable {
    let id: String
    let peer: String
    let kind: String
    let text: String
    let file: URL?
    var reference: String?
    var sending = false
}

@MainActor
final class CommunityOutbox: ObservableObject {
    static let shared = CommunityOutbox()
    @Published private(set) var items: [OutgoingMessage] = []
    private var owner: String?

    func activate(_ account: String?) {
        guard owner != account else { return }
        items.forEach { removeFile($0.file) }
        items = []
        owner = account
    }

    func enqueue(peer: String, kind: String, text: String, file: URL?, store: GigiStore) {
        activate(store.userID)
        guard owner != nil, store.requireAccount() else { removeFile(file); return }
        let item = OutgoingMessage(id: UUID().uuidString.lowercased(), peer: peer, kind: kind, text: text, file: file)
        items.append(item)
        send(item.id, store: store)
    }

    func send(_ id: String, store: GigiStore) {
        guard let account = owner, store.userID == account, let index = items.firstIndex(where: { $0.id == id }),
              !items[index].sending, !store.data.blocked.contains(items[index].peer) else { return }
        items[index].sending = true
        let draft = items[index]
        Task {
            do {
                var fields = ["id": draft.id, "recipientID": draft.peer, "kind": draft.kind, "text": draft.text]
                if let cached = draft.reference {
                    fields["media"] = cached
                } else if let file = draft.file {
                    let reference = try await store.upload(file, kind: draft.kind)
                    guard owner == account, store.userID == account else { return }
                    if let index = items.firstIndex(where: { $0.id == id }) { items[index].reference = reference }
                    fields["media"] = reference
                }
                guard owner == account, store.userID == account else { return }
                try await store.mutate("message", fields)
                if owner == account { discard(id) }
            } catch {
                guard owner == account, store.userID == account, let index = items.firstIndex(where: { $0.id == id }) else { return }
                items[index].sending = false
                store.present(error)
            }
        }
    }

    func reconcile(_ messages: [DirectMessage]) {
        let accepted = Set(messages.filter { $0.senderID == owner }.map(\.id))
        for item in items where accepted.contains(item.id) { discard(item.id) }
    }

    func discard(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        removeFile(items.remove(at: index).file)
    }

    private func removeFile(_ file: URL?) {
        if let file { try? FileManager.default.removeItem(at: file) }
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
