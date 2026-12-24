import Foundation
import Observation
import SwiftData

@Model
final class ExpenseEntry {
    /// 與「載具自動記帳」的手動紀錄同格式，重複貼上也只會算一次。
    @Attribute(.unique) var uid: String
    var item: String
    var amount: Int
    var pay: String
    var date: Date
    var isSynced: Bool

    init(_ spoken: SpokenExpense, now: Date = Date()) {
        uid = "man-\(Int(now.timeIntervalSince1970 * 1000))"
        item = spoken.item
        amount = spoken.amount
        pay = spoken.pay.rawValue
        date = Calendar.current.date(byAdding: .day, value: -spoken.daysAgo, to: now) ?? now
        isSynced = false
    }

    var payLabel: String {
        switch SpokenExpense.Pay(rawValue: pay) {
        case .card: "信用卡"
        case .bank: "轉帳"
        default: "現金"
        }
    }

    var payload: ExpensePayload.Item {
        .init(id: uid, d: LedgerText.day(date), a: amount, m: item, pay: pay)
    }
}

/// 記帳摘要只存在這支手機，並用系統的檔案保護加密。
@MainActor
@Observable
final class LedgerStore {
    static let shared = LedgerStore()

    private(set) var snapshot: LedgerSnapshot?

    private static var url: URL { URL.applicationSupportDirectory.appending(path: "ledger.json") }

    private init() {
        if let data = try? Data(contentsOf: Self.url) {
            snapshot = try? JSONDecoder().decode(LedgerSnapshot.self, from: data)
        }
    }

    func receive(_ text: String, store: ModelContext) throws {
        guard let new = LedgerSnapshot.parse(text) else { throw LedgerError.notLedger }
        let imported = Set(new.imported)
        for entry in try store.fetch(FetchDescriptor<ExpenseEntry>()) where imported.contains(entry.uid) {
            entry.isSynced = true
        }
        try store.save()
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(new).write(to: Self.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        snapshot = new
    }
}

enum LedgerError: LocalizedError {
    case notLedger
    var errorDescription: String? { "這不是記帳資料。請先在「載具自動記帳」按「複製給賈維斯」。" }
}
