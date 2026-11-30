import SwiftUI

struct GiftsScreen: View {
    @EnvironmentObject private var app: GigiStore
    let id: String
    @State private var selected = 0
    @State private var quantity = 1
    @State private var requestID = UUID()
    private enum GiftPrompt { case confirm, insufficient }
    @State private var prompt: GiftPrompt?
    @State private var returningFromWallet = false
    @State private var sending = false
    @State private var needsVerification = false
    @State private var receipt = false

    static let names = ["Rainbow", "Winged Heart", "Microphone", "Victory Sign", "Goldfish", "Finger Heart", "Rose", "Bear"]
    private var work: Work? {
        app.data.works.first { $0.id == id && $0.status == "approved" && !app.data.blocked.contains($0.authorID) }
    }
    private var recipient: String {
        app.data.dancers.first { $0.id == work?.authorID }?.name ?? "the creator"
    }
    private func cost(_ index: Int) -> Int { index < 4 ? 50 : 100 }
    private var total: Int { quantity * cost(selected) }
    private var shortfall: Int { max(0, total - app.data.balance) }

    var body: some View {
        ZStack {
            if let work {
                GeometryReader { bounds in
                    Artwork(work.cover).frame(width: bounds.size.width, height: bounds.size.height).clipped()
                }
                .overlay(.black.opacity(0.25)).ignoresSafeArea(.container)
                VStack {
                    Spacer(minLength: 0)
                    picker
                }
                if let prompt { ticket(prompt) }
            } else {
                SharedRecovery(message: "This work is unavailable.")
            }
        }
        .communityPage("Send a Gift")
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear {
            if returningFromWallet { returningFromWallet = false; prompt = .confirm }
        }
        .onChange(of: shortfall) { _, amount in
            if amount == 0, prompt == .insufficient { prompt = .confirm }
        }
        .alert("Gift sent", isPresented: $receipt) {
            Button("Done") {}
        } message: { Text("\(recipient) received \(quantity) × \(Self.names[selected]).") }
    }

    private var picker: some View {
        VStack(spacing: 10) {
            HStack {
                Text("To \(recipient)").font(.headline)
                Spacer()
                HStack(spacing: 4) {
                    CommunityIcon(name: "coin", size: 16)
                    Text(app.data.balance.formatted()).font(.caption.bold())
                }
                    .accessibilityLabel("Balance, \(app.data.balance) Coins")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 8) {
                ForEach(Array(Self.names.indices), id: \.self) { index in
                    Button {
                        if selected != index { selected = index; requestID = UUID(); needsVerification = false }
                    } label: {
                        VStack(spacing: 3) {
                            Image("gift\(index)").resizable().scaledToFit().frame(maxWidth: .infinity)
                                .frame(height: 56)
                            HStack(spacing: 3) {
                                Image("coin").resizable().scaledToFit().frame(width: 16, height: 16)
                                Text("\(cost(index))").font(.caption)
                            }
                        }.padding(4)
                        .background(selected == index ? .white.opacity(0.45) : .clear, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .accessibilityLabel("\(Self.names[index]), \(cost(index)) Coins")
                    .accessibilityAddTraits(selected == index ? [.isSelected] : [])
                }
            }
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    Image("coin").resizable().scaledToFit().frame(width: 23, height: 23)
                    Text(total.formatted()).font(.subheadline.bold())
                }.accessibilityLabel("Total, \(total) Coins")
                Spacer()
                HStack(spacing: 0) {
                    stepperButton("minus.circle.fill", label: "Decrease quantity") { changeQuantity(-1) }.disabled(quantity == 1)
                    Text("\(quantity)").monospacedDigit().font(.footnote.bold())
                    stepperButton("plus.circle.fill", label: "Increase quantity") { changeQuantity(1) }.disabled(quantity >= 999)
                }.background(.white.opacity(0.4), in: Capsule())
                Spacer()
                Button(needsVerification ? "Retry" : "Send") {
                    if app.requireAccount() {
                        if needsVerification { send() } else { prompt = .confirm }
                    }
                }.font(.headline).padding(.horizontal, 13).frame(minHeight: 44)
                    .foregroundStyle(.white).background(.black, in: RoundedRectangle(cornerRadius: 10))
                    .disabled(work?.authorID == app.userID)
            }
        }
        .disabled(sending).foregroundStyle(.black).buttonStyle(.plain).padding(13)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20)
                .fill(LinearGradient(colors: [Palette.lime, Palette.mint], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private func stepperButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }

    private func changeQuantity(_ delta: Int) {
        quantity = min(999, max(1, quantity + delta))
        needsVerification = false
        requestID = UUID()
    }

    private func ticket(_ stage: GiftPrompt) -> some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
            ZStack {
                Image("ticket").resizable().scaledToFit().accessibilityHidden(true)
                VStack(spacing: 14) {
                    if stage == .insufficient {
                        Text("You need \(shortfall) more Coins.").font(.headline)
                    } else {
                        VStack(spacing: 4) {
                            Text("Send \(quantity) × \(Self.names[selected]) to \(recipient)?").font(.headline)
                            Text("\(cost(selected)) Coins each · \(total) Coins total").font(.subheadline)
                        }
                    }
                    HStack(spacing: 12) {
                        Button("Cancel") { prompt = nil }
                            .frame(minWidth: 78, minHeight: 44).background(.white, in: Capsule())
                        Button(stage == .insufficient ? "Open Wallet" : sending ? "Sending…" : "Confirm") {
                            if stage == .insufficient {
                                prompt = nil
                                returningFromWallet = true
                                app.open(.wallet)
                            } else if shortfall > 0 {
                                prompt = .insufficient
                            } else { send() }
                        }.padding(.horizontal, 12).frame(minHeight: 44).foregroundStyle(.white).background(.black, in: Capsule())
                    }.font(.subheadline.bold()).disabled(sending)
                }.multilineTextAlignment(.center).foregroundStyle(.black).padding(.horizontal, 31).padding(.top, 32)
            }.frame(maxWidth: 360).padding(.horizontal, 18)
        }
    }

    private func send() {
        guard !sending, let work, work.authorID != app.userID, shortfall == 0 || needsVerification, app.requireAccount() else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                try await app.mutate("gift", ["id": work.id, "gift": String(selected),
                                             "quantity": String(quantity), "requestID": requestID.uuidString])
                requestID = UUID()
                prompt = nil
                needsVerification = false
                receipt = true
            } catch {
                needsVerification = error is URLError || error is DecodingError
                prompt = nil
                app.present(error)
            }
        }
    }
}
