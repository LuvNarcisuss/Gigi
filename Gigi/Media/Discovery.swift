import SwiftUI

extension CommunitySnapshot {
    var discoverableWorks: [Work] {
        works.filter { $0.status == "approved" && !blocked.contains($0.authorID) }
    }

    func dancer(_ id: String) -> Dancer? {
        dancers.first { $0.id == id && !blocked.contains(id) }
    }

    func suggestedDancers(for viewer: String?) -> [Dancer] {
        let candidates = dancers.filter { $0.id != viewer && !blocked.contains($0.id) && $0.portrait != nil }
        return candidates.filter { !$0.isStudioPublisher } + candidates.filter(\.isStudioPublisher)
    }

    func clips(popular: Bool) -> [Work] {
        let videos = discoverableWorks.filter { $0.kind == "video" && (!popular || ($0.recentEngagement ?? 0) > 0) }
        let dated: [(work: Work, date: Date)] = videos.map { ($0, danceDate($0.createdAt) ?? Date.distantPast) }
        return dated.sorted { lhs, rhs in
            let leftScore = lhs.work.recentEngagement ?? 0
            let rightScore = rhs.work.recentEngagement ?? 0
            if popular && leftScore != rightScore { return leftScore > rightScore }
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.work.id < rhs.work.id
        }.map { $0.work }
    }

    func discussion(for workID: String) -> [DanceComment] {
        let visible = comments.filter { $0.workID == workID && !blocked.contains($0.authorID) }
        let dated: [(comment: DanceComment, date: Date)] = visible.map { ($0, danceDate($0.createdAt) ?? Date.distantPast) }
        return dated.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.comment.id < rhs.comment.id
        }.map { $0.comment }
    }
}

func danceDate(_ value: String?) -> Date? {
    guard let value else { return nil }
    return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
        ?? (try? Date.ISO8601FormatStyle().parse(value))
}

extension DanceChallenge {
    func acceptsEntries(at date: Date) -> Bool {
        guard let end = danceDate(deadline) else { return false }
        return end > date
    }
}

func clipTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}

struct DanceAssetButton: View {
    let image: String
    let label: String
    var size: CGFloat = 24
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(image).resizable().scaledToFit().frame(width: size, height: size)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct HomeScreen: View {
    @EnvironmentObject private var app: GigiStore
    @State private var joining: DanceChallenge?
    @State private var confirmedChallenge: String?
    @State private var searching = false
    @State private var query = ""
    @FocusState private var searchFocus: Bool

    private var suggested: [Dancer] {
        app.data.suggestedDancers(for: app.userID)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 1) {
                    DanceTitle("Dance")
                    Spacer()
                    DanceAssetButton(image: "addPost", label: "Create a post") { app.open(.composer(nil)) }
                    DanceAssetButton(image: "searchIcon", label: searching ? "Close search" : "Search") {
                        searching.toggle()
                        if !searching { query = "" }
                        searchFocus = searching
                    }
                    .accessibilityIdentifier("home.search")
                }
                if searching {
                    TextField("Search dancers, clips, and challenges", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(12).background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                        .submitLabel(.search).focused($searchFocus)
                        .onSubmit { searchFocus = false }
                    DiscoveryResults(query: query)
                } else {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        ChallengeBanner(challenge: app.data.challenges.first { $0.acceptsEntries(at: context.date) } ?? app.data.challenges.first,
                                        date: context.date) { joining = $0 }
                    }
                    DanceTitle("Suggested Dancers")
                    if suggested.isEmpty {
                        Text("No dancers to suggest yet.").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal) {
                            HStack(alignment: .top, spacing: 12) {
                                ForEach(app.ordered(suggested, list: "suggested", tab: 0, id: \.id)) { dancer in
                                    VStack(spacing: 4) {
                                        ZStack(alignment: .bottom) {
                                            Button { app.open(.creator(dancer.id)) } label: {
                                                CommunityAvatar(dancer: dancer, size: 80, square: true)
                                            }
                                            .padding(.bottom, 8).accessibilityLabel("View \(dancer.name)")
                                            DanceAssetButton(image: app.data.following.contains(dancer.id) ? "followCheck" : "followPlus",
                                                             label: app.data.following.contains(dancer.id) ? "Unfollow \(dancer.name)" : "Follow \(dancer.name)", size: 18) {
                                                app.perform("follow", ["id": dancer.id, "enabled": String(!app.data.following.contains(dancer.id))])
                                            }
                                            .offset(y: 12)
                                        }
                                        Text(dancer.name).font(.caption.weight(.semibold)).lineLimit(1).frame(width: 80)
                                    }
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                    DanceTitle("Tutorials")
                    let tutorials = app.data.discoverableWorks.filter { $0.tutorial && $0.kind == "video" }
                    if tutorials.isEmpty { CommunityEmpty(title: "No tutorials available yet.") }
                    ForEach(app.ordered(tutorials, list: "tutorials", tab: 0, id: \.id)) { work in TutorialCard(work: work) }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain)
        .refreshable { await app.refresh(reorderLists: true) }
        .fullScreenCover(item: $joining, onDismiss: {
            if let id = confirmedChallenge {
                confirmedChallenge = nil
                app.open(.challenge(id))
            }
        }) { challenge in
            ChallengeInvitation(challenge: challenge, cancel: { joining = nil }) {
                confirmedChallenge = challenge.id
                joining = nil
            }
            .presentationBackground(.clear)
        }
    }
}

private struct ChallengeInvitation: View {
    let challenge: DanceChallenge
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.58).ignoresSafeArea()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let open = challenge.acceptsEntries(at: context.date)
                VStack(spacing: 18) {
                    Text(open ? "Join \(challenge.title)?" : "Submissions are closed.")
                        .font(.headline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { actions(open: open) }
                        VStack(spacing: 6) { actions(open: open) }
                    }
                }
                .padding(.horizontal, 32).padding(.top, 58).padding(.bottom, 42)
                .frame(maxWidth: 340, minHeight: 211)
                .foregroundStyle(.black)
                .background {
                    Image("ticket").resizable(capInsets: EdgeInsets(top: 55, leading: 24, bottom: 40, trailing: 26))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private func actions(open: Bool) -> some View {
        Button("Cancel", action: cancel)
            .font(.subheadline).foregroundStyle(.black)
            .padding(.horizontal, 18).frame(minWidth: 88, minHeight: 44).background(.white, in: Capsule())
        Button(open ? "Join Now" : "View Entries", action: confirm)
            .font(.subheadline.bold()).foregroundStyle(.white)
            .padding(.horizontal, 18).frame(minWidth: 88, minHeight: 44).background(.black, in: Capsule())
            .accessibilityIdentifier("challenge.confirm")
    }
}

private struct ChallengeBanner: View {
    @EnvironmentObject private var app: GigiStore
    let challenge: DanceChallenge?
    let date: Date
    let join: (DanceChallenge) -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let challenge {
                Button { app.open(.challenge(challenge.id)) } label: {
                    cover
                }.accessibilityLabel("Browse \(challenge.title)")
            } else {
                cover.accessibilityHidden(true)
            }
            HStack {
                VStack(alignment: .leading) {
                    Text(challenge?.title ?? "Weekly Challenge").font(.headline.bold())
                    if let deadline = danceDate(challenge?.deadline) {
                        let label = deadline > date ? "Ends" : "Ended"
                        Text("\(label) \(deadline.formatted(date: .abbreviated, time: .omitted))").font(.caption)
                    } else {
                        Text("No open challenge").font(.caption)
                    }
                }
                .accessibilityHidden(challenge != nil)
                Spacer()
                if let challenge {
                    let open = challenge.acceptsEntries(at: date)
                    Button {
                        if challenge.acceptsEntries(at: .now) { join(challenge) }
                        else { app.open(.challenge(challenge.id)) }
                    } label: {
                        Text(open ? "Join Now" : "View Entries")
                            .font(.caption.bold()).foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Palette.gradient, in: Capsule()).frame(minHeight: 44)
                    }
                }
            }
            .padding(12).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).stroke(.white.opacity(0.5), lineWidth: 0.7) }
            .padding(12)
        }
        .aspectRatio(1.8, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 19))
    }

    private var cover: some View {
        GeometryReader { geometry in
            Artwork(challenge?.cover ?? "asset:challengeCover")
                .frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.contentShape(Rectangle())
    }
}

private struct DiscoveryResults: View {
    @EnvironmentObject private var app: GigiStore
    let query: String
    private func matches(_ value: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || value.localizedCaseInsensitiveContains(trimmed)
    }
    var body: some View {
        let dancers = app.data.dancers.filter { !app.data.blocked.contains($0.id) && $0.matchesSearch(query) }
        let works = app.data.clips(popular: false).filter { matches("\($0.caption) \($0.style) \(app.data.dancer($0.authorID)?.name ?? "")") }
        let challenges = app.data.challenges.filter { matches("\($0.title) \($0.prompt)") }
        Group {
            DanceTitle("Dancers")
            if dancers.isEmpty { Text("No matching dancers.").foregroundStyle(.secondary) }
            ForEach(app.ordered(dancers, list: "search-dancers", tab: 0, id: \.id)) { dancer in
                Button { app.open(.creator(dancer.id)) } label: {
                    HStack {
                        CommunityAvatar(dancer: dancer)
                        Text(dancer.name)
                        Spacer()
                        Text("@" + dancer.handle).font(.caption)
                    }
                    .contentShape(Rectangle())
                }.accessibilityIdentifier("search.dancer." + dancer.id)
            }
            DanceTitle("Clips")
            if works.isEmpty { Text("No matching clips.").foregroundStyle(.secondary) }
            ForEach(app.ordered(works, list: "search-clips", tab: 0, id: \.id)) { work in
                Button { app.open(.player(work.id)) } label: {
                    HStack {
                        Artwork(work.cover).frame(width: 64, height: 56).clipped().cornerRadius(8)
                        Text(work.caption.isEmpty ? work.style : work.caption).multilineTextAlignment(.leading)
                        Spacer(); Text(clipTime(work.duration)).font(.caption.monospacedDigit())
                    }
                }
            }
            DanceTitle("Challenges")
            if challenges.isEmpty { Text("No matching challenges.").foregroundStyle(.secondary) }
            ForEach(app.ordered(challenges, list: "search-challenges", tab: 0, id: \.id)) { challenge in
                Button { app.open(.challenge(challenge.id)) } label: {
                    HStack { Text(challenge.title); Spacer(); Image(systemName: "chevron.right") }.frame(minHeight: 44)
                }.accessibilityIdentifier("search.challenge." + challenge.id)
            }
        }
    }
}

struct TutorialCard: View {
    @EnvironmentObject private var app: GigiStore
    let work: Work
    var body: some View {
        VStack(spacing: 0) {
            Button { app.open(.player(work.id)) } label: {
                Rectangle().fill(.black).aspectRatio(2.18, contentMode: .fit)
                    .overlay { GeometryReader { geometry in
                        Artwork(work.cover).frame(width: geometry.size.width, height: geometry.size.height).clipped()
                    } }
                    .overlay { Image("playIcon").resizable().scaledToFit().frame(width: 44, height: 44) }
            }.accessibilityLabel("Play \(work.caption)")
            HStack(spacing: 6) {
                Button { app.open(.creator(work.authorID)) } label: {
                    HStack {
                        CommunityAvatar(dancer: app.data.dancer(work.authorID), size: 27)
                            .allowsHitTesting(false)
                        Text(app.data.dancer(work.authorID)?.name ?? "Dancer").lineLimit(1)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("View \(app.data.dancer(work.authorID)?.name ?? "Dancer") profile")
                .accessibilityIdentifier("clip.author.\(work.id)")
                Spacer()
                WorkReaction(work: work, kind: .like)
                WorkReaction(work: work, kind: .save)
            }
            .font(.caption.weight(.medium)).padding(.horizontal, 10)
            .foregroundStyle(.black).background(.white)
        }.clipShape(RoundedRectangle(cornerRadius: 17)).buttonStyle(.plain)
    }
}

enum WorkReactionKind { case like, save }

struct WorkReaction: View {
    @EnvironmentObject private var app: GigiStore
    let work: Work
    let kind: WorkReactionKind
    var body: some View {
        let isLike = kind == .like
        let selected = isLike ? app.data.liked.contains(work.id) : app.data.saved.contains(work.id)
        Button {
            app.perform(isLike ? "like" : "save", ["id": work.id, "enabled": String(!selected)])
        } label: {
            HStack(spacing: 3) {
                if isLike {
                    Image("likeIcon").renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 16, height: 16)
                } else {
                    Image(selected ? "savedIcon" : "saveIcon").resizable().scaledToFit()
                        .frame(width: 16, height: 16)
                }
                Text("\(isLike ? work.likes : work.saves)").monospacedDigit()
            }
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            .foregroundStyle(selected ? Color.orange : Color.gray)
        }
        .accessibilityLabel(isLike ? (selected ? "Unlike" : "Like") : (selected ? "Unsave" : "Save"))
        .accessibilityValue(String(isLike ? work.likes : work.saves))
    }
}

struct ClipsScreen: View {
    @EnvironmentObject private var app: GigiStore
    @SceneStorage("gigiClipsPopular") private var popular = false
    @State private var selectedClip: Work?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 7) {
                        DanceTitle("Clips")
                        Text("Find Your Vibe").font(.title3.bold())
                    }
                    Spacer()
                    Image("clipDancers").resizable().scaledToFit().frame(width: 105, height: 91).accessibilityHidden(true)
                }
                HStack(spacing: 10) {
                    ForEach([false, true], id: \.self) { value in
                        Button { popular = value } label: {
                            Text(value ? "Popular" : "All").font(.subheadline.weight(.medium))
                                .foregroundStyle(.black).padding(.horizontal, 19).padding(.vertical, 6)
                                .background { if popular == value { Capsule().fill(Palette.gradient) } else { Capsule().fill(.white) } }
                                .frame(minHeight: 44)
                        }.accessibilityAddTraits(popular == value ? .isSelected : [])
                    }
                }
                let works = app.data.clips(popular: popular)
                if works.isEmpty {
                    CommunityEmpty(title: popular ? "No popular clips this week." : "No clips available yet.")
                    if popular { Button("Browse All Clips") { popular = false }.foregroundStyle(Palette.mint) }
                }
                WorkGrid(works: popular ? works : app.ordered(works, list: "clips-false", tab: 1, id: \.id)) { work in
                    if app.requireAccount() { selectedClip = work }
                }
            }.padding(.horizontal, 14).padding(.bottom, 20)
        }
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain)
        .refreshable { await app.refresh(reorderLists: true) }
        .fullScreenCover(item: $selectedClip) { work in
            ClipCoverOptions(work: work)
                .presentationBackground(.clear)
        }
    }
}

private struct ClipCoverOptions: View {
    private enum Step { case actions, report, confirmBlock }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let work: Work
    @State private var step = Step.actions

    var body: some View {
        switch step {
        case .actions:
            ReportDialog(onClose: { dismiss() }) {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 22))
                layout {
                    ReportDialogButton(title: "Block Dancer", icon: "minus.circle.fill", iconColor: .orange) {
                        step = .confirmBlock
                    }
                    ReportDialogButton(title: "Report Clip", icon: "exclamationmark.circle.fill") {
                        step = .report
                    }
                }
                .padding(10)
            }
        case .report:
            MediaReportDialog(id: work.id, kind: "work")
        case .confirmBlock:
            BlockDancerDialog(authorID: work.authorID)
        }
    }
}

struct WorkGrid: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let works: [Work]
    var onMore: ((Work) -> Void)? = nil

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 9) {
            ForEach(works) { work in
                Color.clear.aspectRatio(0.70, contentMode: .fit)
                    .overlay {
                        GeometryReader { cell in
                            ZStack(alignment: .bottomLeading) {
                                cardArtwork(work, size: cell.size)
                                    .accessibilityHidden(true)
                                    .allowsHitTesting(false)
                                Button { app.open(work.kind == "video" ? .player(work.id) : .work(work.id)) } label: {
                                    Color.clear.frame(width: cell.size.width, height: cell.size.height)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(work.kind == "video" ? "Watch clip" : "View photo"): \(work.caption), \(work.style)")
                                .accessibilityIdentifier("clip.card.\(work.id)")
                                cardFooter(work)
                            }
                            .frame(width: cell.size.width, height: cell.size.height)
                            .overlay(alignment: .topTrailing) {
                                if let onMore, work.kind == "video", work.authorID != app.userID {
                                    Button { onMore(work) } label: {
                                        CommunityIcon(name: "moreIcon", size: 24)
                                            .background { Circle().fill(.black).padding(2) }
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("More options for \(work.caption.isEmpty ? work.style : work.caption)")
                                    .accessibilityIdentifier("clip.more.\(work.id)")
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.84), lineWidth: 1)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                    }
            }
        }
    }

    private func cardArtwork(_ work: Work, size: CGSize) -> some View {
        Artwork(work.cover)
            .frame(width: size.width, height: size.height).clipped()
            .overlay(alignment: .topLeading) {
                if work.kind == "video" {
                    Text(clipTime(work.duration)).font(.caption2.bold().monospacedDigit())
                        .padding(.horizontal, 7).padding(.vertical, 4).background(.black.opacity(0.67), in: Capsule()).padding(8)
                }
            }
            .foregroundStyle(.white)
    }

    private func cardFooter(_ work: Work) -> some View {
        let dancer = app.data.dancer(work.authorID)
        return VStack(alignment: .leading, spacing: 4) {
            Group {
                Text(dancer?.name ?? "Dancer").font(.subheadline.bold())
                Text(work.style).font(.caption)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            HStack(spacing: 3) {
                if work.kind == "video" {
                    ClipAuthorAvatar(work: work, size: 24)
                } else {
                    CommunityAvatar(dancer: dancer, size: 19).padding(4).allowsHitTesting(false)
                }
                Text(work.kind == "video" ? "Watch Clip" : "View Photo")
                    .font(.caption2.bold()).padding(.trailing, 8)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .background { Capsule().fill(.white.opacity(0.22)).allowsHitTesting(false) }
        }
        .lineLimit(1).foregroundStyle(.white).padding(9).frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
    }
}

struct ChallengeScreen: View {
    @EnvironmentObject private var app: GigiStore
    let id: String
    var body: some View {
        ScrollView {
            if let challenge = app.data.challenges.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 17) {
                    Rectangle().fill(.clear).aspectRatio(1.65, contentMode: .fit)
                        .overlay { Artwork(challenge.cover ?? "asset:challengeCover") }
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .accessibilityHidden(true)
                    DanceTitle(challenge.title)
                    Text(challenge.prompt)
                    if let deadline = danceDate(challenge.deadline) {
                        Label(deadline.formatted(date: .long, time: .shortened), systemImage: "calendar")
                            .font(.subheadline).foregroundStyle(Palette.mint)
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        if challenge.acceptsEntries(at: context.date) {
                            PrimaryButton("Create My Entry") { app.open(.composer(challenge.id)) }
                        } else {
                            Text("Submissions Closed").font(.headline).foregroundStyle(.secondary)
                        }
                    }
                    let entries = app.data.discoverableWorks.filter { $0.challengeID == id }.sorted { $0.createdAt > $1.createdAt }
                    if let example = entries.first(where: { $0.tutorial && $0.kind == "video" }) {
                        DanceTitle("Example Routine")
                        TutorialCard(work: example)
                    }
                    DanceTitle("Entries")
                    if entries.isEmpty { CommunityEmpty(title: "No approved entries yet.") }
                    WorkGrid(works: app.ordered(entries, list: "challenge-\(id)", id: \.id))
                }.padding(16)
            } else { SharedRecovery(message: "This challenge is unavailable.") }
        }.background(Color.black).foregroundStyle(.white).refreshable { await app.refresh(reorderLists: true) }
            .toolbar(.visible, for: .navigationBar)
    }
}
