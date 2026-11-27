import Foundation

struct Dancer: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var handle: String
    var city: String?
    var bio: String
    var avatar: String?
    var cover: String?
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
struct CommunitySnapshot: Codable {
    var dancers: [Dancer] = []
    var works: [Work] = []
    var challenges: [DanceChallenge] = []
    var comments: [DanceComment] = []
    var messages: [DirectMessage] = []
    var following: [String] = []
    var followers: [String] = []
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
