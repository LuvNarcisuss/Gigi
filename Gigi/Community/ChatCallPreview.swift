import SwiftUI

enum ChatCallMode: String, CaseIterable, Identifiable {
    case voice, video

    var id: Self { self }
    var title: String { self == .voice ? "Voice Call" : "Video Call" }
    var symbol: String { self == .voice ? "phone.fill" : "video.fill" }
}

struct ChatCallPreview: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var media = ChatCallMedia()
    @State private var revision = 0
    @State private var backgrounded = false
    let mode: ChatCallMode
    let dancer: Dancer
    let owner: String

    private var eligible: Bool {
        app.userID == owner && owner != dancer.id && app.data.dancer(dancer.id) != nil && !app.data.blocked.contains(dancer.id)
    }

    var body: some View {
        ZStack {
            backdrop
            VStack(spacing: 8) {
                Text(dancer.name)
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("chat.call.nickname")
                Spacer()
                if media.configuring {
                    ProgressView().tint(.white).accessibilityLabel("Checking devices")
                } else if media.interrupted {
                    Button { revision += 1 } label: {
                        controlIcon("play.fill")
                    }
                    .accessibilityLabel("Resume call").accessibilityIdentifier("chat.call.resume")
                } else if media.canFlip {
                    Button { Task { await media.flipCamera() } } label: {
                        controlIcon("camera.rotate.fill")
                    }
                    .accessibilityLabel("Switch camera").accessibilityIdentifier("chat.call.flip")
                }
                if media.micOn {
                    ProgressView(value: Double(media.level)).frame(width: 112)
                        .tint(Palette.mint).accessibilityLabel("Microphone level")
                }
                controls.padding(.top, 6)
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 18)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.call.screen")
        .foregroundStyle(.white).buttonStyle(.plain)
        .preferredColorScheme(.dark).interactiveDismissDisabled()
        .task(id: revision) {
            guard !Task.isCancelled, phase != .background else { return }
            guard eligible else { end(); return }
            do {
                if revision > 0 { try await app.verifyChatPreview(peer: dancer.id, owner: owner) }
                guard eligible, !Task.isCancelled, !backgrounded, phase != .background else { return }
                media.onError = { app.fail($0) }
                await media.start(mode: mode)
            } catch {
                guard !Task.isCancelled, !backgrounded else { return }
                end()
                app.present(error)
            }
        }
        .onChange(of: eligible) { _, allowed in if !allowed { end() } }
        .onChange(of: phase) { _, next in
            if next == .background {
                backgrounded = true
                media.stop()
            } else if next == .active && backgrounded {
                backgrounded = false
                revision += 1
            }
        }
        .onDisappear { media.onError = nil; media.stop() }
    }

    @ViewBuilder private var backdrop: some View {
        if mode == .voice {
            LinearGradient(colors: [Color(red: 0.015, green: 0.045, blue: 0.055),
                                    Color(red: 0.04, green: 0.22, blue: 0.20)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            CommunityAvatar(dancer: dancer, size: 104)
        } else {
            Color.black.ignoresSafeArea()
            if media.cameraOn {
                ChatCallCameraView(session: media.cameraSession, mirrored: media.mirrored)
                    .ignoresSafeArea().accessibilityHidden(true)
                LinearGradient(colors: [.clear, .black.opacity(0.68)], startPoint: .center, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)
            } else if !media.configuring && !media.interrupted {
                let icon = Image(systemName: "video.slash.fill")
                    .font(.system(size: 35)).foregroundStyle(.secondary).frame(width: 66, height: 66)
                if media.cameraDenied {
                    Button(action: openSettings) { icon }.accessibilityLabel("Open camera settings")
                } else if media.canRetryCamera {
                    Button { revision += 1 } label: { icon }.accessibilityLabel("Retry camera")
                } else {
                    icon.accessibilityLabel("Camera unavailable")
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 22) {
            Button { media.toggleSpeaker() } label: {
                controlIcon(media.speakerOn ? "speaker.wave.2.fill" : "speaker.slash.fill", selected: media.speakerOn)
            }
            .accessibilityLabel("Speaker").accessibilityValue(media.speakerOn ? "On" : "Off")
            .accessibilityIdentifier("chat.call.speaker")
            .disabled(!media.ready || media.interrupted)

            Button(action: end) {
                Image(systemName: "phone.down.fill").font(.system(size: 25, weight: .bold))
                    .frame(width: 90, height: 54).background(Color.red, in: Capsule())
            }
            .accessibilityLabel("End call").accessibilityIdentifier("chat.call.end")

            Button {
                if media.microphoneDenied { openSettings() }
                else { Task { await media.toggleMicrophone() } }
            } label: {
                controlIcon(media.micOn ? "mic.fill" : "mic.slash.fill", selected: media.micOn)
            }
            .accessibilityLabel("Microphone").accessibilityValue(media.micOn ? "On" : "Off")
            .accessibilityHint(media.microphoneDenied ? "Open microphone settings" : "")
            .accessibilityIdentifier("chat.call.microphone")
            .disabled(!media.ready || media.configuring || media.requestingMic || media.interrupted)
        }
    }

    private func controlIcon(_ symbol: String, selected: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(selected ? .black : .white)
            .frame(width: 54, height: 54)
            .background(selected ? Palette.mint : Color(white: 0.18), in: Circle())
    }

    private func end() {
        media.onError = nil
        media.stop()
        dismiss()
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url) { opened in
                if !opened { app.fail("Open Settings and allow access for Gigi.") }
            }
        }
    }
}
