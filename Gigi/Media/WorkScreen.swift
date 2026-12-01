import SwiftUI

struct WorkScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var replyTargetID: String?
    @State private var revision: Work?
    @State private var removing = false
    @State private var reportTarget: ReportTarget?
    @State private var blocking = false

    private var work: Work? {
        app.data.works.first { $0.id == id && !app.data.blocked.contains($0.authorID) &&
            ($0.status == "approved" || $0.authorID == app.userID) }
    }

    var body: some View {
        Group {
            if let work {
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        media(work)
                        if work.status == "approved" {
                            HStack {
                                WorkReaction(work: work, kind: .like)
                                WorkReaction(work: work, kind: .save)
                                Label(String(app.data.discussion(for: id).count), systemImage: "bubble.left")
                                Spacer()
                                if work.views > 0 {
                                    Label(String(work.views), systemImage: "eye")
                                }
                            }.font(.caption)
                            DanceTitle("Discussion")
                            DiscussionRows(workID: id, replyTargetID: $replyTargetID,
                                           onCommentReportAcknowledged: returnToVideo)
                        } else {
                            Text(work.status.capitalized).font(.headline).foregroundStyle(Palette.mint)
                            if let reason = work.reason, !reason.isEmpty { Text(reason) }
                            if work.status == "rejected" {
                                PrimaryButton("Edit and Resubmit") { revision = work }
                            }
                        }
                    }.padding(16)
                }
                .safeAreaInset(edge: .bottom) {
                    if work.status == "approved" { DiscussionInput(workID: id, replyTargetID: $replyTargetID).padding(.horizontal, 14).background(.black) }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if work.status == "approved" { WorkShareLink(work: work) }
                            if work.authorID == app.userID {
                                Button("Remove Work", role: .destructive) { removing = true }
                            } else {
                                Button("Report Work") { reportTarget = .init(id: work.id, kind: "work") }
                                Button("Report Dancer") { reportTarget = .init(id: work.authorID, kind: "account") }
                                Button("Block Dancer", role: .destructive) { blocking = true }
                            }
                        } label: { Label("Work options", systemImage: "ellipsis.circle.fill") }
                    }
                }
            } else if case .work(id, _) = app.paths[app.selectedTab].last,
                      app.data.reports?.contains(where: { $0.kind == "work" && $0.target == id }) != true {
                SharedRecovery(message: "This work is unavailable.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain)
        .toolbar(.visible, for: .navigationBar)
        .confirmationDialog("Remove this work?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove Work", role: .destructive) { app.perform("removeWork", ["id": id]) { dismiss() } }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(item: $reportTarget) { target in
            MediaReportDialog(id: target.id, kind: target.kind)
        }
        .confirmationDialog("Block this dancer?", isPresented: $blocking, titleVisibility: .visible) {
            if let work { BlockDancerButton(id: work.authorID) }
        }
        .navigationDestination(item: $revision) { work in ComposerScreen(challengeID: work.challengeID, revision: work) }
    }

    private func returnToVideo() {
        let tab = app.selectedTab
        var path = app.paths[tab]
        guard work?.kind == "video", case .work(id, let fromPlayer) = path.popLast() else { return }
        // Only the player that opened Details is guaranteed to be showing this video.
        if fromPlayer, case .player? = path.last {
            app.paths[tab] = path
        } else {
            app.paths[tab] = path + [.player(id)]
        }
    }

    private func media(_ work: Work) -> some View {
        Rectangle().fill(.black).aspectRatio(1.15, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    Artwork(work.cover ?? work.media).frame(width: geometry.size.width, height: geometry.size.height).clipped()
                }
            }
            .overlay(alignment: .center) {
                if work.kind == "video" {
                    DanceAssetButton(image: "playIcon", label: "Watch clip", size: 46) { app.open(.player(work.id)) }
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Button { app.open(.creator(work.authorID)) } label: {
                            HStack { CommunityAvatar(dancer: app.data.dancer(work.authorID), size: 32)
                                Text(app.data.dancer(work.authorID)?.name ?? "Dancer").font(.headline) }
                        }
                        Spacer(); Text(work.style).font(.caption)
                    }
                    Text(work.caption).font(.subheadline)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct ReportTarget: Identifiable {
    let id: String
    let kind: String
}

struct BlockDancerButton: View {
    @EnvironmentObject private var app: GigiStore
    let id: String
    var body: some View {
        Button("Block Dancer", role: .destructive) {
            Task {
                do { try await app.moderate(.block(id: id)) }
                catch { app.present(error) }
            }
        }
    }
}

struct MediaReportDialog: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    let kind: String
    var onCommentReported: (() -> Void)? = nil
    @State private var submitting = false

    var body: some View {
        ReportDialog(closeLabel: "Cancel", onClose: { if !submitting { dismiss() } }) {
            ReportReasonList(title: "Report \(kind.capitalized)", select: submit)
        }
        .disabled(submitting)
        .interactiveDismissDisabled(submitting)
        .presentationBackground(.clear)
    }

    private func submit(_ reason: String) {
        guard !submitting else { return }
        submitting = true
        Task {
            defer { submitting = false }
            do {
                try await app.moderate(.report(id: id, kind: kind, reason: reason),
                                       onCommentReported: onCommentReported)
            } catch { app.present(error) }
        }
    }
}

struct DiscussionRows: View {
    private enum ReportStep {
        case actions, reasons(ReportTarget), received, acknowledged, confirmBlock(DanceComment)
    }

    @EnvironmentObject private var app: GigiStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let workID: String
    @Binding var replyTargetID: String?
    var openProfile: ((Route) -> Void)? = nil
    let onCommentReportAcknowledged: () -> Void
    @State private var selectedComment: DanceComment?
    @State private var reportStep = ReportStep.actions
    @State private var removal: DanceComment?
    @State private var blocking: DanceComment?

    var body: some View {
        let comments = DanceComment.inThreadOrder(app.data.discussion(for: workID))
        let byID = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
        if comments.isEmpty { Text("Be the first to comment.").font(.subheadline).foregroundStyle(.secondary) }
        VStack(alignment: .leading, spacing: 12) {
            ForEach(comments) { comment in
                let dancer = app.data.dancer(comment.authorID)
                let parent = comment.parentID.flatMap { byID[$0] }
                HStack(alignment: .top, spacing: 6) {
                    Button { if let openProfile { openProfile(.creator(comment.authorID)) } else { app.open(.creator(comment.authorID)) } } label: {
                        CommunityAvatar(dancer: dancer, size: 45)
                    }.accessibilityLabel("View \(dancer?.name ?? "dancer")")
                    VStack(alignment: .leading, spacing: 5) {
                        Text(dancer?.name ?? "Dancer").font(.subheadline.bold())
                        if let parent {
                            Text("Reply to \(app.data.dancer(parent.authorID)?.name ?? "Dancer")")
                                .font(.caption).foregroundStyle(Palette.mint)
                        }
                        Text(comment.text).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button { replyTargetID = comment.id } label: {
                        Image(systemName: "arrowshape.turn.up.left").font(.subheadline)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Reply")
                    .accessibilityHint("Reply to \(dancer?.name ?? "this dancer")")
                    .accessibilityIdentifier("discussion.reply." + comment.id)
                    Group {
                        if app.userID == comment.authorID {
                            Menu {
                                Button("Remove Comment", role: .destructive) { removal = comment }
                            } label: { optionsIcon }
                        } else {
                            Button { selectedComment = comment } label: { optionsIcon }
                        }
                    }.accessibilityLabel("Comment options")
                        .accessibilityIdentifier("discussion.options." + comment.id)
                }.padding(.leading, parent == nil ? 0 : 18)
            }
        }
        .fullScreenCover(item: $selectedComment, onDismiss: finishCommentOptions) { comment in
            commentPanel(for: comment)
                .presentationBackground(.clear)
        }
        .confirmationDialog("Block this dancer?", isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }),
                            titleVisibility: .visible, presenting: blocking) { comment in
            BlockDancerButton(id: comment.authorID)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Remove this comment?", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                            titleVisibility: .visible, presenting: removal) { comment in
            Button("Remove Comment", role: .destructive) { app.perform("removeComment", ["id": comment.id]) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var optionsIcon: some View {
        Image(systemName: "ellipsis").rotationEffect(.degrees(90))
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }

    @ViewBuilder private func commentPanel(for comment: DanceComment) -> some View {
        switch reportStep {
        case .actions, .confirmBlock:
            ReportDialog(closeLabel: "Cancel", onClose: { selectedComment = nil }) {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    ReportDialogButton(title: "Block Dancer", icon: "minus.circle.fill", iconColor: .orange) {
                        reportStep = .confirmBlock(comment)
                        selectedComment = nil
                    }
                    ReportDialogButton(title: "Report Comment", icon: "exclamationmark.circle.fill") {
                        reportStep = .reasons(ReportTarget(id: comment.id, kind: "comment"))
                    }
                    ReportDialogButton(title: "Report Dancer", icon: "exclamationmark.circle.fill") {
                        reportStep = .reasons(ReportTarget(id: comment.authorID, kind: "account"))
                    }
                }
            }
        case .reasons(let target):
            MediaReportDialog(id: target.id, kind: target.kind) {
                if replyTargetID == target.id { replyTargetID = nil }
                reportStep = .received
            }
        case .received, .acknowledged:
            SafetyReceiptDialog {
                reportStep = .acknowledged
                selectedComment = nil
            }
            .interactiveDismissDisabled()
        }
    }

    private func finishCommentOptions() {
        let dismissedStep = reportStep
        reportStep = .actions
        switch dismissedStep {
        case .acknowledged: onCommentReportAcknowledged()
        case .confirmBlock(let comment): blocking = comment
        default: break
        }
    }
}

struct DiscussionInput: View {
    @EnvironmentObject private var app: GigiStore
    let workID: String
    @Binding var replyTargetID: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var requestID = UUID()
    @State private var requestText = ""
    @State private var requestParent: String?
    @FocusState private var focused: Bool

    private var parent: DanceComment? {
        guard let replyTargetID else { return nil }
        return app.data.comments.first { $0.id == replyTargetID && $0.workID == workID && !app.data.blocked.contains($0.authorID) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if replyTargetID != nil {
                HStack {
                    if let parent {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Replying to \(app.data.dancer(parent.authorID)?.name ?? "Dancer")").font(.caption.bold())
                            Text(parent.text).font(.caption).lineLimit(1)
                        }
                    } else { Text("Original comment unavailable").font(.caption) }
                    Spacer()
                    Button { replyTargetID = nil } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.accessibilityLabel("Cancel reply")
                }.foregroundStyle(.white)
            }
            HStack {
                TextField(replyTargetID == nil ? "Add a comment…" : "Add a reply…", text: $draft, axis: .vertical)
                    .lineLimit(1...4).focused($focused).foregroundStyle(.black).environment(\.colorScheme, .light)
                Button(sending ? "Sending" : "Send", action: send)
                    .font(.subheadline.bold()).foregroundStyle(.black).padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Palette.gradient, in: Capsule())
                    .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (replyTargetID != nil && parent == nil))
            }
            .padding(.leading, 15).padding(4).background(.white, in: RoundedRectangle(cornerRadius: 24))
        }
        .padding(.vertical, 6)
        .onChange(of: replyTargetID) { _, id in if id != nil { focused = true } }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = replyTargetID
        guard !text.isEmpty, !sending else { return }
        guard text.unicodeScalars.count <= 2000 else { app.fail("Keep your comment to 2,000 characters or fewer."); return }
        if text != requestText || target != requestParent {
            requestID = UUID()
            requestText = text
            requestParent = target
        }
        var fields = ["id": workID, "text": text, "requestID": requestID.uuidString]
        fields["parentID"] = target
        sending = true
        Task {
            defer { sending = false }
            do {
                try await app.mutate(target == nil ? "comment" : "reply", fields)
                requestText = ""
                if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text && replyTargetID == target {
                    draft = ""
                    replyTargetID = nil
                    focused = false
                }
            } catch { app.present(error) }
        }
    }
}

struct DiscussionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let workID: String
    @State private var replyTargetID: String?
    var openProfile: ((Route) -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                DanceTitle("Comments"); Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Close")
            }
            ScrollView {
                DiscussionRows(workID: workID, replyTargetID: $replyTargetID, openProfile: openProfile,
                               onCommentReportAcknowledged: { dismiss() })
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            DiscussionInput(workID: workID, replyTargetID: $replyTargetID)
        }
        .padding(.horizontal, 16).padding(.top, 10)
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain).presentationDetents([.medium, .large])
    }
}
