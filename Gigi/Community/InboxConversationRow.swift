import SwiftUI

struct InboxConversation: Identifiable {
    let id: String
    let last: DirectMessage
    let unreadCount: Int
    let pinnedAt: Date?
    let markedUnread: Bool

    var isUnread: Bool { unreadCount > 0 || markedUnread }

    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        switch (lhs.pinnedAt, rhs.pinnedAt) {
        case let (left?, right?) where left != right: return left > right
        case (_?, nil): return true
        case (nil, _?): return false
        default:
            return (MessageTime.date(lhs.last.createdAt), lhs.last.id) > (MessageTime.date(rhs.last.createdAt), rhs.last.id)
        }
    }

    var preview: String {
        switch last.kind {
        case "image": return "Photo"
        case "voice": return "Voice message"
        default: return last.text
        }
    }
}

struct InboxConversationRow: View {
    @EnvironmentObject private var app: GigiStore
    let thread: InboxConversation
    let delete: () -> Void

    private var pinned: Bool { thread.pinnedAt != nil }
    private var pinTitle: String { pinned ? "Unpin" : "Pin" }
    private var readTitle: String { thread.isUnread ? "Mark Read" : "Mark Unread" }

    var body: some View {
        let dancer = app.data.dancer(thread.id)
        return HStack(spacing: 10) {
            Button { app.open(.creator(thread.id)) } label: { CommunityAvatar(dancer: dancer) }
                .accessibilityLabel("View \(dancer?.name ?? "dancer") profile")
            Button { app.open(.chat(thread.id)) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(dancer?.name ?? "Dancer").font(.headline)
                        Text(thread.preview).font(.subheadline).foregroundStyle(.gray).lineLimit(1)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(MessageTime.label(thread.last.createdAt, short: true)).font(.caption).foregroundStyle(.gray)
                        HStack(spacing: 5) {
                            if pinned {
                                Image(systemName: "pin.fill").font(.caption2).foregroundStyle(Palette.mint)
                                    .accessibilityLabel("Pinned")
                            }
                            if thread.unreadCount > 0 {
                                Text("\(thread.unreadCount)").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.orange, in: Capsule())
                            } else if thread.markedUnread {
                                Circle().fill(.orange).frame(width: 9, height: 9).accessibilityLabel("Unread")
                            }
                        }
                    }
                }.frame(minHeight: 46).contentShape(Rectangle())
            }
            .accessibilityIdentifier("messages.thread." + thread.id)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 8)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Trailing actions are declared starting at the outer edge.
            action("Delete Chat", icon: "trash", color: .pink, id: "delete", perform: delete)
            action(readTitle, icon: thread.isUnread ? "envelope.open" : "envelope.badge",
                   color: .blue, id: "read", perform: toggleRead)
            action(pinTitle, icon: pinned ? "pin.slash" : "pin", color: .teal, id: "pin", perform: togglePin)
        }
    }

    private func action(_ title: String, icon: String, color: Color, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon)
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.automatic)
        .tint(color)
        .accessibilityLabel(title)
        .accessibilityIdentifier("messages." + id + "." + thread.id)
    }

    private func togglePin() {
        app.perform("pinChat", ["id": thread.id, "enabled": String(!pinned)])
    }

    private func toggleRead() {
        if thread.isUnread {
            app.perform("read", ["id": thread.id, "through": thread.last.id])
        } else {
            app.perform("unreadChat", ["id": thread.id])
        }
    }
}
