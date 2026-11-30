import Foundation

struct Dancer: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var handle: String
    var city: String?
    var bio: String
    var avatar: String?
    var cover: String?
    var messageEligible: Bool?

    var isStudioPublisher: Bool { id == "41000000-0000-4000-8000-000000000001" }
    var canMessage: Bool { messageEligible ?? !isStudioPublisher }

    func matchesSearch(_ term: String) -> Bool {
        let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.hasPrefix("@") {
            let username = String(query.dropFirst())
            return !username.isEmpty && handle.localizedCaseInsensitiveContains(username)
        }
        return query.isEmpty || name.localizedCaseInsensitiveContains(query) || handle.localizedCaseInsensitiveContains(query)
    }

    var portrait: String? {
        guard let avatar else { return nil }
        switch avatar {
        case "asset:studioAvatar", "studioAvatar":
            return isStudioPublisher ? "asset:studioAvatar" : nil
        default:
            guard let scheme = URL(string: avatar)?.scheme,
                  ["storage", "https", "file"].contains(scheme) else { return nil }
            return avatar
        }
    }

    var profileCover: String? { cover ?? (isStudioPublisher ? "asset:studioProfileCover" : portrait) }
}
struct Work: Identifiable, Codable, Hashable {
    let id: String
    var authorID: String
    var caption: String
    var style: String
    var kind: String
    var cover: String?
    var media: String?
    var duration: Double
    var challengeID: String?
    var tutorial: Bool
    var status: String
    var createdAt: String
    var likes: Int
    var saves: Int
    var views: Int
    var reason: String?
    var recentEngagement: Int? = nil
}
struct DanceChallenge: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var prompt: String
    var cover: String?
    var deadline: String?
}
struct DanceComment: Identifiable, Codable, Hashable {
    let id: String
    var workID: String
    var authorID: String
    var text: String
    var createdAt: String
    var parentID: String? = nil

    /// Keeps each discussion together while maintaining chronological order within its replies.
    static func inThreadOrder(_ chronological: [DanceComment]) -> [DanceComment] {
        let byID = Dictionary(uniqueKeysWithValues: chronological.map { ($0.id, $0) })
        var roots: [String: String] = [:]
        var replies: [String: [DanceComment]] = [:]
        var topLevel: [DanceComment] = []
        for comment in chronological {
            var cursor = comment
            var path: [String] = []
            var visited: Set<String> = []
            while roots[cursor.id] == nil, let parentID = cursor.parentID,
                  let parent = byID[parentID], visited.insert(cursor.id).inserted {
                path.append(cursor.id)
                cursor = parent
            }
            let root = roots[cursor.id] ?? cursor.id
            roots[cursor.id] = root
            for id in path { roots[id] = root }
            if comment.id == root { topLevel.append(comment) }
            else { replies[root, default: []].append(comment) }
        }
        return topLevel.flatMap { [$0] + (replies[$0.id] ?? []) }
    }
}
struct DirectMessage: Identifiable, Codable, Hashable {
    let id: String
    var senderID: String
    var recipientID: String
    var kind: String
    var text: String
    var media: String?
    var createdAt: String
    var read: Bool
}
struct ThreadPreference: Codable {
    let peerID: String
    let pinnedAt: String?
    let markedUnread: Bool
}
struct CommunitySnapshot: Codable {
    var dancers: [Dancer] = []
    var works: [Work] = []
    var challenges: [DanceChallenge] = []
    var comments: [DanceComment] = []
    var messages: [DirectMessage] = []
    var threadPreferences: [ThreadPreference]?
    var following: [String] = []
    var followers: [String] = []
    var reports: [ReportedItem]?
    var blocked: [String] = []
    var liked: [String] = []
    var saved: [String] = []
    var giftReceipts: [GiftReceipt]?
    var balance = 0
    var checkInCount = 0
    var lastCheckIn: String?
    var postingUnlocked = false
}

struct GiftReceipt: Identifiable, Codable, Hashable {
    let id: String
    let workID: String
    let senderID: String
    let gift: Int
    let quantity: Int
}
