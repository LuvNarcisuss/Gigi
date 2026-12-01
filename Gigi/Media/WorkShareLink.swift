import SwiftUI

enum SharedWorkURL {
    static func link(for id: String) -> URL? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        var components = URLComponents()
        components.scheme = "gigi"
        components.host = "work"
        components.path = "/" + uuid.uuidString.lowercased()
        return components.url
    }

    static func workID(in url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "gigi", components.host?.lowercased() == "work",
              components.user == nil, components.password == nil, components.port == nil,
              components.query == nil, components.fragment == nil,
              components.percentEncodedPath.first == "/",
              let uuid = UUID(uuidString: String(components.percentEncodedPath.dropFirst())) else { return nil }
        return uuid.uuidString.lowercased()
    }
}

struct WorkShareLink: View {
    let work: Work
    var iconOnly = false

    var body: some View {
        if work.status == "approved", let url = SharedWorkURL.link(for: work.id) {
            ShareLink(item: url, subject: Text(work.caption)) {
                if iconOnly {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                        .accessibilityLabel("Share Work")
                } else {
                    Label("Share Work", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}
