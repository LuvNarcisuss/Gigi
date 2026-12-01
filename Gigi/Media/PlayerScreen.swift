import AVFoundation
import Combine
import SwiftUI
import UIKit

private final class ClipCanvas: UIView {
    private var readiness: NSKeyValueObservation?
    override init(frame: CGRect) {
        super.init(frame: frame)
        alpha = 0
        readiness = videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                if self.videoLayer.isReadyForDisplay {
                    UIView.animate(withDuration: 0.14, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                        self.alpha = 1
                    }
                } else {
                    self.layer.removeAllAnimations()
                    self.alpha = 0
                }
            }
        }
    }

    required init?(coder: NSCoder) { nil }
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct ClipSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> ClipCanvas {
        let view = ClipCanvas()
        view.backgroundColor = .black
        view.videoLayer.videoGravity = .resizeAspect
        view.videoLayer.player = player
        return view
    }
    func updateUIView(_ view: ClipCanvas, context: Context) {
        if view.videoLayer.player !== player { view.videoLayer.player = player }
    }
}

@MainActor
private final class DancePlayback: ObservableObject {
    let player = AVPlayer()
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var playing = false
    @Published var ready = false
    @Published private(set) var hasAudio = false
    @Published var speed: Float = 1
    @Published var muted = false
    @Published var loopStart: Double?
    @Published var loopEnd: Double?
    private var clock: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var stallObserver: NSObjectProtocol?
    private var audioInspection: Task<Void, Never>?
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
        audioInspection = Task { [weak self] in
            let tracks = try? await item.asset.loadTracks(withMediaType: .audio)
            guard !Task.isCancelled, let self, self.player.currentItem === item else { return }
            self.hasAudio = tracks?.isEmpty == false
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
    func setMuted(_ value: Bool) { muted = value; player.isMuted = value }
    func rewind() {
        pause()
        initialPosition = 0
        watched = 0
        counted = false
        speed = 1
        loopStart = nil
        loopEnd = nil
        if ready { seek(0) }
    }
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
        audioInspection?.cancel()
        audioInspection = nil
        statusObserver = nil
        clock = nil
        endObserver = nil
        stallObserver = nil
        player.replaceCurrentItem(with: nil)
        ready = false
        hasAudio = false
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

private enum ClipSafetyPanel: String, Identifiable {
    case report, block
    var id: Self { self }
}

struct PlayerScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    @SceneStorage("gigiClipsPopular") private var popular = false
    @State private var order: [String]?
    @State private var muted = false
    @State private var refreshing = false
    let id: String

    private func playlist(keeping currentID: String) -> [String] {
        let clips = app.data.clips(popular: popular)
        let feed = (popular ? clips : app.ordered(clips, list: "clips-false", id: \.id)).map(\.id)
        if feed.contains(currentID) { return feed }
        let all = app.data.clips(popular: false).map(\.id)
        if all.contains(currentID) { return all }
        if app.data.works.contains(where: { $0.id == currentID && $0.authorID == app.userID }) {
            return [currentID]
        }
        return feed
    }

    var body: some View {
        let available = app.data.works.filter {
            $0.kind == "video" && !app.data.blocked.contains($0.authorID) &&
            ($0.status == "approved" || $0.authorID == app.userID)
        }
        let byID = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = order ?? playlist(keeping: id)
        let works = ids.compactMap { byID[$0] }
        ClipPager(works: works, initialID: id, close: closePlayer) { work, active, insets, advance in
            ClipPlayerPage(work: work, active: active, insets: insets,
                           muted: $muted, advance: advance, closePlayer: closePlayer,
                           refreshing: refreshing, refreshClips: { refresh(keeping: work.id) })
                .environment(\.artworkAlertsEnabled, active)
        }
        .background { Color.black.ignoresSafeArea() }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if order == nil { order = ids } }
    }

    private func refresh(keeping currentID: String) {
        guard let owner = app.userID, !refreshing else { return }
        refreshing = true
        Task {
            defer { refreshing = false }
            if await app.refresh(reorderLists: true), app.userID == owner {
                order = playlist(keeping: currentID)
            }
        }
    }

    private func closePlayer() {
        let tab = app.selectedTab
        if app.paths.indices.contains(tab), app.paths[tab].last == .player(id) {
            app.paths[tab].removeLast()
        } else {
            dismiss()
        }
    }
}

private struct ClipPlayerPage: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityVoiceOverEnabled) private var usingVoiceOver
    @StateObject private var model = DancePlayback()
    let work: Work
    let active: Bool
    let insets: EdgeInsets
    @Binding var muted: Bool
    let advance: (Int) -> Void
    let closePlayer: () -> Void
    let refreshing: Bool
    let refreshClips: () -> Void
    @State private var selected = false
    @State private var deferredError: Error?
    @State private var panel: ClipPanel?
    @State private var safetyPanel: ClipSafetyPanel?
    @State private var pendingRoute: Route?
    @State private var controls = true
    @State private var chromeOpacity = 0.0
    @State private var visible = false
    @State private var resume = true
    @State private var resumeWhenActive = false
    @State private var refreshKey = 0
    @State private var fadeKey = 0
    @State private var scrubbing = false
    @State private var scrubValue = 0.0
    @State private var resumeAfterScrub = false
    @State private var loadFailed = false
    @State private var retained: (position: Double, autoplay: Bool)?

    private var showingPanel: Bool { panel != nil || safetyPanel != nil }

    var body: some View {
        ZStack {
            Color.black
            Artwork(work.cover, fit: .fit)
                .allowsHitTesting(false).accessibilityHidden(true)
            ClipSurface(player: model.player)
                .allowsHitTesting(false).accessibilityHidden(true)
            if active {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture {
                        if controls { if model.playing { model.pause() } else if model.ready { model.play() } }
                        controls = true; fadeKey += 1
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Clip playback").accessibilityValue(work.caption)
                    .accessibilityAddTraits(.isButton).accessibilityIdentifier("player.surface")
                    .accessibilityAction { if model.playing { model.pause() } else { model.play() } }
                    .accessibilityScrollAction { edge in if edge == .bottom { advance(1) } else if edge == .top { advance(-1) } }
                    .accessibilityHidden(safetyPanel != nil)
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
                .padding(.top, insets.top).padding(.bottom, insets.bottom)
                .opacity(chromeOpacity)
                .accessibilityHidden(safetyPanel != nil)
                .task {
                    withAnimation(.easeOut(duration: 0.16)) { chromeOpacity = 1 }
                }
            }
        }
        .foregroundStyle(.white).buttonStyle(.plain)
        .onAppear { visible = true; selected = active; controls = true }
        .onChange(of: active) { _, active in
            selected = active
            controls = true
            if active {
                if let error = deferredError { app.present(error); deferredError = nil }
                if phase == .active && !showingPanel && !loadFailed { model.play() }
            } else {
                chromeOpacity = 0
                resumeWhenActive = false
                retained = nil
                model.rewind()
            }
        }
        .onChange(of: muted, initial: true) { _, value in model.setMuted(value) }
        .onDisappear {
            if selected && model.ready {
                retained = (model.position, model.wantsPlayback || (resume && (showingPanel || pendingRoute != nil)))
            }
            visible = false
            selected = false
            model.clear()
        }
        .task(id: "\(refreshKey)|\(work.media ?? "")") { await load() }
        .onChange(of: phase) { _, next in
            if next == .active {
                if selected && visible && !showingPanel && resumeWhenActive { model.play() }
                resumeWhenActive = false
            } else if next == .inactive || next == .background {
                if model.wantsPlayback { resumeWhenActive = true }
                model.pause()
            }
        }
        .onChange(of: model.playing) { _, playing in if playing { fadeKey += 1 } else { controls = true } }
        .task(id: fadeKey) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && model.playing && !usingVoiceOver && !scrubbing && !showingPanel { controls = false }
        }
        .sheet(item: $panel, onDismiss: panelDismissed) { panel in
            switch panel {
            case .creator: creatorSheet(work)
            case .discussion: DiscussionSheet(workID: work.id) { route in pendingRoute = route; self.panel = nil }
            }
        }
        .fullScreenCover(item: $safetyPanel, onDismiss: panelDismissed) { action in
            Group {
                switch action {
                case .report: MediaReportDialog(id: work.id, kind: "work")
                case .block: BlockDancerDialog(authorID: work.authorID)
                }
            }
            .presentationBackground(.clear)
        }
    }

    private func header(_ work: Work) -> some View {
        HStack(spacing: 8) {
            Button { show(.creator) } label: {
                HStack { CommunityAvatar(dancer: app.data.dancer(work.authorID), size: 32)
                    Text(app.data.dancer(work.authorID)?.name ?? "Dancer").font(.subheadline.bold()).lineLimit(1)
                }.padding(5).padding(.trailing, 7).background(.black.opacity(0.55), in: Capsule())
            }
            Spacer(minLength: 0)
            if work.authorID != app.userID {
                Button { showSafety(.report) } label: {
                    Image(systemName: "flag.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Report clip").accessibilityIdentifier("player.report")
                Button { showSafety(.block) } label: {
                    CommunityIcon(name: "blockedIcon", size: 24)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Block Dancer")
                .accessibilityIdentifier("player.block")
            }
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
                if model.hasAudio {
                    Button { muted.toggle(); fadeKey += 1 } label: {
                        Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel(model.muted ? "Unmute" : "Mute")
                }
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
                }
            }
            HStack(spacing: 6) {
                if work.status == "approved" {
                    WorkReaction(work: work, kind: .like)
                    WorkReaction(work: work, kind: .save)
                }
                Spacer(minLength: 0)
                Button(action: refreshClips) {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .disabled(refreshing)
                .accessibilityLabel("Refresh Clips")
                .accessibilityIdentifier("player.refresh")
                WorkShareLink(work: work, iconOnly: true)
                Button("Details") { app.open(.work(work.id, fromPlayer: true)) }.frame(minHeight: 44)
                    .accessibilityIdentifier("player.details")
            }.font(.caption.bold())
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
                    if dancer?.canMessage == true {
                        Spacer()
                        Button("Message") { pendingRoute = .chat(work.authorID); panel = nil }
                    }
                    Spacer()
                    Button(app.data.following.contains(work.authorID) ? "Following" : "Follow") {
                        app.perform("follow", ["id": work.authorID, "enabled": String(!app.data.following.contains(work.authorID))])
                    }
                }
            }.font(.subheadline.bold()).frame(minHeight: 48)
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.black).background(Palette.gradient).presentationDetents([.height(280), .medium])
    }

    private func pauseForPanel() {
        resume = model.wantsPlayback
        model.pause()
    }

    private func show(_ value: ClipPanel) {
        pauseForPanel()
        panel = value
    }

    private func showSafety(_ action: ClipSafetyPanel) {
        pauseForPanel()
        safetyPanel = action
    }

    private func panelDismissed() {
        if let destination = pendingRoute {
            pendingRoute = nil
            app.open(destination)
        } else if selected && resume && phase == .active && visible {
            model.play()
        }
    }

    private func report(_ error: Error) {
        loadFailed = true
        if selected && visible { app.present(error) } else { deferredError = error }
    }

    @MainActor private func load() async {
        model.clear()
        loadFailed = false
        deferredError = nil
        guard let reference = work.media, !reference.isEmpty else {
            report(ServiceProblem("There is no video available for this work.")); return
        }
        do {
            let url = try await app.mediaURL(reference)
            guard !Task.isCancelled else { return }
            model.prepare(url: url, duration: work.duration, position: retained?.position ?? 0,
                          autoplay: selected && visible && phase == .active && !showingPanel && (retained?.autoplay ?? true), onView: {
                guard work.status == "approved" else { return }
                app.perform("view", ["id": work.id])
            }, onFailure: { message in report(ServiceProblem(message)) })
        } catch {
            if !Task.isCancelled { report(error) }
        }
    }
}
