import Accelerate
import AVFAudio
import AVFoundation
import Combine
import SwiftUI

private enum PreviewDeviceError: Error {
    case cameraUnavailable
    case microphoneUnavailable
}

private struct PreviewCameraFailure: Error {
    let previousCameraRunning: Bool
}

private final class ChatPreviewCamera: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "app.gigi.dance.chat-preview-camera")

    static func device(at position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

    @MainActor
    func start(at position: AVCaptureDevice.Position) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                let previous = session.inputs.first
                let wasRunning = session.isRunning
                do {
                    guard let device = Self.device(at: position) else { throw PreviewDeviceError.cameraUnavailable }
                    let input = try AVCaptureDeviceInput(device: device)
                    session.automaticallyConfiguresApplicationAudioSession = false
                    session.beginConfiguration()
                    if let previous { session.removeInput(previous) }
                    guard session.canAddInput(input) else {
                        session.commitConfiguration()
                        throw PreviewDeviceError.cameraUnavailable
                    }
                    session.addInput(input)
                    session.commitConfiguration()
                    if !session.isRunning { session.startRunning() }
                    guard session.isRunning else { throw PreviewDeviceError.cameraUnavailable }
                    continuation.resume()
                } catch {
                    if session.inputs.first !== previous {
                        session.beginConfiguration()
                        for input in session.inputs { session.removeInput(input) }
                        if wasRunning, let previous, session.canAddInput(previous) { session.addInput(previous) }
                        session.commitConfiguration()
                    }
                    if wasRunning, !session.isRunning, !session.inputs.isEmpty { session.startRunning() }
                    let restored = previous != nil && session.inputs.first === previous && session.isRunning
                    if !restored { releaseInputs() }
                    continuation.resume(throwing: PreviewCameraFailure(previousCameraRunning: restored))
                }
            }
        }
    }

    func stop() {
        queue.async { [self] in releaseInputs() }
    }

    private func releaseInputs() {
        if session.isRunning { session.stopRunning() }
        guard !session.inputs.isEmpty else { return }
        session.beginConfiguration()
        for input in session.inputs { session.removeInput(input) }
        session.commitConfiguration()
    }
}

final class ChatCallCameraSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct ChatCallCameraView: UIViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool

    func makeUIView(context: Context) -> ChatCallCameraSurface {
        let view = ChatCallCameraSurface()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = session
        return view
    }

    func updateUIView(_ view: ChatCallCameraSurface, context: Context) {
        guard let connection = view.previewLayer.connection else { return }
        if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
    }

    static func dismantleUIView(_ view: ChatCallCameraSurface, coordinator: ()) {
        view.previewLayer.session = nil
    }
}

@MainActor
final class ChatCallMedia: ObservableObject {
    @Published private(set) var ready = false
    @Published private(set) var configuring = false
    @Published private(set) var requestingMic = false
    @Published private(set) var interrupted = false
    @Published private(set) var microphoneDenied = false
    @Published private(set) var cameraDenied = false
    @Published private(set) var micOn = false
    @Published private(set) var speakerOn = true
    @Published private(set) var cameraOn = false
    @Published private(set) var level: Float = 0
    @Published private var position = AVCaptureDevice.Position.front

    var onError: ((String) -> Void)?
    var cameraSession: AVCaptureSession { camera.session }
    var mirrored: Bool { position == .front }
    var canFlip: Bool { cameraOn && ChatPreviewCamera.device(at: otherPosition) != nil }
    var canRetryCamera: Bool {
        AVCaptureDevice.authorizationStatus(for: .video) == .authorized && ChatPreviewCamera.device(at: position) != nil
    }

    private let camera = ChatPreviewCamera()
    private let audio = AVAudioSession.sharedInstance()
    private var engine: AVAudioEngine?
    private var previousAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var generation = 0
    private var observers = Set<AnyCancellable>()
    private var otherPosition: AVCaptureDevice.Position { position == .front ? .back : .front }

    func start(mode: ChatCallMode) async {
        stop()
        let attempt = generation
        interrupted = false
        configuring = true
        defer { if generation == attempt { configuring = false } }
        microphoneDenied = AVAudioApplication.shared.recordPermission == .denied
        let cameraPermission = AVCaptureDevice.authorizationStatus(for: .video)
        cameraDenied = mode == .video && cameraPermission == .denied
        observeInterruptions(for: attempt)
        guard await isForeground(attempt) else { return }
        ready = true
        guard mode == .video else { return }
        guard cameraPermission != .restricted else {
            onError?("Camera access is restricted on this iPhone.")
            return
        }
        guard cameraPermission != .denied else {
            onError?("Allow camera access in Settings to use the video preview.")
            return
        }
        guard ChatPreviewCamera.device(at: position) != nil else {
            onError?("No camera is available for this preview.")
            return
        }
        if cameraPermission != .authorized {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            guard await isForeground(attempt) else { return }
            cameraDenied = AVCaptureDevice.authorizationStatus(for: .video) == .denied
            guard allowed else {
                onError?("Allow camera access in Settings to use the video preview.")
                return
            }
        }
        await openCamera(at: position, attempt: attempt)
    }

    func flipCamera() async {
        guard ready, !configuring, canFlip else { return }
        let attempt = generation
        configuring = true
        defer { if generation == attempt { configuring = false } }
        await openCamera(at: otherPosition, attempt: attempt)
    }

    private func openCamera(at position: AVCaptureDevice.Position, attempt: Int) async {
        do {
            try await camera.start(at: position)
            guard generation == attempt else { return }
            self.position = position
            cameraOn = true
        } catch {
            guard generation == attempt else { return }
            cameraOn = (error as? PreviewCameraFailure)?.previousCameraRunning == true
            onError?("The camera could not start. Try again.")
        }
    }

    func toggleMicrophone() async {
        guard ready, !requestingMic, !configuring else { return }
        if micOn {
            stopMicrophone()
            return
        }
        let attempt = generation
        requestingMic = true
        defer { if attempt == generation { requestingMic = false } }
        let granted = await AVAudioApplication.requestRecordPermission()
        guard await isForeground(attempt) else { return }
        microphoneDenied = AVAudioApplication.shared.recordPermission == .denied
        guard granted else {
            onError?("Allow microphone access in Settings to use the microphone.")
            return
        }
        do {
            previousAudio = (audio.category, audio.mode, audio.categoryOptions)
            try audio.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
            try audio.setActive(true)
            try audio.overrideOutputAudioPort(speakerOn ? .speaker : .none)
            try startMeter()
        } catch {
            stopMicrophone()
            onError?("The microphone could not start. Check the audio input and try again.")
        }
    }

    private func startMeter() throws {
        guard audio.isInputAvailable else { throw PreviewDeviceError.microphoneUnavailable }
        let next = AVAudioEngine()
        let input = next.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw PreviewDeviceError.microphoneUnavailable }
        input.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self, weak next] buffer, _ in
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var rms: Float = 0
            vDSP_rmsqv(samples, vDSP_Stride(buffer.stride), &rms, vDSP_Length(buffer.frameLength))
            let level = max(0, min(1, (20 * log10(max(0.001, rms)) + 60) / 60))
            DispatchQueue.main.async { [weak self, weak next] in
                guard let self, let next, self.engine === next else { return }
                self.level = level
            }
        }
        do {
            try next.start()
            engine = next
            micOn = true
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
    }

    func toggleSpeaker() {
        guard ready else { return }
        let enabled = !speakerOn
        if previousAudio != nil {
            do {
                try audio.overrideOutputAudioPort(enabled ? .speaker : .none)
            } catch {
                onError?("The audio output could not be changed. Try again.")
                return
            }
        }
        speakerOn = enabled
    }

    private func isForeground(_ attempt: Int) async -> Bool {
        // A system permission sheet can return before UIKit marks the scene active.
        while generation == attempt, !Task.isCancelled, UIApplication.shared.applicationState == .inactive {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return generation == attempt && !Task.isCancelled && UIApplication.shared.applicationState == .active
    }

    private func observeInterruptions(for attempt: Int) {
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.interruptionNotification, object: audio)
            .receive(on: DispatchQueue.main).sink { [weak self] note in
                guard let self, self.generation == attempt, self.micOn,
                      note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
                self.pauseForInterruption()
            }.store(in: &observers)
        center.publisher(for: AVAudioSession.routeChangeNotification, object: audio)
            .receive(on: DispatchQueue.main).sink { [weak self] note in
                guard let self, self.generation == attempt, self.micOn,
                      let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                      reason == .newDeviceAvailable || reason == .oldDeviceUnavailable else { return }
                self.speakerOn = false
                if !self.audio.isInputAvailable { self.pauseForInterruption() }
            }.store(in: &observers)
        center.publisher(for: .AVAudioEngineConfigurationChange)
            .receive(on: DispatchQueue.main).sink { [weak self] note in
                guard let self, self.generation == attempt, let engine = self.engine,
                      note.object as? AVAudioEngine === engine, !engine.isRunning else { return }
                self.pauseForInterruption()
            }.store(in: &observers)
        center.publisher(for: AVCaptureSession.wasInterruptedNotification, object: cameraSession)
            .merge(with: center.publisher(for: AVCaptureSession.runtimeErrorNotification, object: cameraSession))
            .receive(on: DispatchQueue.main).sink { [weak self] note in
                guard let self, self.generation == attempt, self.cameraOn || self.configuring else { return }
                self.pauseForInterruption()
                if note.name == AVCaptureSession.runtimeErrorNotification { self.onError?("The camera stopped. Resume the preview to try again.") }
            }.store(in: &observers)
    }

    private func pauseForInterruption() {
        stop()
        interrupted = true
    }

    func stop() {
        generation += 1
        observers.removeAll()
        stopMicrophone()
        camera.stop()
        cameraOn = false
        ready = false
        configuring = false
        requestingMic = false
        interrupted = false
    }

    private func stopMicrophone() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        micOn = false
        level = 0
        if let previousAudio {
            try? audio.overrideOutputAudioPort(.none)
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            try? audio.setCategory(previousAudio.0, mode: previousAudio.1, options: previousAudio.2)
            self.previousAudio = nil
        }
    }
}
