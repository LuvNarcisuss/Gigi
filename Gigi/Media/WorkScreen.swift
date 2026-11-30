import SwiftUI

struct WorkScreen: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    let id: String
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
                            DiscussionRows(workID: id)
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
                    if work.status == "approved" { DiscussionInput(workID: id).padding(.horizontal, 14).background(.black) }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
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
            } else { SharedRecovery(message: "This work is unavailable.") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain)
        .toolbar(.visible, for: .navigationBar)
        .confirmationDialog("Remove this work?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove Work", role: .destructive) { app.perform("removeWork", ["id": id]) { dismiss() } }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $reportTarget) { target in MediaReportSheet(id: target.id, kind: target.kind) }
        .confirmationDialog("Block this dancer?", isPresented: $blocking, titleVisibility: .visible) {
            if let work { BlockDancerButton(id: work.authorID) }
        }
        .navigationDestination(item: $revision) { work in ComposerScreen(challengeID: work.challengeID, revision: work) }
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

private struct ReportTarget: Identifiable {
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

struct MediaReportSheet: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    let kind: String
    @State private var submitting = false


    var body: some View {
        VStack(spacing: 10) {
            Text("Report \(kind.capitalized)").font(.title2.bold()).padding(.vertical, 10)
            ForEach(SafetyAction.reasons, id: \.self) { reason in
                Button(reason) {
                    guard !submitting else { return }
                    submitting = true
                    Task {
                        defer { submitting = false }
                        do {
                            try await app.moderate(.report(id: id, kind: kind, reason: reason))
                        }
                        catch { app.present(error) }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(.black)
                .background(.white, in: RoundedRectangle(cornerRadius: 10))
            }
            Button("Cancel") { dismiss() }.frame(minHeight: 44)
        }.interactiveDismissDisabled(submitting).disabled(submitting).padding(20).frame(maxHeight: .infinity)
            .background(Palette.gradient).foregroundStyle(.black).presentationDetents([.medium, .large])
    }
}

struct DiscussionRows: View {
    @EnvironmentObject private var app: GigiStore
    let workID: String
    var openProfile: ((Route) -> Void)? = nil
    @State private var report: ReportTarget?
    @State private var removal: DanceComment?
    @State private var blocking: DanceComment?

    var body: some View {
        let comments = app.ordered(app.data.discussion(for: workID), list: "discussion-\(workID)", id: \.id)
        if comments.isEmpty { Text("Be the first to comment.").font(.subheadline).foregroundStyle(.secondary) }
        VStack(alignment: .leading, spacing: 12) {
            ForEach(comments) { comment in
                let dancer = app.data.dancer(comment.authorID)
                HStack(alignment: .top, spacing: 10) {
                    Button { if let openProfile { openProfile(.creator(comment.authorID)) } else { app.open(.creator(comment.authorID)) } } label: {
                        CommunityAvatar(dancer: dancer, size: 45)
                    }.accessibilityLabel("View \(dancer?.name ?? "dancer")")
                    VStack(alignment: .leading, spacing: 5) {
                        Text(dancer?.name ?? "Dancer").font(.subheadline.bold())
                        Text(comment.text).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Menu {
                        if app.userID == comment.authorID {
                            Button("Remove Comment", role: .destructive) { removal = comment }
                        } else {
                            Button("Report Comment") { report = ReportTarget(id: comment.id, kind: "comment") }
                            Button("Report Dancer") { report = ReportTarget(id: comment.authorID, kind: "account") }
                            Button("Block Dancer", role: .destructive) { blocking = comment }
                        }
                    } label: {
                        Image(systemName: "ellipsis").rotationEffect(.degrees(90)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Comment options")
                }
            }
        }
        .sheet(item: $report) { target in MediaReportSheet(id: target.id, kind: target.kind) }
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
}

struct DiscussionInput: View {
    @EnvironmentObject private var app: GigiStore
    let workID: String
    @State private var draft = ""
    @State private var sending = false
    @State private var requestID = UUID()
    @State private var requestText = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack {
            TextField("Add a comment…", text: $draft, axis: .vertical)
                .lineLimit(1...4).focused($focused).foregroundStyle(.black).environment(\.colorScheme, .light)
            Button(sending ? "Sending" : "Send") {
                let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty && !sending else { return }
                guard text.unicodeScalars.count <= 2000 else { app.fail("Keep your comment to 2,000 characters or fewer."); return }
                if text != requestText { requestID = UUID(); requestText = text }
                sending = true
                Task {
                    defer { sending = false }
                    do {
                        try await app.mutate("comment", ["id": workID, "text": text, "requestID": requestID.uuidString])
                        requestText = ""
                        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = ""; focused = false }
                    } catch { app.present(error) }
                }
            }.font(.subheadline.bold()).foregroundStyle(.black).padding(.horizontal, 14).frame(minHeight: 44)
                .background(Palette.gradient, in: Capsule()).disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.leading, 15).padding(4).background(.white, in: RoundedRectangle(cornerRadius: 24))
        .padding(.vertical, 6)
    }
}

struct DiscussionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let workID: String
    var openProfile: ((Route) -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                DanceTitle("Comments"); Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Close")
            }
            ScrollView { DiscussionRows(workID: workID, openProfile: openProfile).frame(maxWidth: .infinity, alignment: .leading) }
            DiscussionInput(workID: workID)
        }
        .padding(.horizontal, 16).padding(.top, 10)
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain).presentationDetents([.medium, .large])
    }
}
