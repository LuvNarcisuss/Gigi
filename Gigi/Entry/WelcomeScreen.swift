import SwiftUI

struct WelcomeScreen: View {
    let enter: () -> Void
    private let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Gigi"

    var body: some View {
        GeometryReader { safe in
            VStack(spacing: 0) {
                Image("welcomeBrand")
                    .resizable()
                    .scaledToFit()
                    .frame(width: safe.size.width * 0.52)
                    .accessibilityLabel("\(name). Connect with Dancers.")
                    .padding(.top, 10)
                Spacer()
                PrimaryButton("Welcome to " + name, action: enter)
                    .accessibilityIdentifier("entry.welcome")
                    .frame(maxWidth: 228)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
        }
        .background {
            GeometryReader { screen in
                Image("onboardConnect")
                    .resizable()
                    .scaledToFill()
                    .frame(width: screen.size.width, height: screen.size.height)
                    .clipped()
                    .accessibilityHidden(true)
            }
            .ignoresSafeArea()
        }
    }
}
