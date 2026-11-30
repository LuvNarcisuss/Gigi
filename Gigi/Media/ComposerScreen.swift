import AVFoundation
import AVKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum ComposerPanel: Hashable, Identifiable {
    case camera, library, preview(URL)
    var id: Self { self }
}

struct ComposerScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let challengeID: String?
    var revision: Work? = nil
    @State private var library: MediaDraftLibrary?
    @State private var regularLibrary: MediaDraftLibrary?
    @State private var owner: String?
    @State private var draft = DanceDraft()
    @State private var savedPosts: [MediaDraftLibrary.SavedPost] = []
    @State private var choosingDraft = false
    @State private var panel: ComposerPanel?
    @State private var busy = false
    @State private var choosing = false
    @State private var confirmUnlock = false
    @State private var needCoins = false
    @State private var submitted = false
    @State private var frameSelection = 0.0
    @State private var permissionDenied = false
    @State private var status = ""
    @FocusState private var typing: Bool
    private let styles = ["Hip-Hop", "K-pop", "Jazz", "Contemporary", "House", "Breaking", "Ballet", "Freestyle", "Other"]

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        DanceTitle(revision == nil ? "Create a Post" : "Edit Submission")
                        Spacer()
                        if draft.hasMedia {
                            Button("Preview") { preview() }.font(.subheadline.bold()).frame(minHeight: 44)
                        }
                    }
                    HStack(spacing: 3) {
                        Button { record() } label: { Label("Record", systemImage: "video.fill").frame(maxWidth: .infinity, minHeight: 44) }
                            .background(Palette.gradient, in: RoundedRectangle(cornerRadius: 9))
                        Button { panel = .library } label: { Label("Upload", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity, minHeight: 44) }
                    }.font(.headline).foregroundStyle(.black).padding(4).background(.white, in: RoundedRectangle(cornerRadius: 11))
                    if permissionDenied || cameraDenied {
                        Button("Open Camera and Microphone Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }.font(.subheadline).foregroundStyle(Palette.mint)
                    }
                    mediaCard
                    if draft.kind == "video", draft.file != nil, draft.duration > 0 { trimControls }
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Add a caption…", text: Binding(get: { draft.caption }, set: { value in
                            var remaining = 50
                            let caption = String(value.prefix { character in
                                remaining -= character.unicodeScalars.count
                                return remaining >= 0
                            })
                            edit { $0.caption = caption }
                        }), axis: .vertical).lineLimit(3...5).focused($typing)
                            .accessibilityIdentifier("post.caption")
                            .submitLabel(.done).onSubmit { typing = false }
                            .environment(\.colorScheme, .light).foregroundStyle(.black)
                        Text("\(draft.caption.unicodeScalars.count)/50").font(.caption.monospacedDigit()).frame(maxWidth: .infinity, alignment: .trailing)
                            .foregroundStyle(.gray)
                    }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 12))
                    HStack { Text("Dance Style").font(.headline); Spacer()
                        Picker("Dance style", selection: Binding(get: { draft.style }, set: { value in edit { $0.style = value } })) {
                            ForEach(styles.contains(draft.style) ? styles : styles + [draft.style], id: \.self) { style in Text(style).tag(style) }
                        }.tint(Palette.mint)
                    }
                    if let selected = draft.challengeID {
                        HStack {
                            Image(systemName: "flag.checkered").foregroundStyle(Palette.lime)
                            Text(app.data.challenges.first { $0.id == selected }?.title ?? "Challenge").font(.subheadline.bold())
                            Spacer()
                            Button(app.data.challenges.first { $0.id == selected }?.acceptsEntries(at: .now) == true ? "Remove" : "Make Regular Post") {
                                edit { $0.challengeID = nil }
                            }.font(.caption).frame(minHeight: 44)
                        }
                    }
                    Toggle("I have the rights to share this media and its music.", isOn: Binding(get: { draft.rightsConfirmed }, set: { value in
                        edit { $0.rightsConfirmed = value }
                    })).font(.subheadline).tint(Palette.mint).accessibilityIdentifier("post.rights")
                    if !app.data.postingUnlocked {
                        Text("A one-time 10-coin unlock covers video and photo posts.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if busy && !status.isEmpty {
                        HStack { ProgressView().tint(Palette.mint); Text(status).font(.subheadline) }
                    }
                    PrimaryButton(app.data.postingUnlocked ? "Submit for Review" : "Unlock Posting · 10 Coins") { initiateSubmission() }
                }
                .padding(16).padding(.bottom, 16)
                .disabled(busy || library == nil || submitted)
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("post.scroll")
            if submitted { receipt }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if let regularLibrary, savedPosts.contains(where: { $0.id != regularLibrary.folder }), !submitted {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Saved Drafts") { openDraftPicker() }
                        .disabled(busy).accessibilityIdentifier("post.savedDrafts")
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                if typing {
                    Spacer()
                    Button("Done") { typing = false }.accessibilityIdentifier("post.caption.done")
                }
            }
        }
        .navigationBarBackButtonHidden(busy || submitted)
        .task(id: app.userID) { restore() }
        .sheet(isPresented: $choosingDraft) {
            NavigationStack {
                List {
                    ForEach(savedPosts) { saved in
                        Button {
                            guard owner == app.userID, owner != nil else { return }
                            load(saved.library, challenge: saved.draft.challengeID)
                            choosingDraft = false
                        } label: {
                            HStack(spacing: 12) {
                                if let cover = saved.library.url(saved.draft.cover) {
                                    DraftCover(url: cover).frame(width: 58, height: 58)
                                        .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(saved.draft.caption.isEmpty ? "Untitled Post" : saved.draft.caption)
                                        .font(.headline)
                                    if let challenge = saved.draft.challengeID {
                                        Text(app.data.challenges.first { $0.id == challenge }?.title ?? "Challenge entry")
                                            .font(.subheadline)
                                    }
                                    Text(saved.modified.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("post.savedDraft." + saved.draft.id)
                    }
                    if let regular = regularLibrary,
                       !savedPosts.contains(where: { $0.id == regular.folder }) {
                        Button("New Regular Post") { load(regular, challenge: nil); choosingDraft = false }
                    }
                }
                .navigationTitle("Saved Drafts")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosingDraft = false } } }
            }
        }
        .fullScreenCover(item: $panel) { panel in
            switch panel {
            case .library: DanceLibraryPicker(videoOnly: draft.challengeID != nil, result: receive)
            case .camera: DanceCamera(result: receive).ignoresSafeArea()
            case .preview(let url):
                DancePreview(url: url, kind: draft.kind, start: draft.trimStart, end: draft.trimEnd)
            }
        }
        .confirmationDialog("Choose Media", isPresented: $choosing, titleVisibility: .visible) {
            Button("Record Video") { record() }
            Button(draft.challengeID == nil ? "Choose a Photo or Video" : "Choose a Video") { panel = .library }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Posting requires 10 Coins", isPresented: $needCoins, titleVisibility: .visible) {
            Button("Open Wallet") { app.open(.wallet) }
            Button("Keep Draft", role: .cancel) {}
        } message: {
            Text("Your balance is \(app.data.balance) Coins. Your draft is saved on this iPhone.")
        }
        .confirmationDialog("Unlock posting for 10 Coins?", isPresented: $confirmUnlock, titleVisibility: .visible) {
            Button("Unlock and Submit") { submit() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The one-time charge applies when your submission is accepted for review.") }
    }

    private var cameraDenied: Bool {
        [AVMediaType.video, .audio].contains { type in
            let status = AVCaptureDevice.authorizationStatus(for: type)
            return status == .denied || status == .restricted
        }
    }

    private var mediaCard: some View {
        ZStack {
            if draft.hasMedia {
                if let local = library?.url(draft.cover) {
                    DraftCover(url: local)
                } else { Artwork(draft.coverReference ?? draft.mediaReference) }
            } else {
                Color.white
                VStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill").font(.system(size: 35)).foregroundStyle(Palette.mint)
                    Text("Add Media").font(.subheadline.bold()).foregroundStyle(.black)
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: 250).clipped()
        .overlay(alignment: .topTrailing) {
            if draft.hasMedia {
                Button { removeMedia() } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.white, .black.opacity(0.6)).frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Remove media")
            }
        }
        .overlay(alignment: .bottom) {
            if draft.hasMedia {
                Button("Replace Media") { choosing = true }.font(.caption.bold()).foregroundStyle(.black)
                    .padding(.horizontal, 14).frame(minHeight: 44).background(.white, in: Capsule()).padding(10)
            } else {
                Button { choosing = true } label: { Color.clear.contentShape(Rectangle()) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Choose media")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 30)
    }

    private var trimControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("Trim Clip").font(.headline); Spacer()
                Text("\(clipTime(draft.trimStart)) – \(clipTime(draft.trimEnd))").font(.caption.monospacedDigit())
                    .accessibilityIdentifier("post.range")
            }
            let minimum = min(0.25, draft.duration)
            if draft.duration > minimum {
                Text("Start").font(.caption)
                Slider(value: Binding(get: { draft.trimStart }, set: { start in
                    setTrim(start: start, end: min(draft.duration, min(start + 60, max(draft.trimEnd, start + minimum))))
                }), in: 0...max(0.001, draft.duration - minimum), onEditingChanged: { editing in if !editing { reconcileCover() } })
                    .accessibilityLabel("Trim start")
                Text("End").font(.caption)
                let lower = min(draft.duration, draft.trimStart + minimum)
                let upper = min(draft.duration, draft.trimStart + 60)
                if upper > lower {
                    Slider(value: Binding(get: { max(lower, min(upper, draft.trimEnd)) }, set: { end in setTrim(start: draft.trimStart, end: end) }),
                           in: lower...upper, onEditingChanged: { editing in if !editing { reconcileCover() } })
                        .accessibilityLabel("Trim end")
                }
            }
            HStack { Text("Cover Frame").font(.headline); Spacer(); Text(clipTime(frameSelection)).font(.caption.monospacedDigit()) }
            let last = max(draft.trimStart, draft.trimEnd - min(0.05, draft.clipDuration / 2))
            if last > draft.trimStart {
                Slider(value: Binding(get: { min(max(frameSelection, draft.trimStart), last) }, set: { frameSelection = $0 }),
                       in: draft.trimStart...last, onEditingChanged: { editing in if !editing { setCover(frameSelection) } })
                    .accessibilityLabel("Cover frame")
            }
        }.tint(Palette.mint)
    }

    private var receipt: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
            ZStack {
                Image("ticket").resizable().scaledToFit().accessibilityHidden(true)
                VStack(spacing: 12) {
                    Text("Submitted for Review").font(.title3.bold()).multilineTextAlignment(.center)
                    Text("Track your submission in My Posts.").font(.subheadline)
                    Button("Done") { dismiss() }.font(.headline).foregroundStyle(.white)
                        .padding(.horizontal, 25).frame(minHeight: 44).background(.black, in: Capsule())
                }.foregroundStyle(.black).padding(.horizontal, 25)
            }.frame(maxWidth: 350).padding(.horizontal, 18)
        }.accessibilityAddTraits(.isModal)
    }

    private func restore() {
        if let owner, owner == app.userID, library != nil { return }
        owner = app.userID
        library = nil
        regularLibrary = nil
        draft = DanceDraft()
        savedPosts = []
        choosingDraft = false
        guard let account = owner else { return }
        do {
            let store = try MediaDraftLibrary(account: account, challengeID: challengeID, revision: revision)
            load(store, challenge: challengeID)
            if challengeID == nil && revision == nil {
                regularLibrary = store
                savedPosts = try MediaDraftLibrary.savedPosts(for: account)
            }
        } catch { app.present(error) }
    }

    private func load(_ store: MediaDraftLibrary, challenge: String?) {
        guard let owner, owner == app.userID, store.belongs(to: owner) else { return }
        do {
            let saved = try store.restore(challengeID: challenge, revision: revision)
            library = store
            draft = saved
            frameSelection = saved.coverTime
            typing = false
        } catch { app.present(error) }
    }

    private func openDraftPicker() {
        guard let owner, owner == app.userID else { return }
        do {
            savedPosts = try MediaDraftLibrary.savedPosts(for: owner)
            choosingDraft = true
        } catch { app.present(error) }
    }

    private func edit(_ changes: (inout DanceDraft) -> Void) {
        guard let library, let owner, owner == app.userID, !submitted else { return }
        var updated = draft
        changes(&updated)
        guard updated != draft else { return }
        do { try library.save(updated); draft = updated }
        catch { app.present(error) }
    }

    private func setTrim(start: Double, end: Double) {
        edit { $0.trimStart = start; $0.trimEnd = end; $0.mediaReference = nil }
    }
    private func reconcileCover() {
        if draft.coverTime < draft.trimStart || draft.coverTime >= draft.trimEnd { setCover(draft.trimStart) }
    }

    private func setCover(_ value: Double) {
        guard let library, let source = library.url(draft.file), !busy else { return }
        let account = owner
        let before = draft
        busy = true
        status = "Preparing cover…"
        Task {
            let target = library.fresh("jpg")
            defer { busy = false }
            do {
                try await DanceMediaProcessing.writeFrame(asset: AVURLAsset(url: source), seconds: value, to: target)
                guard owner == account && owner == app.userID else { try? FileManager.default.removeItem(at: target); return }
                var next = draft
                next.cover = target.lastPathComponent
                next.coverReference = nil
                next.coverTime = value
                try library.save(next)
                library.removeFiles(of: before, keeping: next)
                draft = next
                frameSelection = value
            } catch {
                try? FileManager.default.removeItem(at: target)
                frameSelection = draft.coverTime
                app.present(error)
            }
        }
    }

    private func removeMedia() {
        guard let library else { return }
        let previous = draft
        edit {
            $0.file = nil; $0.cover = nil; $0.mediaReference = nil; $0.coverReference = nil
            $0.duration = 0; $0.trimStart = 0; $0.trimEnd = 0; $0.coverTime = 0; $0.rightsConfirmed = false
        }
        library.removeFiles(of: previous, keeping: draft)
    }

    private func record() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera),
              (UIImagePickerController.availableMediaTypes(for: .camera) ?? []).contains(UTType.movie.identifier) else {
            app.fail("Video recording is unavailable on this device. Choose a video from your library."); return
        }
        Task {
            for type in [AVMediaType.video, .audio] {
                let status = AVCaptureDevice.authorizationStatus(for: type)
                var granted = status == .authorized
                if status == .notDetermined { granted = await AVCaptureDevice.requestAccess(for: type) }
                guard granted else {
                    permissionDenied = true
                    app.fail("Allow camera and microphone access in Settings to record a dance.")
                    return
                }
            }
            permissionDenied = false
            panel = .camera
        }
    }

    private func receive(_ result: Result<ImportedDanceMedia, Error>?) {
        panel = nil
        guard let result else { return }
        guard let library, let account = owner, account == app.userID else {
            if case .success(let selection) = result { try? FileManager.default.removeItem(at: selection.url) }
            return
        }
        busy = true
        status = "Preparing media…"
        Task {
            defer { busy = false }
            let previous = draft
            do {
                let next = try await DanceMediaProcessing.adopt(try result.get(), library: library, replacing: previous)
                guard account == app.userID && owner == account else { library.removeFiles(of: next, keeping: previous); return }
                do { try library.save(next) }
                catch { library.removeFiles(of: next, keeping: previous); throw error }
                library.removeFiles(of: previous, keeping: next)
                draft = next
                frameSelection = next.coverTime
            } catch { app.present(error) }
        }
    }

    private func preview() {
        guard !busy else { return }
        if let source = library?.url(draft.file) { panel = .preview(source); return }
        guard let reference = draft.mediaReference else { return }
        Task {
            do { panel = .preview(try await app.mediaURL(reference)) }
            catch { app.present(error) }
        }
    }

    private func validation() throws {
        guard draft.hasMedia else { throw DanceMediaError("Add a photo or video first.") }
        guard !draft.caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DanceMediaError("Add a caption before submitting.") }
        guard draft.rightsConfirmed else { throw DanceMediaError("Confirm that you have the rights to share your media and music.") }
        if let id = draft.challengeID {
            guard draft.kind == "video", app.data.challenges.first(where: { $0.id == id })?.acceptsEntries(at: .now) == true else {
                throw DanceMediaError("This challenge is closed. Remove the challenge to submit a regular post.")
            }
        }
        if draft.kind == "video" {
            guard draft.clipDuration > 0, draft.clipDuration <= 60.001 else { throw DanceMediaError("Choose a clip up to 60 seconds long.") }
            if draft.file != nil, !(draft.trimStart..<draft.trimEnd).contains(draft.coverTime) {
                throw DanceMediaError("Select a cover frame within the trimmed clip.")
            }
        }
    }

    private func initiateSubmission() {
        typing = false
        do {
            try validation()
            if app.data.postingUnlocked { submit() }
            else if app.data.balance < 10 { needCoins = true }
            else { confirmUnlock = true }
        } catch { app.present(error) }
    }

    private func submit() {
        guard !busy, let library, let account = owner, account == app.userID else { return }
        busy = true
        status = "Preparing submission…"
        let requireAccount = { () throws -> Void in
            guard app.userID == account else { throw DanceMediaError("Sign in again to continue your submission.") }
        }
        Task {
            defer { busy = false }
            var exported: URL?
            defer { if let exported { try? FileManager.default.removeItem(at: exported) } }
            do {
                try validation()
                var payload = draft
                if payload.mediaReference == nil {
                    guard let source = library.url(payload.file) else { throw DanceMediaError("Replace the missing media file.") }
                    let file: URL
                    if payload.kind == "video" {
                        file = try await DanceMediaProcessing.export(source: source, from: payload.trimStart, to: payload.trimEnd)
                        exported = file
                    } else { file = source }
                    try requireAccount()
                    status = "Uploading media…"
                    payload.mediaReference = try await app.upload(file, kind: payload.kind == "video" ? "video" : "image")
                    try requireAccount()
                    if payload.kind == "photo" { payload.coverReference = payload.mediaReference }
                    try library.save(payload)
                    draft = payload
                }
                if payload.coverReference == nil {
                    guard let cover = library.url(payload.cover) else { throw DanceMediaError("Choose a cover for this post.") }
                    status = "Uploading cover…"
                    payload.coverReference = try await app.upload(cover, kind: "image")
                    try requireAccount()
                    try library.save(payload)
                    draft = payload
                }
                guard let media = payload.mediaReference, let cover = payload.coverReference else { throw DanceMediaError("Finish uploading the media and cover.") }
                var fields = ["id": payload.id, "caption": payload.caption.trimmingCharacters(in: .whitespacesAndNewlines),
                              "style": payload.style, "kind": payload.kind, "media": media, "cover": cover,
                              "duration": String(payload.clipDuration)]
                fields["challengeID"] = payload.challengeID
                status = "Submitting for review…"
                try validation()
                try requireAccount()
                try await app.mutate("publish", fields)
                try requireAccount()
                submitted = true
                try library.clear()
            } catch { if app.userID == account { app.present(error) } }
        }
    }
}

private struct DraftCover: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { geometry in
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
            }
        }.task(id: url) { image = UIImage(contentsOfFile: url.path) }
    }
}

private struct DancePreview: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let url: URL
    let kind: String
    let start: Double
    let end: Double
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .top) {
            GeometryReader { viewport in
                Group {
                    if kind == "video" {
                        PreviewPlayer(player: player)
                    } else if url.isFileURL, let image = UIImage(contentsOfFile: url.path) {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { ProgressView() }
                    }
                }
                .frame(width: viewport.size.width, height: viewport.size.height).clipped()
            }
            .ignoresSafeArea(.container)
            HStack {
                Text("Preview").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.frame(minHeight: 44)
            }
            .padding(.horizontal, 16)
            .background(.ultraThinMaterial)
        }
        .foregroundStyle(.white)
        .task(id: url) {
            if kind == "video" {
                let asset = AVURLAsset(url: url)
                let composition = AVMutableComposition()
                do {
                    let duration = try await asset.load(.duration)
                    let upper = end > start ? min(end, duration.seconds) : duration.seconds
                    guard upper > start else { throw DanceMediaError("This clip is unavailable.") }
                    let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                            duration: CMTime(seconds: upper - start, preferredTimescale: 600))
                    try await composition.insertTimeRange(range, of: asset, at: .zero)
                    if let original = try await asset.loadTracks(withMediaType: .video).first,
                       let video = composition.tracks(withMediaType: .video).first {
                        video.preferredTransform = try await original.load(.preferredTransform)
                    }
                    guard !Task.isCancelled else { return }
                    player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
                    if phase == .active { player?.play() }
                } catch { if !Task.isCancelled { app.present(error) } }
            }
        }
        .onChange(of: phase) { _, next in if next != .active { player?.pause() } }
        .onDisappear { player?.pause(); player = nil }
    }
}

private struct PreviewPlayer: UIViewControllerRepresentable {
    let player: AVPlayer?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.videoGravity = .resizeAspect
        controller.player = player
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}
