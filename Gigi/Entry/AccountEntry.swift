import SwiftUI

struct AccountEntry: View {
    let enterCommunity: () -> Void
    var close: (() -> Void)? = nil
    private enum Field: Hashable { case email, password, confirmation }
    @EnvironmentObject private var app: GigiStore
    @State private var register = false
    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var showsPassword = false
    @State private var showsConfirmation = false
    @State private var consent = false
    @State private var busy = false
    @State private var document: Agreements?
    @FocusState private var focused: Field?

    var body: some View {
        CoverScrollView { viewport in
            VStack(spacing: 0) {
                Color.clear
                    .frame(minHeight: viewport.safeAreaInsets.top + (focused == nil ? 100 : 8))
                    .overlay {
                        Artwork("onboardPractice", alignment: .top)
                            .overlay {
                                LinearGradient(colors: [.clear, .black.opacity(0.16), .black],
                                               startPoint: .center, endPoint: .bottom)
                            }
                    }
                    .clipped()
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    Text(register ? "Sign up" : "Sign in")
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .accessibilityAddTraits(.isHeader)
                    row("Email") {
                        TextField("Email address", text: $email).keyboardType(.emailAddress)
                            .accessibilityIdentifier("auth.email").textContentType(register ? .emailAddress : .username).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focused, equals: .email).submitLabel(.next).onSubmit { focused = .password }
                    }
                    row("Password") {
                        passwordInput("Password", text: $password, visible: $showsPassword, field: .password)
                    }
                    if register {
                        row("Confirm password") {
                            passwordInput("Confirm password", text: $confirmation, visible: $showsConfirmation, field: .confirmation)
                        }
                    }
                    HStack(alignment:.center, spacing:2) {
                        Button { consent.toggle() } label: {
                            Image(systemName: consent ? "checkmark.square.fill" : "square")
                                .font(.title3).foregroundStyle(consent ? Palette.mint : .white)
                                .frame(width:44,height:44)
                        }.accessibilityLabel("Accept the Terms of Use and Privacy Policy")
                            .accessibilityValue(consent ? "Checked" : "Unchecked")
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 3) { consentLinks }
                            VStack(alignment: .leading, spacing: 2) { consentLinks }
                        }.font(.footnote)
                    }
                    PrimaryButton(busy ? "Please wait" : (register ? "Sign up" : "Sign in")) { submit() }
                        .accessibilityIdentifier("auth.submit")
                    switchPrompt
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
                .fixedSize(horizontal: false, vertical: true).disabled(busy)
            }.frame(minHeight: viewport.size.height + viewport.safeAreaInsets.top, alignment: .bottom)
        }.scrollDismissesKeyboard(.interactively)
            .background(.black).foregroundStyle(.white)
            .overlay(alignment: .topLeading) {
                if let close {
                    Button(action: close) {
                        Image(systemName: "chevron.left").font(.headline)
                            .frame(width: 44, height: 44).background(.black.opacity(0.65), in: Circle())
                    }
                    .padding(.leading, 16).accessibilityLabel("Back")
                    .accessibilityIdentifier("auth.back").disabled(busy)
                }
            }
            .interactiveDismissDisabled(busy)
            .fullScreenCover(item:$document) { doc in
                NavigationStack {
                    AgreementReader(document: doc)
                        .toolbar { ToolbarItem(placement:.topBarTrailing) { Button("Done") { document = nil } } }
                }
                .tint(.black)
                .preferredColorScheme(.light)
            }
    }
    @ViewBuilder private var consentLinks: some View {
        Text("I agree to the").foregroundStyle(.secondary)
        Button("Terms of Use") { document = .terms }.underline()
        Text("and").foregroundStyle(.secondary)
        Button("Privacy Policy") { document = .privacy }.underline()
    }
    private func passwordInput(_ label: String, text: Binding<String>, visible: Binding<Bool>, field: Field) -> some View {
        let confirming = field == .confirmation
        return HStack(spacing: 6) {
            Group {
                if register && visible.wrappedValue {
                    TextField(label, text: text)
                } else {
                    SecureField(label, text: text)
                }
            }
            .textContentType(register ? nil : .password)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .privacySensitive()
            .accessibilityIdentifier(confirming ? "auth.confirmation" : "auth.password")
            .focused($focused, equals: field)
            .submitLabel(register && !confirming ? .next : .go)
            .onSubmit { if register && !confirming { focused = .confirmation } else { submit() } }
            .id(register ? "registration-\(field)" : "sign-in-password")
            if register {
                Button {
                    if focused == field { focused = nil }
                    visible.wrappedValue.toggle()
                } label: {
                    Image(systemName: visible.wrappedValue ? "eye.slash" : "eye")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel((visible.wrappedValue ? "Hide " : "Show ") + (confirming ? "confirmation" : "password"))
            }
        }
    }

    private var switchPrompt: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { switchLinks }.fixedSize(horizontal: true, vertical: false)
            VStack(spacing: 0) { switchLinks }
        }.font(.subheadline).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var switchLinks: some View {
        Text(register ? "Have an account?" : "Don’t have an account?")
            .foregroundStyle(.secondary)
        Button {
            focused = nil
            password = ""
            confirmation = ""
            showsPassword = false
            showsConfirmation = false
            register.toggle()
        } label: {
            Text(register ? "Sign in" : "Sign up").underline().fontWeight(.semibold)
                .foregroundStyle(Palette.mint).frame(minHeight: 44)
        }.accessibilityIdentifier(register ? "auth.mode.signIn" : "auth.mode.register")
    }

    private func row<V: View>(_ label: String, @ViewBuilder field: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.76))
            field().padding(.horizontal,16).frame(minHeight:48)
                .background(.white.opacity(0.12),in: RoundedRectangle(cornerRadius:12))
        }
    }
    private func submit() {
        guard !busy else { return }
        let address = email.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard address.utf8.count <= 254,
              address.range(of: #"^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$"#, options:.regularExpression) != nil else {
            focused = .email; app.fail("Enter a valid email address."); return
        }
        guard !password.isEmpty else { focused = .password; app.fail("Enter your password."); return }
        guard !register || password.utf8.elementsEqual(confirmation.utf8) else {
            focused = .confirmation; app.fail("The passwords do not match."); return
        }
        guard consent else { app.fail("Read and accept the Terms of Use and Privacy Policy to continue."); return }
        focused = nil
        busy = true
        let signingUp = register
        Task {
            defer { busy = false }
            do {
                try await app.authenticate(email: address, password: password, registration: signingUp)
                if signingUp {
                    app.notice("Account created", "Sign in with your email and password.") {
                        register = false; showsPassword = false; showsConfirmation = false
                        email = address; password = ""; confirmation = ""; focused = nil
                    }
                } else {
                    enterCommunity()
                }
            } catch { app.present(error) }
        }
    }
}
