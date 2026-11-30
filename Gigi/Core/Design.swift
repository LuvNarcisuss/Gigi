import SwiftUI

enum Palette {
    static let mint = Color(red: 0.42, green: 1, blue: 0.76)
    static let lime = Color(red: 0.84, green: 1, blue: 0.48)
    static let gradient = LinearGradient(colors: [mint, lime], startPoint: .leading, endPoint: .trailing)
}

struct DanceTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title)
            .font(.system(.title2, design: .rounded, weight: .black))
            .foregroundStyle(.white)
            .padding(.trailing, 2)
            .background(alignment: .bottom) {
                Palette.gradient.frame(height: 6).offset(y: -1)
            }
            .overlay(alignment: .topTrailing) {
                Text("✦").font(.system(size: 11, weight: .black)).foregroundStyle(Palette.lime).offset(x: 9, y: -4)
                    .accessibilityHidden(true)
            }
            .accessibilityAddTraits(.isHeader)
    }
}

struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline.weight(.bold)).foregroundStyle(.black)
                .frame(maxWidth: .infinity).padding(.vertical, 15)
                .background(Palette.gradient, in: Capsule())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.54)
    }
}

/// Extends the scrolling artwork to the window edge while reporting the original safe area for controls.
struct CoverScrollView<Content: View>: View {
    @ViewBuilder let content: (GeometryProxy) -> Content

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                content(viewport)
            }
            .contentMargins(.top, 0, for: .scrollContent)
            .ignoresSafeArea(.container, edges: .top)
        }
    }
}

private struct ArtworkAlertsEnabled: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var artworkAlertsEnabled: Bool {
        get { self[ArtworkAlertsEnabled.self] }
        set { self[ArtworkAlertsEnabled.self] = newValue }
    }
}

struct Artwork: View {
    let reference: String?
    let fit: ContentMode
    let alignment: Alignment
    @EnvironmentObject private var app: GigiStore
    @Environment(\.artworkAlertsEnabled) private var alertsEnabled
    @State private var remoteImage: UIImage?
    @State private var failure: Error?
    @State private var retry = 0
    init(_ reference: String?, fit: ContentMode = .fill, alignment: Alignment = .center) {
        self.reference = reference
        self.fit = fit
        self.alignment = alignment
    }
    private var local: String? {
        guard let ref = reference, !ref.isEmpty else { return nil }
        if ref.hasPrefix("asset:") { return String(ref.dropFirst(6)) }
        return !ref.contains(":") && !ref.contains("/") ? ref : nil
    }
    var body: some View {
        GeometryReader { geo in
            Group {
                if let name = local {
                    Image(name).resizable().aspectRatio(contentMode: fit)
                } else if let remoteImage {
                    Image(uiImage: remoteImage).resizable().aspectRatio(contentMode: fit)
                } else if failure != nil {
                    recovery
                } else {
                    Color.white.opacity(0.06).overlay {
                        if reference?.isEmpty == false { ProgressView().tint(.white) }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: alignment).clipped()
        }
        .task(id: (reference ?? "") + "-" + String(retry)) {
            remoteImage = nil
            failure = nil
            guard local == nil, let ref = reference, !ref.isEmpty else { return }
            do {
                let url = try await app.mediaURL(ref)
                let image: UIImage?
                if url.isFileURL {
                    image = UIImage(contentsOfFile: url.path)
                } else {
                    let (bytes, response) = try await URLSession.shared.data(from: url)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    image = (200..<300).contains(status) ? UIImage(data: bytes) : nil
                }
                try Task.checkCancellation()
                guard let image else {
                    throw ServiceProblem("This image could not be loaded. Tap reload to try again.")
                }
                remoteImage = image
            } catch {
                if !Task.isCancelled { failure = error }
            }
        }
        .onChange(of: alertsEnabled && failure != nil) { _, shouldPresent in
            if shouldPresent, let failure { app.present(failure) }
        }
    }
    private var recovery: some View {
        Color.white.opacity(0.07).overlay {
            Button { retry += 1 } label: {
                Image(systemName: "arrow.clockwise").padding(12)
            }.accessibilityLabel("Reload image")
        }
    }
}

struct SharedRecovery: View {
    let message: String
    @EnvironmentObject private var app: GigiStore
    @State private var notified = false
    var body: some View {
        VStack(spacing: 12) {
            Image("emptyState").resizable().scaledToFit().frame(width:100,height:90).accessibilityHidden(true)
            Button("Try Again") { Task { await app.refresh() } }
                .frame(minHeight:44)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .onAppear {
            guard !notified else { return }
            notified = true
            app.fail(message)
        }
    }
}
