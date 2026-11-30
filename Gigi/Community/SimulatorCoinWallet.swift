#if DEBUG && targetEnvironment(simulator)
import CryptoKit
import Foundation
import Security
import StoreKit

/// Gigi's local StoreKit session. Nothing in this ledger is submitted to a hosted wallet.
enum SimulatorCoinWallet {
    static var enabled: Bool { ProcessInfo.processInfo.environment["GIGI_STOREKIT_TEST"] == "1" }

    // A test callback cannot settle an Apple-backed checkout for the same member.
    static func paymentToken(for owner: String) -> String {
        var bytes = Array(SHA256.hash(data: Data(("app.gigi.dance.storekit-test/" + owner).utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        return [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map {
            String(hex.dropFirst($0.lowerBound).prefix($0.count))
        }.joined(separator: "-")
    }

    private static func file(for owner: String) throws -> URL {
        guard let member = UUID(uuidString: owner) else { throw ServiceProblem("Sign in to use Wallet.") }
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
            .appendingPathComponent("StoreKitTestWallets", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(member.uuidString + ".json")
    }

    static func entries(for owner: String) throws -> [WalletEntry] {
        let url = try file(for: owner)
        do {
            let rows = try JSONDecoder().decode([WalletEntry].self, from: Data(contentsOf: url))
            return try validate(rows).entries
        }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return [] }
    }

    static func balance(_ entries: [WalletEntry]) throws -> Int {
        try validate(entries).balance
    }

    private static func validate(_ entries: [WalletEntry]) throws -> (entries: [WalletEntry], balance: Int) {
        var quantities: [String: Int] = [:]
        var unique: [WalletEntry] = []
        var balance = 0
        for entry in entries {
            guard entry.coins > 0 else { throw ServiceProblem("The test wallet could not be read.") }
            if let previous = quantities[entry.id] {
                guard previous == entry.coins else { throw ServiceProblem("The test purchase needs review.") }
                continue
            }
            let (sum, overflow) = balance.addingReportingOverflow(entry.coins)
            guard !overflow else { throw ServiceProblem("The test wallet could not be read.") }
            balance = sum
            quantities[entry.id] = entry.coins
            unique.append(entry)
        }
        return (unique, balance)
    }

    // The queue on the main actor serializes the read, duplicate check and atomic replacement.
    @MainActor static func credit(_ pack: CoinPack, owner: String, transaction: String) throws -> Bool {
        guard let url = Bundle.main.appStoreReceiptURL, let data = try? Data(contentsOf: url),
              XcodeCoinReceipt.verifies(data, transaction: transaction, product: pack.productID) else {
            throw ServiceProblem("The local StoreKit receipt is unavailable.")
        }
        return try record(pack, owner: owner, transaction: transaction)
    }

    // Only Xcode recovery reads signed transaction metadata. The payment queue owns checkout and finishing.
    static func matches(_ signed: StoreKit.Transaction, owner: String, pack: CoinPack) -> Bool {
        signed.environment == .xcode && signed.appBundleID == Bundle.main.bundleIdentifier &&
            signed.appAccountToken?.uuidString.lowercased() == paymentToken(for: owner) &&
            signed.productType == .consumable && signed.productID == pack.productID &&
            signed.purchasedQuantity == 1 && signed.ownershipType == .purchased && signed.revocationDate == nil
    }

    @MainActor static func recover(_ signed: StoreKit.Transaction, owner: String, pack: CoinPack) throws -> Bool {
        guard matches(signed, owner: owner, pack: pack) else { throw ServiceProblem("The local purchase could not be verified.") }
        return try record(pack, owner: owner, transaction: String(signed.id))
    }

    @MainActor private static func record(_ pack: CoinPack, owner: String, transaction: String) throws -> Bool {
        var rows = try entries(for: owner)
        if let previous = rows.first(where: { $0.id == transaction }) {
            guard previous.coins == pack.quantity else { throw ServiceProblem("The test purchase needs review.") }
            return false
        }
        rows.insert(WalletEntry(id: transaction, operation: "purchase", coins: pack.quantity,
                                date: Date().ISO8601Format()), at: 0)
        _ = try balance(rows)
        try JSONEncoder().encode(rows).write(to: file(for: owner), options: .atomic)
        return true
    }
}

/// Validates the single-signer PKCS #7 format generated by StoreKit Testing in Xcode.
private enum XcodeCoinReceipt {
    // SHA-256 of Xcode's StoreKitTestCertificate.cer.
    private static let certificateHash = "ff0ba36e721d2db741d2aa11e6112ef78bf7131b46c7f035b00891d045c864fe"

    static func verifies(_ data: Data, transaction: String, product: String) -> Bool {
        guard !data.isEmpty, data.count <= 8_388_608,
              let envelope = Field.single(in: Array(data)[...], tag: 0x30)?.children,
              envelope.count == 2, envelope[1].tag == 0xa0,
              let signed = Field.single(in: envelope[1].bytes, tag: 0x30)?.children,
              signed.count == 5, signed[3].tag == 0xa0,
              let certificate = Field.single(in: signed[3].bytes, tag: 0x30),
              SHA256.hash(data: Data(certificate.encoded)).map({ String(format: "%02x", $0) }).joined() == certificateHash,
              let cert = SecCertificateCreateWithData(nil, Data(certificate.encoded) as CFData),
              let key = SecCertificateCopyKey(cert),
              let encapsulated = signed[2].children, encapsulated.count == 2, encapsulated[1].tag == 0xa0,
              let octets = encapsulated[1].children, octets.count == 1, let payload = octets[0].octets(),
              signed[4].tag == 0x31, let signer = Field.single(in: signed[4].bytes, tag: 0x30)?.children,
              signer.count == 5, signer[4].tag == 4,
              SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256,
                                    Data(payload) as CFData, Data(signer[4].bytes) as CFData, nil),
              let receipt = Field.single(in: payload, tag: 0x31)?.attributes,
              receipt[0]?.first?.text == "Xcode", receipt[2]?.first?.text == Bundle.main.bundleIdentifier
        else { return false }
        return receipt[17, default: []].contains { item in
            guard let purchase = Field.single(in: item.bytes, tag: 0x31)?.attributes else { return false }
            return purchase[1703]?.first?.text == transaction && purchase[1702]?.first?.text == product &&
                purchase[1701]?.first.flatMap { Field.single(in: $0.bytes, tag: 2)?.integer } == 1 && purchase[1712] == nil
        }
    }

    private struct Field {
        let tag: UInt8
        let bytes: ArraySlice<UInt8>
        let encoded: ArraySlice<UInt8>

        var children: [Field]? {
            var fields = [Field]()
            var cursor = bytes.startIndex
            while cursor < bytes.endIndex {
                guard fields.count < 65_536, let next = Self.read(bytes, at: &cursor) else { return nil }
                fields.append(next)
            }
            return fields
        }

        static func single(in bytes: ArraySlice<UInt8>, tag: UInt8) -> Field? {
            var cursor = bytes.startIndex
            guard let field = read(bytes, at: &cursor), cursor == bytes.endIndex, field.tag == tag else { return nil }
            return field
        }

        // An outer BER field can have indefinite length. Receipt attributes use DER.
        static func read(_ input: ArraySlice<UInt8>, at cursor: inout Int, depth: Int = 0) -> Field? {
            guard depth < 20, input.endIndex - cursor >= 2 else { return nil }
            let start = cursor
            let tag = input[cursor], size = input[cursor + 1]
            cursor += 2
            if size == 0x80 {
                guard tag & 0x20 != 0 else { return nil }
                let begin = cursor
                while input.endIndex - cursor >= 2 {
                    if input[cursor] == 0 && input[cursor + 1] == 0 {
                        let bytes = input[begin..<cursor]
                        cursor += 2
                        return Field(tag: tag, bytes: bytes, encoded: input[start..<cursor])
                    }
                    guard read(input, at: &cursor, depth: depth + 1) != nil else { return nil }
                }
                return nil
            }
            var length = Int(size)
            if size >= 128 {
                let width = Int(size & 127)
                guard (1...4).contains(width), input.endIndex - cursor >= width else { return nil }
                length = 0
                for _ in 0..<width { length = length * 256 + Int(input[cursor]); cursor += 1 }
            }
            guard input.endIndex - cursor >= length else { return nil }
            let bytes = input[cursor..<(cursor + length)]
            cursor += length
            return Field(tag: tag, bytes: bytes, encoded: input[start..<cursor])
        }

        var integer: Int? {
            guard tag == 2, (1...4).contains(bytes.count) else { return nil }
            return bytes.reduce(0) { $0 * 256 + Int($1) }
        }

        var text: String? {
            Self.single(in: bytes, tag: 0x0c).flatMap { String(bytes: $0.bytes, encoding: .utf8) }
        }

        var attributes: [Int: [Field]]? {
            guard tag == 0x31, let fields = children else { return nil }
            var result: [Int: [Field]] = [:]
            for field in fields {
                guard field.tag == 0x30, let parts = field.children, parts.count == 3,
                      let type = parts[0].integer, parts[1].integer != nil, parts[2].tag == 4 else { return nil }
                result[type, default: []].append(parts[2])
            }
            return result
        }

        func octets(depth: Int = 0) -> ArraySlice<UInt8>? {
            if tag == 4 { return bytes }
            guard depth < 12, tag == 0x24, let segments = children else { return nil }
            var combined = [UInt8]()
            for segment in segments {
                guard let part = segment.octets(depth: depth + 1) else { return nil }
                combined.append(contentsOf: part)
            }
            return combined[...]
        }
    }
}
#endif
