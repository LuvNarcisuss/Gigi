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

struct Artwork: View {
    let reference: String?
    let fit: ContentMode
    @EnvironmentObject private var app: GigiStore
    @State private var resolved: URL?
    @State private var unavailable = false
    @State private var retry = 0
    init(_ reference: String?, fit: ContentMode = .fill) { self.reference = reference; self.fit = fit }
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
                } else if let resolved {
                    AsyncImage(url: resolved) { phase in
                        switch phase {
                        case .success(let image): image.resizable().aspectRatio(contentMode: fit)
                        case .failure: recovery.onAppear { app.fail("This image could not be loaded. Tap reload to try again.") }
                        default: Color.white.opacity(0.06).overlay { ProgressView().tint(.white) }
                        }
                    }.id(retry)
                } else if unavailable {
                    recovery
                } else {
                    Color.white.opacity(0.06)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .task(id: (reference ?? "") + "-" + String(retry)) {
            resolved = nil
            unavailable = false
            guard local == nil, let ref = reference, !ref.isEmpty else { return }
            do { let url = try await app.mediaURL(ref); try Task.checkCancellation(); resolved = url }
            catch {
                if !Task.isCancelled { unavailable = true; app.present(error) }
            }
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
