import PhotosUI
import SwiftUI
import UserNotifications

struct EditMemberProfile: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.dismiss) private var dismiss
    let dancer: Dancer
    @State private var name: String
    @State private var city: String
    @State private var bio: String
    @State private var avatarItem: PhotosPickerItem?
    @State private var coverItem: PhotosPickerItem?
    @State private var avatarFile: URL?
    @State private var coverFile: URL?
    @State private var removeAvatar = false
    @State private var removeCover = false
    @State private var saving = false
    @State private var preparing = Set<String>()

    init(dancer: Dancer) {
        self.dancer = dancer
        _name = State(initialValue: dancer.name)
        _city = State(initialValue: dancer.city ?? "")
        _bio = State(initialValue: dancer.bio)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PhotosPicker(selection: $coverItem, matching: .images) {
                    RoundedRectangle(cornerRadius: 12).fill(CommunityStyle.panel).frame(height: 185)
                        .overlay { photo(coverFile, reference: removeCover ? nil : dancer.cover) }.clipped()
                        .overlay {
                            VStack(spacing: 12) {
                                CommunityIcon(name: "imageIcon", size: 40)
                                Text("Change cover photo").font(.subheadline.weight(.medium))
                            }
                            .foregroundStyle(.white).padding(12)
                            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }.accessibilityLabel("Change cover photo")
                    .overlay(alignment: .topTrailing) {
                        if coverFile != nil || (dancer.cover != nil && !removeCover) {
                            removePhotoButton("Remove cover photo") { removePhoto("cover") }
                        }
                    }
                TextField("Display name", text: $name).textContentType(.name).profileField()
                TextField("City", text: $city).textContentType(.addressCity).profileField()
                TextField("Bio", text: $bio, axis: .vertical).lineLimit(2...5).profileField()
                PhotosPicker(selection: $avatarItem, matching: .images) {
                    ZStack(alignment: .bottomTrailing) {
                        CommunityAvatar(dancer: removeAvatar ? nil : dancer, size: 92, square: true)
                            .overlay { if avatarFile != nil { photo(avatarFile, reference: nil) } }
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        CommunityIcon(name: "editIcon", size: 16).padding(4).background(Palette.mint, in: Circle())
                    }
                }.accessibilityLabel("Change profile photo")
                    .overlay(alignment: .topTrailing) {
                        if avatarFile != nil || (dancer.avatar != nil && !removeAvatar) {
                            removePhotoButton("Remove profile photo") { removePhoto("avatar") }
                        }
                    }
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(saving ? "Saving…" : "Save") { save() }
                .disabled(saving || !preparing.isEmpty).padding(16).background(.black)
        }
        .disabled(saving).communityPage("Edit Profile")
        .task(id: avatarItem) { if let avatarItem { await prepare(avatarItem, slot: "avatar") } }
        .task(id: coverItem) { if let coverItem { await prepare(coverItem, slot: "cover") } }
        .onDisappear {
            if !saving { clearFiles() }
        }
    }

    @ViewBuilder private func photo(_ file: URL?, reference: String?) -> some View {
        if let file, let image = UIImage(contentsOfFile: file.path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else if reference != nil { Artwork(reference) }
    }

    private func prepare(_ item: PhotosPickerItem, slot: String) async {
        let token = slot + UUID().uuidString
        preparing.insert(token)
        defer { preparing.remove(token) }
        do {
            let file = try await CommunityPhoto.file(for: item)
            guard !Task.isCancelled else { try? FileManager.default.removeItem(at: file); return }
            let old = slot == "avatar" ? avatarFile : coverFile
            if slot == "avatar" { avatarFile = file; removeAvatar = false }
            else { coverFile = file; removeCover = false }
            if let old { try? FileManager.default.removeItem(at: old) }
        } catch {
            if !Task.isCancelled { app.fail(CommunityMediaError.image.localizedDescription) }
        }
    }

    private func removePhotoButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CommunityIcon(name: "closeIcon", size: 24).background(.black.opacity(0.5), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }

    private func removePhoto(_ slot: String) {
        let file = slot == "avatar" ? avatarFile : coverFile
        if let file { try? FileManager.default.removeItem(at: file) }
        if slot == "avatar" { avatarFile = nil; avatarItem = nil; removeAvatar = true }
        else { coverFile = nil; coverItem = nil; removeCover = true }
    }

    private func clearFiles() {
        for file in [avatarFile, coverFile].compactMap({ $0 }) { try? FileManager.default.removeItem(at: file) }
    }

    private func save() {
        guard !saving, app.userID == dancer.id else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { app.fail("Enter a display name."); return }
        guard cleanName.unicodeScalars.count <= 48, city.unicodeScalars.count <= 80, bio.unicodeScalars.count <= 280 else {
            app.fail("Use up to 48 characters for your name, 80 for your city, and 280 for your bio.")
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                var fields = ["name": cleanName, "bio": bio, "city": city.trimmingCharacters(in: .whitespacesAndNewlines)]
                if removeAvatar { fields["avatar"] = "" }
                if removeCover { fields["cover"] = "" }
                if let avatarFile { fields["avatar"] = try await app.upload(avatarFile, kind: "avatar") }
                guard app.userID == dancer.id else { throw CommunityMediaError.accountChanged }
                if let coverFile { fields["cover"] = try await app.upload(coverFile, kind: "cover") }
                guard app.userID == dancer.id else { throw CommunityMediaError.accountChanged }
                try await app.mutate("profile", fields)
                clearFiles()
                dismiss()
            } catch { app.present(error) }
        }
    }
}

private extension View {
    func profileField() -> some View {
        padding(16).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(CommunityStyle.panel, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct CommunityLanguage: View {
    var body: some View {
        VStack {
            HStack(spacing: 14) {
                Image("britishFlag").resizable().scaledToFit().frame(width: 30, height: 22).accessibilityHidden(true)
                Text("English").foregroundStyle(Palette.lime)
                Spacer()
                Image(systemName: "checkmark").foregroundStyle(Palette.lime).accessibilityHidden(true)
            }.profileField().accessibilityElement(children: .combine)
            Spacer()
        }.padding(16).communityPage("Language")
    }
}

struct CommunitySettings: View {
    @EnvironmentObject private var app: GigiStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var reminder: CheckInReminder.Status?
    @State private var changingReminder = false
    @State private var reminderCheck = UUID()
    @State private var confirmation: AccountAction?

    private enum AccountAction: String, Identifiable {
        case logout = "Log Out", delete = "Delete Account"
        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                preferences
                VStack(spacing: 10) {
                    accountButton(.logout)
                    accountButton(.delete)
                }
                .frame(maxWidth: 228)
                .padding(.horizontal, 20)
            }
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain).communityPage("Settings")
        .task(id: phase) {
            if phase == .active { await refreshReminder() }
        }
        .alert(item: $confirmation) { action in
            if action == .delete {
                Alert(title: Text("Delete your account?"),
                      message: Text("This permanently removes your Gigi account, works, and available Coins. This action cannot be undone."),
                      primaryButton: .destructive(Text("Delete Account")) { app.deleteAccount() },
                      secondaryButton: .cancel())
            } else {
                Alert(title: Text("Log out of Gigi?"),
                      primaryButton: .default(Text("Log Out")) { app.logout() }, secondaryButton: .cancel())
            }
        }
    }

    private var preferences: some View {
        VStack(spacing: 12) {
            Button { app.open(.community(.reports)) } label: { row("Reported Items") }
            Button { app.open(.community(.members(.blocked))) } label: { row("Blocked Accounts") }
            Button { app.open(.privacy) } label: { row("Privacy Policy") }
            Button { app.open(.terms) } label: { row("Terms of Use") }
            Button { app.open(.community(.language)) } label: { row("Language", detail: "English") }
            Button { changeNotifications() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Notifications")
                        Text("Daily check-in · " + reminderTime).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(notificationLabel).foregroundStyle(.white.opacity(0.7))
                }.profileField()
            }
            .disabled(changingReminder || reminder == nil)
            .accessibilityIdentifier("settings.checkInReminder")
        }
    }

    private func accountButton(_ action: AccountAction) -> some View {
        let tint: Color = action == .delete ? Color(uiColor: .systemRed) : .white
        return Button { confirmation = action } label: {
            Text(action.rawValue).font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(tint)
                .background(tint.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
        }
    }

    private func row(_ text: String, detail: String? = nil) -> some View {
        HStack {
            Text(text)
            Spacer()
            if let detail { Text(detail).foregroundStyle(.white.opacity(0.7)) }
        }.profileField()
    }

    private var reminderTime: String {
        let time = Calendar.current.date(bySettingHour: CheckInReminder.hour, minute: 0, second: 0, of: Date()) ?? Date()
        return time.formatted(date: .omitted, time: .shortened)
    }

    private var notificationLabel: String {
        guard let reminder else { return "…" }
        if reminder.scheduled && reminder.canDeliver { return "On" }
        if reminder.authorization == .denied && !reminder.scheduled { return "Allow in Settings" }
        return "Off"
    }

    private func refreshReminder() async {
        guard let owner = app.userID else { reminder = nil; return }
        let check = UUID()
        reminderCheck = check
        let status = await CheckInReminder.shared.status(for: owner)
        if app.userID == owner && reminderCheck == check { reminder = status }
    }

    private func changeNotifications() {
        guard let owner = app.userID, let reminder, !changingReminder else { return }
        if !reminder.scheduled, reminder.authorization == .denied,
           let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            openURL(url) { opened in if !opened { app.fail("Notification settings could not be opened.") } }
            return
        }
        changingReminder = true
        Task {
            defer { changingReminder = false }
            do {
                if reminder.scheduled { await CheckInReminder.shared.disable(for: owner) }
                else { try await CheckInReminder.shared.enable(for: owner) }
            } catch { if app.userID == owner { app.present(error) } }
            await refreshReminder()
        }
    }
}

struct ReportedItemsScreen: View {
    @EnvironmentObject private var app: GigiStore
    @State private var selected: ReportedItem?

    var body: some View {
        ScrollView {
            let reports = app.data.reports ?? []
            if reports.isEmpty { CommunityEmpty(title: "No reported items") }
            LazyVStack(spacing: 12) {
                ForEach(reports) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.kind.capitalized).font(.caption).foregroundStyle(Palette.mint)
                            Text(item.title).font(.headline)
                            Text(item.reason).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { selected = item } label: {
                            Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
                        }.accessibilityLabel("Withdraw report")
                    }
                    .padding(12).background(CommunityStyle.panel, in: RoundedRectangle(cornerRadius: 10))
                    .contextMenu { Button("Withdraw Report") { selected = item } }
                }
            }.padding()
        }
        .communityPage("Reported Items")
        .fullScreenCover(item: $selected) { item in
            ReportDialog(closeLabel: "Cancel", onClose: { selected = nil }) {
                VStack(spacing: 12) {
                    Text("Withdraw this report?").font(.headline).accessibilityAddTraits(.isHeader)
                    ReportDialogButton(title: "Withdraw Report") {
                        selected = nil
                        app.perform("withdrawReport", ["id": item.target, "kind": item.kind])
                    }
                }
            }
            .presentationBackground(.clear)
        }
    }
}
