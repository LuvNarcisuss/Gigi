import AVFoundation
import Combine
import SwiftUI
import UIKit

private final class ClipCanvas: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct ClipSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> ClipCanvas {
        let view = ClipCanvas()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.videoLayer.backgroundColor = UIColor.clear.cgColor
        view.videoLayer.videoGravity = .resizeAspect
        view.videoLayer.player = player
        return view
    }
    func updateUIView(_ view: ClipCanvas, context: Context) { view.videoLayer.player = player }
}

@MainActor
private final class DancePlayback: ObservableObject {
    let player = AVPlayer()
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var playing = false
    @Published var ready = false
    @Published private(set) var aspectRatio: CGFloat?
    @Published var speed: Float = 1
    @Published var muted = false
    @Published var loopStart: Double?
    @Published var loopEnd: Double?
    private var clock: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var sizeObserver: NSKeyValueObservation?
    private var stallObserver: NSObjectProtocol?
    private var lastPosition: Double?
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var watched = 0.0
    private var counted = false
    private var seeking = false
    private var generation = UUID()
    private(set) var wantsPlayback = false
    private var initialPosition = 0.0
    private var recordView: (() -> Void)?
    private var reportFailure: ((String) -> Void)?

    func prepare(url: URL, duration: Double, position: Double, autoplay: Bool, onView: @escaping () -> Void, onFailure: @escaping (String) -> Void) {
        clear()
        self.duration = duration.isFinite ? max(duration, 0) : 0
        wantsPlayback = autoplay
        initialPosition = position
        recordView = onView
        reportFailure = onFailure
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .spectral
        player.replaceCurrentItem(with: item)
        player.isMuted = muted
        sizeObserver = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                let size = item.presentationSize
                if size.width > 0 && size.height > 0 { self.aspectRatio = size.width / size.height }
            }
        }
        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                switch item.status {
                case .readyToPlay:
                    self.ready = true
                    if item.duration.seconds.isFinite { self.duration = item.duration.seconds }
                    if self.initialPosition > 0 {
                        let position = self.initialPosition
                        self.initialPosition = 0
                        self.seek(position)
                    } else if self.wantsPlayback { self.play() }
                case .failed: self.fail("This clip could not be played. Try loading it again.")
                default: break
                }
            }
        }
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 8), queue: .main) { [weak self, weak item] time in
            Task { @MainActor in
                guard let self, let item, self.player.currentItem === item else { return }
                self.update(time.seconds)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                self.update(item.duration.seconds)
                if self.duration > 0, self.duration < 3, self.watched >= max(0.01, self.duration - 0.20) { self.acknowledgeView() }
                self.seek(self.loopStart ?? 0)
            }
        }
        stallObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                self.fail("Playback was interrupted. Try loading the clip again.")
            }
        }
    }

    private func update(_ value: Double) {
        guard value.isFinite, value >= 0, !seeking else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastPosition, playing, wantsPlayback, value > last {
            let step = value - last
            let elapsed = max(0, now - lastTick)
            if step < elapsed * Double(speed) + 0.4 { watched += min(elapsed, step / Double(speed)) }
            if watched >= 3 { acknowledgeView() }
        }
        lastTick = now
        lastPosition = value
        position = value
        if let a = loopStart, let b = loopEnd, value >= b, wantsPlayback { seek(a) }
    }

    private func acknowledgeView() {
        guard !counted else { return }
        counted = true
        recordView?()
    }

    private func fail(_ message: String) {
        ready = false
        pause()
        let action = reportFailure
        reportFailure = nil
        action?(message)
    }

    func play() {
        wantsPlayback = true
        guard ready else { return }
        playing = true
        lastPosition = position
        lastTick = ProcessInfo.processInfo.systemUptime
        player.playImmediately(atRate: speed)
    }
    func pause() {
        wantsPlayback = false
        playing = false
        lastPosition = nil
        player.pause()
    }
    func seek(_ value: Double) {
        guard value.isFinite, ready else { return }
        let seconds = min(max(value, 0), duration)
        seeking = true
        position = seconds
        lastPosition = nil
        let request = UUID()
        generation = request
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] done in
            Task { @MainActor in
                guard let self, self.generation == request else { return }
                self.seeking = false
                if done && self.wantsPlayback { self.play() }
            }
        }
    }
    func setSpeed(_ value: Float) { speed = value; if playing { play() } }
    func toggleMute() { muted.toggle(); player.isMuted = muted }
    func markLoop() {
        if loopStart == nil { loopStart = min(position, max(0, duration - 0.25)); return }
        if let a = loopStart, loopEnd == nil, position > a + 0.2 { loopEnd = position; seek(a); return }
        loopStart = nil
        loopEnd = nil
    }
    func clear() {
        generation = UUID()
        pause()
        if let clock { player.removeTimeObserver(clock) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let stallObserver { NotificationCenter.default.removeObserver(stallObserver) }
        statusObserver?.invalidate()
        sizeObserver?.invalidate()
        statusObserver = nil
        sizeObserver = nil
        aspectRatio = nil
        clock = nil
        endObserver = nil
        stallObserver = nil
        player.replaceCurrentItem(with: nil)
        ready = false
        duration = 0
        position = 0
        watched = 0
        counted = false
        speed = 1
        loopStart = nil
        loopEnd = nil
        seeking = false
        recordView = nil
        reportFailure = nil
    }
}

private enum ClipPanel: String, Identifiable { case creator, discussion
    var id: String { rawValue }
}

struct PlayerScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var usingVoiceOver
    @StateObject private var model = DancePlayback()
    let id: String
    @State private var currentID: String
    @SceneStorage("gigiClipsPopular") private var popular = false
    @State private var panel: ClipPanel?
    @State private var pendingRoute: Route?
    @State private var controls = true
    @State private var visible = false
    @State private var resume = true
    @State private var resumeWhenActive = false
    @State private var refreshKey = 0
    @State private var fadeKey = 0
    @State private var scrubbing = false
    @State private var scrubValue = 0.0
    @State private var resumeAfterScrub = false
    @State private var loadFailed = false
    @State private var retainedID: String?
    @State private var retainedPosition = 0.0
    @State private var retainedPlayback = true

    init(id: String) { self.id = id; _currentID = State(initialValue: id) }

    private var work: Work? {
        app.data.works.first { $0.id == currentID && $0.kind == "video" && !app.data.blocked.contains($0.authorID) &&
            ($0.status == "approved" || $0.authorID == app.userID) }
    }
    private var sequence: [String] {
        let feed = app.data.clips(popular: popular).map(\.id)
        if feed.contains(currentID) { return feed }
        return app.data.clips(popular: false).map(\.id)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let work {
                GeometryReader { viewport in
                    ZStack {
                        Artwork(work.cover)
                            .frame(width: viewport.size.width, height: viewport.size.height)
                            .blur(radius: 28, opaque: true)
                            .overlay(Color.black.opacity(0.55))
                        if !model.ready {
                            Artwork(work.cover, fit: .fit)
                        }
                        ClipSurface(player: model.player)
                            .aspectRatio(model.aspectRatio ?? viewport.size.width / max(1, viewport.size.height), contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(width: viewport.size.width, height: viewport.size.height).clipped()
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                Color.clear.contentShape(Rectangle())
                    .onTapGesture {
                        if controls { if model.playing { model.pause() } else if model.ready { model.play() } }
                        controls = true; fadeKey += 1
                    }
                    .gesture(DragGesture(minimumDistance: 28).onEnded { gesture in
                        guard abs(gesture.translation.height) > abs(gesture.translation.width), abs(gesture.translation.height) > 40 else { return }
                        advance(gesture.translation.height < 0 ? 1 : -1)
                    })
                    .accessibilityLabel("Clip playback")
                    .accessibilityAction { if model.playing { model.pause() } else { model.play() } }
                    .accessibilityScrollAction { edge in if edge == .bottom { advance(1) } else if edge == .top { advance(-1) } }
                VStack {
                    header(work)
                    Spacer()
                    if controls || usingVoiceOver || !model.playing {
                        if !model.ready {
                            if loadFailed { Button("Retry Playback") { refreshKey += 1 }.padding(12).background(.black.opacity(0.6), in: Capsule()) }
                            else { ProgressView().tint(.white).accessibilityLabel("Loading video") }
                        } else if !model.playing {
                            DanceAssetButton(image: "playIcon", label: "Play", size: 54) { model.play(); fadeKey += 1 }
                        }
                        Spacer()
                        footer(work)
                    }
                }
                .padding(.horizontal, 14)
                .zIndex(1)
            } else {
                VStack { SharedRecovery(message: "This clip is unavailable."); Button("Back", action: closePlayer) }
            }
        }
        .foregroundStyle(.white).buttonStyle(.plain)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { visible = true; controls = true }
        .onDisappear {
            if model.ready {
                retainedID = currentID
                retainedPosition = model.position
                retainedPlayback = model.wantsPlayback || (resume && pendingRoute != nil)
            }
            visible = false
            model.clear()
        }
        .task(id: "\(currentID)|\(refreshKey)|\(work?.media ?? "")") { await load() }
        .onChange(of: phase) { _, next in
            if next == .active {
                if visible && panel == nil && resumeWhenActive { model.play() }
                resumeWhenActive = false
            } else if next == .inactive || next == .background {
                if model.wantsPlayback { resumeWhenActive = true }
                model.pause()
            }
        }
        .onChange(of: model.playing) { _, playing in if playing { fadeKey += 1 } else { controls = true } }
        .task(id: fadeKey) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && model.playing && !usingVoiceOver && !scrubbing && panel == nil { controls = false }
        }
        .sheet(item: $panel, onDismiss: {
            if let destination = pendingRoute { pendingRoute = nil; app.open(destination) }
            else if resume && phase == .active && visible { model.play() }
        }) { panel in
            if let work {
                switch panel {
                case .creator: creatorSheet(work)
                case .discussion: DiscussionSheet(workID: work.id) { route in pendingRoute = route; self.panel = nil }
                }
            }
        }
    }

    private func header(_ work: Work) -> some View {
        HStack(spacing: 8) {
            Button { show(.creator) } label: {
                HStack { CommunityAvatar(dancer: app.data.dancer(work.authorID), size: 32)
                    Text(app.data.dancer(work.authorID)?.name ?? "Dancer").font(.subheadline.bold())
                }.padding(5).padding(.trailing, 7).background(.black.opacity(0.55), in: Capsule())
            }
            Spacer()
            Menu {
                Button("Previous Clip") { advance(-1) }.disabled(sequence.count < 2)
                Button("Next Clip") { advance(1) }.disabled(sequence.count < 2)
                Button("View Details") { app.open(.work(work.id)) }
            } label: { Image(systemName: "ellipsis.circle.fill").frame(width: 44, height: 44) }.accessibilityLabel("Clip options")
            Button(action: closePlayer) {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 34, height: 34)
                    .background(.black.opacity(0.5), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("player.close")
        }.shadow(radius: 4)
    }

    private func closePlayer() {
        model.pause()
        let tab = app.selectedTab
        if app.paths.indices.contains(tab), app.paths[tab].last == .player(id) {
            app.paths[tab].removeLast()
        } else {
            dismiss()
        }
    }

    private func footer(_ work: Work) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(work.caption).font(.headline)
            Text(work.style).font(.caption.weight(.semibold)).foregroundStyle(Palette.lime)
            HStack(spacing: 8) {
                Button { model.playing ? model.pause() : model.play(); fadeKey += 1 } label: {
                    Image(model.playing ? "pauseIcon" : "playIcon").resizable().scaledToFit()
                        .frame(width: 25, height: 25).frame(width: 44, height: 44)
                }.accessibilityLabel(model.playing ? "Pause" : "Play")
                    .accessibilityIdentifier("player.toggle")
                Text(clipTime(scrubbing ? scrubValue : model.position)).font(.caption.monospacedDigit())
                    .accessibilityIdentifier("player.elapsed")
                Slider(value: Binding(get: { scrubbing ? scrubValue : min(model.position, max(model.duration, 0.01)) }, set: { scrubValue = $0 }),
                       in: 0...max(model.duration, 0.01), onEditingChanged: { editing in
                    if editing {
                        resumeAfterScrub = model.playing; scrubValue = model.position; model.pause()
                    } else {
                        model.seek(scrubValue); if resumeAfterScrub { model.play() }; fadeKey += 1
                    }
                    scrubbing = editing
                }).tint(Palette.mint).accessibilityLabel("Playback position")
                Text(clipTime(model.duration)).font(.caption.monospacedDigit())
                Button { model.toggleMute(); fadeKey += 1 } label: {
                    Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 44, height: 44)
                }.accessibilityLabel(model.muted ? "Unmute" : "Mute")
            }
            HStack(spacing: 10) {
                Menu {
                    ForEach([Float(0.5), 0.75, 1], id: \.self) { rate in
                        Button("\(rate.formatted())×") { model.setSpeed(rate); fadeKey += 1 }
                    }
                } label: { Text("\(model.speed.formatted())×").font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Playback speed")
                Button(model.loopEnd != nil ? "Clear Loop" : model.loopStart != nil ? "End Loop" : "Start Loop") {
                    model.markLoop(); fadeKey += 1
                }.font(.caption.bold()).frame(minHeight: 44)
                Spacer()
                if work.status == "approved" {
                    Button { show(.discussion) } label: { Label("\(app.data.discussion(for: work.id).count)", systemImage: "bubble.left").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("Comments").accessibilityIdentifier("player.comments")
                    if work.authorID != app.userID {
                        DanceAssetButton(image: "giftIcon", label: "Send a gift", size: 30) { app.open(.gifts(work.id)) }
                    }
                }
            }
            if work.status == "approved" {
                HStack { WorkReaction(work: work, kind: .like); WorkReaction(work: work, kind: .save); Spacer()
                    Button("Details") { app.open(.work(work.id)) }.frame(minHeight: 44)
                        .accessibilityIdentifier("player.details")
                }.font(.caption.bold())
            }
        }
        .padding(10).background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 14))
        .padding(.bottom, 6)
    }

    private func creatorSheet(_ work: Work) -> some View {
        let dancer = app.data.dancer(work.authorID)
        return VStack(spacing: 12) {
            HStack { Text("Creator").font(.headline); Spacer(); Button { panel = nil } label: {
                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }.accessibilityLabel("Close") }
            CommunityAvatar(dancer: dancer, size: 70)
            Text(dancer?.name ?? "Dancer").font(.title2.bold())
            if let city = dancer?.city, !city.isEmpty { Text(city).font(.subheadline) }
            HStack {
                Button("View Profile") { pendingRoute = .creator(work.authorID); panel = nil }
                if work.authorID != app.userID {
                    Spacer()
                    Button("Message") { pendingRoute = .chat(work.authorID); panel = nil }
                    Spacer()
                    Button(app.data.following.contains(work.authorID) ? "Following" : "Follow") {
                        app.perform("follow", ["id": work.authorID, "enabled": String(!app.data.following.contains(work.authorID))])
                    }
                }
            }.font(.subheadline.bold()).frame(minHeight: 48)
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.black).background(Palette.gradient).presentationDetents([.height(280), .medium])
    }

    private func show(_ value: ClipPanel) { resume = model.playing; model.pause(); panel = value }

    private func advance(_ by: Int) {
        let ids = sequence
        guard ids.count > 1, let index = ids.firstIndex(of: currentID) else { return }
        model.clear()
        retainedID = nil
        currentID = ids[(index + by + ids.count) % ids.count]
        controls = true
        resume = true
    }

    @MainActor private func load() async {
        model.clear()
        loadFailed = false
        guard let work else { return }
        guard let reference = work.media, !reference.isEmpty else {
            loadFailed = true; app.fail("There is no video available for this work."); return
        }
        do {
            let url = try await app.mediaURL(reference)
            guard !Task.isCancelled, currentID == work.id else { return }
            let returning = retainedID == work.id
            model.prepare(url: url, duration: work.duration, position: returning ? retainedPosition : 0,
                          autoplay: phase == .active && panel == nil && (!returning || retainedPlayback), onView: {
                guard work.status == "approved" else { return }
                app.perform("view", ["id": work.id])
            }, onFailure: { message in loadFailed = true; app.fail(message) })
        } catch {
            if !Task.isCancelled { loadFailed = true; app.present(error) }
        }
    }
}
