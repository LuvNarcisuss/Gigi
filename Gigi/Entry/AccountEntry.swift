import SwiftUI

struct OnboardingScreen: View {
    let finish: () -> Void
    @State private var page = 0
    private let panels = [
        ("onboardDiscover", "Find Your Vibe", "Discover dancers and styles that move you."),
        ("onboardPractice", "Start Dancing Today", "Learn a step, loop a move, and find your flow."),
        ("onboardConnect", "Connect with Dancers", "Share a routine and join the weekly challenge.")
    ]
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                TabView(selection: $page) {
                    ForEach(panels.indices, id: \.self) { i in
                        VStack(spacing: 0) {
                            Color.black.frame(height: geo.size.height * 0.17)
                            Artwork(panels[i].0)
                        }
                        .overlay {
                            LinearGradient(stops: [.init(color:.black,location:0),.init(color:.black,location:0.12),
                                                   .init(color:.clear,location:0.36),.init(color:.clear,location:0.78),
                                                   .init(color:.black.opacity(0.7),location:1)],
                                           startPoint:.top,endPoint:.bottom)
                        }
                        .tag(i)
                    }
                }.tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea()
                VStack(spacing: 10) {
                    Text("Gigi").font(.system(size: 43, weight: .black, design: .rounded))
                    Text(panels[page].1).font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .foregroundStyle(Palette.gradient)
                    Text(panels[page].2).font(.subheadline)
                    Spacer()
                    HStack(spacing: 8) {
                        ForEach(0..<3) { n in Circle().fill(.white.opacity(n == page ? 1 : 0.4)).frame(width: 8, height: 8) }
                    }.accessibilityLabel("Page " + String(page + 1) + " of 3")
                    Button(page == 2 ? "Get Started" : "Next") {
                        if page == 2 { finish() } else { withAnimation { page += 1 } }
                    }.font(.headline).padding(.horizontal, 32).frame(minHeight:44)
                        .foregroundStyle(.black).background(Palette.gradient, in: Capsule())
                }.padding(.horizontal,22).padding(.top,16).padding(.bottom,12).multilineTextAlignment(.center)
                VStack {
                    HStack { Spacer(); Button("Skip", action: finish).font(.subheadline.weight(.semibold)).padding(.horizontal,16).frame(minHeight:44) }
                    Spacer()
                }
            }.foregroundStyle(.white)
        }
    }
}

struct AccountEntry: View {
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
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    ZStack {
                        Artwork("entryCollage")
                        LinearGradient(colors:[.black.opacity(0.15),.clear,.black],startPoint:.top,endPoint:.bottom)
                        VStack(spacing: 4) {
                            Text("Gigi").font(.system(size: 54, weight: .black, design: .rounded))
                            Text("Feel the Beat").font(.system(.title3, design:.rounded, weight:.heavy))
                                .foregroundStyle(Palette.gradient)
                        }
                    }.frame(height: max(156,min(geo.size.height * 0.34,290)))
                    VStack(alignment: .leading, spacing: 15) {
                        HStack(spacing: 3) {
                            mode("Sign In", isRegistration: false)
                            mode("Create Account", isRegistration: true)
                        }.padding(4).background(.white.opacity(0.13), in: Capsule())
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
                        PrimaryButton(busy ? "Please Wait" : (register ? "Create Account" : "Sign In")) { submit() }.accessibilityIdentifier("auth.submit")
                    }.padding(.horizontal,24).padding(.top,6).padding(.bottom,32).disabled(busy)
                }.frame(minHeight:geo.size.height, alignment:.top)
            }.scrollDismissesKeyboard(.interactively)
        }.background(.black).foregroundStyle(.white)
            .sheet(item:$document) { doc in
                NavigationStack {
                    AgreementReader(document: doc)
                        .toolbar { ToolbarItem(placement:.topBarTrailing) { Button("Done") { document = nil } } }
                }.preferredColorScheme(.dark)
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

    private func mode(_ label: String, isRegistration: Bool) -> some View {
        Button {
            if register != isRegistration {
                register = isRegistration
                showsPassword = false
                showsConfirmation = false
                confirmation = ""
                password = ""
                focused = nil
            }
        } label: {
            Text(label).font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:42)
                .foregroundStyle(register == isRegistration ? Color.black : Color.white)
                .background { if register == isRegistration { Capsule().fill(Palette.gradient) } }
        }.buttonStyle(.plain).accessibilityIdentifier(isRegistration ? "auth.mode.register" : "auth.mode.signIn")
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
        if register && (password.utf16.count < 6 || password.utf8.count > 72) {
            focused = .password
            app.fail("Use a password with at least 6 characters and at most 72 bytes.")
            return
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
                }
            } catch { app.present(error) }
        }
    }
}
