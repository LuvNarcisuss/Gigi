@preconcurrency import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DanceMediaError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct DanceDraft: Codable, Equatable {
    var id = UUID().uuidString.lowercased()
    var caption = ""
    var style = "Hip-Hop"
    var challengeID: String?
    var kind = "video"
    var file: String?
    var cover: String?
    var duration = 0.0
    var trimStart = 0.0
    var trimEnd = 0.0
    var coverTime = 0.0
    var mediaReference: String?
    var coverReference: String?
    var rightsConfirmed = false
    var hasMedia: Bool { file != nil || mediaReference != nil }
    var clipDuration: Double { kind == "video" ? trimEnd - trimStart : 0 }
}

struct MediaDraftLibrary {
    let folder: URL
    private var manifest: URL { folder.appendingPathComponent("draft.json") }

    struct SavedPost: Identifiable {
        let library: MediaDraftLibrary
        let draft: DanceDraft
        let modified: Date
        var id: URL { library.folder }
    }

    private init(folder: URL) { self.folder = folder }

    private static func accountDirectory(_ accountID: String) throws -> URL {
        guard !accountID.isEmpty else { throw DanceMediaError("Sign in to access your draft.") }
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return support.appendingPathComponent("GigiMediaDrafts", isDirectory: true)
            .appendingPathComponent(hash(accountID), isDirectory: true)
    }
    private static func hash(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func belongs(to account: String) -> Bool {
        !account.isEmpty && folder.deletingLastPathComponent().lastPathComponent == Self.hash(account)
    }
    static func removeAll(for accountID: String) throws {
        let dir = try accountDirectory(accountID)
        if FileManager.default.fileExists(atPath: dir.path) { try FileManager.default.removeItem(at: dir) }
    }

    init(account: String, challengeID: String?, revision: Work?) throws {
        let key = revision.map { "revision-\($0.id)" } ?? challengeID.map { "challenge-\($0)" } ?? "post"
        let directory = try Self.accountDirectory(account)
        var destination = directory.appendingPathComponent(Self.hash(key), isDirectory: true)
        if revision == nil, let challengeID {
            // A detached draft can still own the old challenge directory and all its media.
            if let existing = try Self.savedPosts(in: directory).first(where: { $0.draft.challengeID == challengeID }) {
                destination = existing.library.folder
            } else {
                var slot = 0
                while FileManager.default.fileExists(atPath: destination.appendingPathComponent("draft.json").path) {
                    slot += 1
                    destination = directory.appendingPathComponent(Self.hash("\(key)-\(slot)"), isDirectory: true)
                }
            }
        }
        folder = destination
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }

    static func savedPosts(for account: String) throws -> [SavedPost] {
        try savedPosts(in: accountDirectory(account))
    }

    private static func savedPosts(in directory: URL) throws -> [SavedPost] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let folders = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                                  options: [.skipsHiddenFiles])
        return try folders.compactMap { folder -> SavedPost? in
            let store = Self(folder: folder)
            guard FileManager.default.fileExists(atPath: store.manifest.path) else { return nil }
            let bytes = try Data(contentsOf: store.manifest)
            guard let draft = try? JSONDecoder().decode(DanceDraft.self, from: bytes),
                  folder.lastPathComponent != hash("revision-\(draft.id)") else { return nil }
            let modified = try store.manifest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return SavedPost(library: store, draft: draft, modified: modified ?? .distantPast)
        }.sorted {
            $0.modified == $1.modified ? $0.id.path < $1.id.path : $0.modified > $1.modified
        }
    }

    func restore(challengeID: String?, revision: Work?) throws -> DanceDraft {
        if FileManager.default.fileExists(atPath: manifest.path) {
            return try JSONDecoder().decode(DanceDraft.self, from: Data(contentsOf: manifest))
        }
        var draft = DanceDraft()
        draft.challengeID = challengeID
        if let work = revision {
            draft.id = work.id
            draft.caption = work.caption
            draft.style = work.style
            draft.kind = work.kind
            draft.duration = work.duration
            draft.trimEnd = work.duration
            draft.mediaReference = work.media
            draft.coverReference = work.cover
        }
        return draft
    }

    func save(_ draft: DanceDraft) throws {
        try JSONEncoder().encode(draft).write(to: manifest, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func url(_ name: String?) -> URL? {
        guard let name, !name.isEmpty, name == (name as NSString).lastPathComponent else { return nil }
        return folder.appendingPathComponent(name)
    }
    func fresh(_ ext: String) -> URL { folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext) }

    func removeFiles(of old: DanceDraft, keeping new: DanceDraft) {
        let keep = Set([new.file, new.cover].compactMap { $0 })
        for name in Set([old.file, old.cover].compactMap { $0 }).subtracting(keep) {
            if let file = url(name) { try? FileManager.default.removeItem(at: file) }
        }
    }
    func clear() throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }
}

struct ImportedDanceMedia { let url: URL; let kind: String }

enum DanceMediaProcessing {
    static func adopt(_ media: ImportedDanceMedia, library: MediaDraftLibrary, replacing original: DanceDraft) async throws -> DanceDraft {
        defer { try? FileManager.default.removeItem(at: media.url) }
        guard media.kind == "video" || original.challengeID == nil else { throw DanceMediaError("Choose a video for this challenge.") }
        var next = original
        next.kind = media.kind
        next.mediaReference = nil
        next.coverReference = nil
        next.coverTime = 0
        next.trimStart = 0
        next.rightsConfirmed = false
        if media.kind == "video" {
            let asset = AVURLAsset(url: media.url)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let duration = try await asset.load(.duration).seconds
            guard !tracks.isEmpty, duration.isFinite, duration > 0 else { throw DanceMediaError("Choose a readable video with a video track.") }
            let source = library.fresh(media.url.pathExtension.isEmpty ? "mov" : media.url.pathExtension)
            let cover = library.fresh("jpg")
            do {
                try await writeFrame(asset: asset, seconds: 0, to: cover)
                try FileManager.default.moveItem(at: media.url, to: source)
                next.file = source.lastPathComponent
                next.cover = cover.lastPathComponent
                next.duration = duration
                next.trimEnd = min(duration, 60)
            } catch {
                try? FileManager.default.removeItem(at: cover)
                throw error
            }
        } else {
            let destination = library.fresh("jpg")
            guard let imageSource = CGImageSourceCreateWithURL(media.url as CFURL, nil),
                  let decoded = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1600
                  ] as CFDictionary) else { throw DanceMediaError("This photo could not be opened.") }
            try writeJPEG(decoded, to: destination)
            next.file = destination.lastPathComponent
            next.cover = next.file
            next.duration = 0
            next.trimEnd = 0
        }
        return next
    }

    static func writeFrame(asset: AVAsset, seconds: Double, to url: URL) async throws {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1080, height: 1080)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        let frame = try await generator.image(at: CMTime(seconds: max(0, seconds), preferredTimescale: 600)).image
        try writeJPEG(frame, to: url)
    }

    private static func writeJPEG(_ image: CGImage, to url: URL) throws {
        guard let writer = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw DanceMediaError("The photo could not be saved.")
        }
        CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else {
            try? FileManager.default.removeItem(at: url)
            throw DanceMediaError("The photo could not be saved.")
        }
    }

    static func export(source: URL, from start: Double, to end: Double) async throws -> URL {
        guard start >= 0, end > start, end - start <= 60.001 else { throw DanceMediaError("Trim the clip to 60 seconds or less.") }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720),
              session.supportedFileTypes.contains(.mp4) else { throw DanceMediaError("This video format cannot be exported.") }
        session.outputURL = destination
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.fileLengthLimit = 50 * 1024 * 1024
        session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                       duration: CMTime(seconds: end - start, preferredTimescale: 600))
        // AVFoundation permits cancellation during export. Configure the session before handing it to these callbacks.
        nonisolated(unsafe) let exporting = session
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    exporting.exportAsynchronously {
                        if exporting.status == .completed { continuation.resume() }
                        else { continuation.resume(throwing: exporting.error ?? DanceMediaError("Video export was interrupted.")) }
                    }
                }
            } onCancel: { exporting.cancelExport() }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        return destination
    }

    static func copyProviderFile(_ original: URL, type: UTType) throws -> URL {
        let ext = original.pathExtension.isEmpty ? type.preferredFilenameExtension ?? "dat" : original.pathExtension
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        try FileManager.default.copyItem(at: original, to: destination)
        return destination
    }
}

struct DanceLibraryPicker: UIViewControllerRepresentable {
    let videoOnly: Bool
    let result: (Result<ImportedDanceMedia, Error>?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(result: result) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = 1
        configuration.filter = videoOnly ? .videos : .any(of: [.images, .videos])
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let result: (Result<ImportedDanceMedia, Error>?) -> Void
        init(result: @escaping (Result<ImportedDanceMedia, Error>?) -> Void) { self.result = result }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider else { result(nil); return }
            let video = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
            let type = video ? UTType.movie : UTType.image
            guard provider.hasItemConformingToTypeIdentifier(type.identifier) else {
                result(.failure(DanceMediaError("Choose a video or photo."))); return
            }
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                let selection = Result<ImportedDanceMedia, Error> {
                    guard let url else { throw error ?? DanceMediaError("The selected item could not be read.") }
                    return ImportedDanceMedia(url: try DanceMediaProcessing.copyProviderFile(url, type: type), kind: video ? "video" : "photo")
                }
                DispatchQueue.main.async { self.result(selection) }
            }
        }
    }
}

struct DanceCamera: UIViewControllerRepresentable {
    let result: (Result<ImportedDanceMedia, Error>?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(result: result) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.mediaTypes = [UTType.movie.identifier]
        camera.cameraCaptureMode = .video
        camera.videoQuality = .typeHigh
        camera.videoMaximumDuration = 60
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let result: (Result<ImportedDanceMedia, Error>?) -> Void
        init(result: @escaping (Result<ImportedDanceMedia, Error>?) -> Void) { self.result = result }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { result(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let media = Result<ImportedDanceMedia, Error> {
                guard let url = info[.mediaURL] as? URL else { throw DanceMediaError("The recording could not be saved.") }
                return ImportedDanceMedia(url: try DanceMediaProcessing.copyProviderFile(url, type: .movie), kind: "video")
            }
            result(media)
        }
    }
}
