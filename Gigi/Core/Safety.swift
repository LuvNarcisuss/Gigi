import SwiftUI

enum SafetyAction {
    case report(id: String, kind: String, reason: String)
    case block(id: String)

    static let reasons = ["Sexual Content", "Abusive Language", "Religious Discrimination", "Incorrect Content", "Gender Discrimination"]

    var operation: String {
        switch self { case .report: return "report"; case .block: return "block" }
    }

    var fields: [String: String] {
        switch self {
        case let .report(id, kind, reason): return ["id": id, "kind": kind, "reason": reason]
        case let .block(id): return ["id": id]
        }
    }

    var receipt: SafetyReceipt {
        switch self {
        case .report: return .report
        case .block: return .block
        }
    }
}

struct SafetyReceipt {
    let title: String
    let message: String
    let accessibilityID: String

    static let report = Self(title: "Report received", message: "Your report was submitted for review.",
                             accessibilityID: "report.receipt")
    static let block = Self(title: "Dancer blocked", message: "Their works and messages are now hidden.",
                            accessibilityID: "block.receipt")
}

struct SafetyReceiptDialog: View {
    var receipt: SafetyReceipt = .report
    let onAcknowledge: () -> Void

    var body: some View {
        ReportDialog(onClose: onAcknowledge) {
            VStack(spacing: 12) {
                Text(receipt.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(receipt.message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                ReportDialogButton(title: "OK", action: onAcknowledge)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(receipt.accessibilityID)
    }
}

struct ReportedItem: Codable, Identifiable {
    let target: String
    let kind: String
    let title: String
    let reason: String
    var id: String { kind + "/" + target }
}

// The navigation destination acknowledges its actual appearance before presenting a receipt.
struct SafetyReceiptAnchor: UIViewControllerRepresentable {
    let check: () -> Void

    final class Anchor: UIViewController {
        var check: (() -> Void)?
        var appeared = false
        override func loadView() { view = UIView(frame: .zero); view.isUserInteractionEnabled = false }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            appeared = true
            check?()
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            appeared = false
        }
    }

    func makeUIViewController(context: Context) -> Anchor { Anchor() }
    func updateUIViewController(_ controller: Anchor, context: Context) {
        controller.check = check
        if controller.appeared {
            DispatchQueue.main.async { [weak controller] in
                guard let controller, controller.appeared, controller.viewIfLoaded?.window != nil else { return }
                controller.check?()
            }
        }
    }
}

struct SafetyListOrder {
    private var generation = 0
    private var lists: [String: (generation: Int, ids: [String])] = [:]

    mutating func refresh() { generation += 1 }

    mutating func rows<T>(_ rows: [T], key: String, id: KeyPath<T,String>) -> [T] {
        guard generation > 0 else { return rows }
        let previous = lists[key]
        let ids = rows.map { $0[keyPath: id] }
        let byID = Dictionary(uniqueKeysWithValues: zip(ids, rows))
        let known = Set(previous?.ids ?? [])
        var order = (previous?.ids ?? []).filter { byID[$0] != nil } + ids.filter { !known.contains($0) }
        if previous?.generation != generation && order.count > 1 {
            // A single-cycle shuffle moves every surviving row, including the first visible card.
            for index in stride(from: order.count - 1, through: 1, by: -1) {
                order.swapAt(index, Int.random(in: 0..<index))
            }
        }
        lists[key] = (generation, order)
        return order.compactMap { byID[$0] }
    }
}
