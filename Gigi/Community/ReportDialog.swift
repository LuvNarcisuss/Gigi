import SwiftUI

struct ReportDialog<Content: View>: View {
    var closeLabel = "Close"
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
                .accessibilityHidden(true)

            VStack(spacing: 10) {
                ViewThatFits(in: .vertical) {
                    content().fixedSize(horizontal: false, vertical: true)
                    ScrollView { content() }
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(.black)
                .padding(16)
                .background(
                    LinearGradient(colors: [Palette.lime, .white], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 16)
                )

                Button(action: onClose) {
                    CommunityIcon(name: "closeIcon", size: 24)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(closeLabel)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 8)
            .frame(maxWidth: 480)
            .buttonStyle(.plain)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, onClose)
        }
    }
}

struct ReportDialogButton: View {
    let title: String
    var icon: String?
    var iconColor: Color = .yellow
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.title)
                        .foregroundStyle(iconColor)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(icon == nil ? .subheadline.weight(.semibold) : .footnote)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: icon == nil ? 44 : 84)
            .background(.black, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ReportReasonList: View {
    let title: String
    let select: (String) -> Void

    var body: some View {
        VStack(spacing: 9) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(SafetyAction.reasons, id: \.self) { reason in
                ReportDialogButton(title: reason) { select(reason) }
            }
        }
    }
}

struct BlockDancerDialog: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    let authorID: String
    @State private var blocking = false

    var body: some View {
        ReportDialog(closeLabel: "Cancel", onClose: { if !blocking { dismiss() } }) {
            VStack(spacing: 12) {
                Text("Block \(app.data.dancer(authorID)?.name ?? "this dancer")?")
                    .font(.headline).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text("You will no longer see each other's works or be able to follow or message each other.")
                    .font(.subheadline).multilineTextAlignment(.center)
                ReportDialogButton(title: "Block Dancer", action: blockAuthor)
                    .accessibilityIdentifier("block.confirm")
            }
        }
        .disabled(blocking)
        .interactiveDismissDisabled(blocking)
    }

    private func blockAuthor() {
        guard !blocking else { return }
        blocking = true
        Task {
            defer { blocking = false }
            do { try await app.moderate(.block(id: authorID)) }
            catch { app.present(error) }
        }
    }
}
