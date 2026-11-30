import ImageIO
import PhotosUI
import SwiftUI
import UIKit

enum CommunityStyle {
    static let panel = Color(white: 0.25)
    static let tile = Color(red: 0.94, green: 0.99, blue: 0.89)
}

struct CommunityAvatar: View {
    var dancer: Dancer?
    var size: CGFloat = 46
    var square = false

    var body: some View {
        ZStack {
            Color(white: 0.22)
            if let reference = dancer?.portrait {
                Artwork(reference).id(reference)
            } else {
                Text(String((dancer?.name ?? "G").prefix(1)).uppercased())
                    .font(.system(size: size * 0.44, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.mint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: square ? size * 0.14 : size / 2))
        .overlay {
            RoundedRectangle(cornerRadius: square ? size * 0.14 : size / 2)
                .strokeBorder(.white.opacity(0.82), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

struct ClipAuthorAvatar: View {
    @EnvironmentObject private var app: GigiStore
    let work: Work
    let size: CGFloat

    var body: some View {
        let dancer = app.data.dancer(work.authorID)
        Button { app.open(.creator(work.authorID)) } label: {
            Color.clear.frame(width: 44, height: 44)
                .overlay {
                    CommunityAvatar(dancer: dancer, size: size).allowsHitTesting(false)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("View \(dancer?.name ?? "Dancer") profile")
        .accessibilityIdentifier("clip.author.\(work.id)")
    }
}

struct CommunityEmpty: View {
    var title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image("emptyState").resizable().scaledToFit().frame(width: 100, height: 90)
                .accessibilityHidden(true)
            Text(title).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            if let actionTitle, let action {
                Button(actionTitle, action: action).foregroundStyle(Palette.mint).frame(minHeight: 44)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(.vertical, 36)
    }
}

struct CommunityIcon: View {
    let name: String
    var size: CGFloat = 24

    var body: some View {
        Image(name).renderingMode(.original).resizable().scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct CommunityWorkTile: View {
    @EnvironmentObject private var app: GigiStore
    let work: Work
    var showReview = false

    private var author: Dancer? { app.data.dancers.first { $0.id == work.authorID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color(white: 0.16).aspectRatio(2.05, contentMode: .fit)
                .overlay { Artwork(work.cover ?? (work.kind == "photo" ? work.media : nil)) }
                .clipped()
                .overlay {
                    if work.kind == "video" {
                        CommunityIcon(name: "playIcon", size: 40)
                            .background(.black.opacity(0.34), in: Circle())
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            HStack(spacing: 6) {
                if work.kind == "video" {
                    ClipAuthorAvatar(work: work, size: 25)
                } else {
                    CommunityAvatar(dancer: author, size: 25).padding(.leading, 9)
                        .allowsHitTesting(false)
                }
                HStack(spacing: 6) {
                    Text(author?.name ?? "Dancer").font(.footnote.weight(.semibold)).lineLimit(1)
                    Spacer()
                    CommunityIcon(name: "likeIcon", size: 14)
                    Text(work.likes.formatted())
                    CommunityIcon(name: "saveIcon", size: 14)
                    Text(work.saves.formatted())
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .font(.caption).foregroundStyle(.black.opacity(0.72)).padding(.trailing, 9)
            .frame(minHeight: 44)
            if showReview {
                HStack {
                    Text(work.status.capitalized).font(.caption.bold())
                    if let reason = work.reason, !reason.isEmpty { Text(reason).font(.caption) }
                }
                .foregroundStyle(.black).padding(.horizontal, 12).padding(.bottom, 9)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .background {
            Button { app.open(.work(work.id)) } label: {
                RoundedRectangle(cornerRadius: 16).fill(.white).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([work.caption, work.style, showReview ? work.status : nil].compactMap { $0 }.joined(separator: ", "))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

extension View {
    func communityPage(_ title: String) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white).background(Color.black.ignoresSafeArea())
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

enum CommunityMediaError: LocalizedError {
    case image, recording, playback, accountChanged

    var errorDescription: String? {
        switch self {
        case .image: return "This photo could not be opened. Choose another photo."
        case .recording: return "The voice recording could not be saved. Please try again."
        case .playback: return "This voice message could not be played."
        case .accountChanged: return "Your account changed. Please try again."
        }
    }
}

enum CommunityPhoto {
    static func file(for item: PhotosPickerItem) async throws -> URL {
        guard let data = try await item.loadTransferable(type: Data.self),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw CommunityMediaError.image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.82) else {
            throw CommunityMediaError.image
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        try jpeg.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
