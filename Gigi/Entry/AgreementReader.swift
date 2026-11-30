import CryptoKit
import PDFKit
import SwiftUI

enum Agreements: String, Identifiable {
    case terms = "TermsOfUse"
    case privacy = "PrivacyPolicy"
    var id: Self { self }
    static let revision = "2026-11-27"
    var title: String { self == .terms ? "Terms of Use" : "Privacy Policy" }
    var publicURL: URL {
        let file = self == .terms ? "terms.pdf" : "privacy.pdf"
        return URL(string: "https://kupmpskbsydgdgadjhvv.supabase.co/functions/v1/agreements/" + Self.revision + "/" + file)!
    }
    var fingerprint: String {
        self == .terms ? "5742c353c12b2d0591e2fbd32b0d2c953ea42759cc3dd7d165691b5a0e2b4445" : "7cc073cdd3d11a2a738bd2c7747407c65e842d28e7d6024423445154ce24983e"
    }
    func verified(_ bytes: Data) -> Bool {
        bytes.starts(with: Data("%PDF-".utf8)) &&
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == fingerprint
    }
}

struct AgreementReader: View {
    let document: Agreements
    @EnvironmentObject private var app: GigiStore
    @State private var bytes: Data?
    @State private var online = false
    @State private var stopped = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let bytes { PDFReader(bytes: bytes, online: online).ignoresSafeArea(.container, edges: .bottom) }
            else if stopped { Button("Try Again") { retry += 1 } }
            else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.white.ignoresSafeArea(.container) }
        .tint(.black)
        .navigationTitle(document.title).navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.white, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                ShareLink(item: document.publicURL) { Image(systemName:"square.and.arrow.up").foregroundStyle(.black) }
                    .accessibilityLabel("Share " + document.title)
            }
        }
        .task(id: document.rawValue + String(retry)) {
            stopped = false
            bytes = nil
            do {
                var request = URLRequest(url: document.publicURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
                request.setValue("application/pdf", forHTTPHeaderField:"Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      response.url == document.publicURL, response.mimeType == "application/pdf",
                      document.verified(data) else { throw ServiceProblem("This agreement could not be verified.") }
                try Task.checkCancellation()
                online = true
                bytes = data
            } catch {
                guard !Task.isCancelled else { return }
                if let url = Bundle.main.url(forResource: document.rawValue, withExtension:"pdf"),
                   let saved = try? Data(contentsOf: url), document.verified(saved) {
                    online = false
                    bytes = saved
                    app.notice("Saved copy", "The online document could not be loaded. The matching saved copy is open.")
                } else { stopped = true; app.fail("The agreement could not be opened. Check your connection and try again.") }
            }
        }
    }
}

private struct PDFReader: UIViewRepresentable {
    let bytes: Data
    let online: Bool
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.accessibilityIdentifier = online ? "agreement.online" : "agreement.saved"
        view.autoScales = true
        view.backgroundColor = .white
        view.displayDirection = .vertical
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: bytes)
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}
