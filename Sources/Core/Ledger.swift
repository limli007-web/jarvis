import Foundation

/// 從「載具自動記帳」複製過來的本月摘要。
struct LedgerSnapshot: Codable, Equatable {
    struct Bill: Codable, Equatable {
        let bank: String
        let due: String?
        let left: Double?
    }

    let kind: String
    let v: Int
    let at: Double
    let month: String
    let out: Double
    let inc: Double
    let cash: Double
    let card: Double
    let bank: Double
    let pend: Double
    let cats: [String: Double]
    let bills: [Bill]
    /// 記帳那邊已經收到的口述紀錄。
    let imported: [String]

    var updatedAt: Date { Date(timeIntervalSince1970: at / 1000) }

    static func parse(_ text: String) -> LedgerSnapshot? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let snapshot = try? JSONDecoder().decode(LedgerSnapshot.self, from: Data(text[start...end].utf8)),
              snapshot.kind == "ledger", snapshot.v == 1 else { return nil }
        return snapshot
    }

    func isCurrent(_ now: Date) -> Bool { month == LedgerText.day(now).prefix(7) }

    func spendingSentence(now: Date, waiting: [Double]) -> String {
        guard isCurrent(now) else { return "主人，記帳資料還是 \(month.suffix(2)) 月的，請先重新同步。" }
        var text = "本月到\(LedgerText.spokenDay(updatedAt))為止，支出 \(LedgerText.money(out)) 元"
        if let top = cats.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), top.value > 0 {
            text += "，最多的是\(top.key)，\(LedgerText.money(top.value)) 元"
        }
        text += "。"
        if !waiting.isEmpty {
            text += "另外有 \(waiting.count) 筆、共 \(LedgerText.money(waiting.reduce(0, +))) 元還沒同步過去。"
        }
        return text
    }

    func billSentence() -> String {
        let open = bills.filter { $0.left != 0 }
        guard !open.isEmpty else { return "目前沒有待繳的信用卡費。" }
        return open.map { bill in
            let amount = bill.left.map { "還要繳 \(LedgerText.money($0)) 元" } ?? "金額還沒填"
            let due = bill.due.flatMap(LedgerText.date).map { "，\(LedgerText.spokenDay($0))截止" } ?? ""
            return "\(bill.bank)卡費\(amount)\(due)"
        }.joined(separator: "；") + "。"
    }

    /// 晨報用：三天內到期才提醒，而且不唸金額，避免旁人聽到。
    func dueSoonSentence(now: Date) -> String? {
        let today = Calendar.current.startOfDay(for: now)
        let soon = bills.filter { bill in
            guard bill.left != 0, let due = bill.due.flatMap(LedgerText.date) else { return false }
            let days = Calendar.current.dateComponents([.day], from: today, to: due).day ?? -1
            return (0...3).contains(days)
        }
        guard !soon.isEmpty else { return nil }
        return "提醒主人，" + soon.map { "\($0.bank)卡費\(LedgerText.spokenDay(LedgerText.date($0.due!)!))截止" }
            .joined(separator: "，") + "。"
    }
}

enum LedgerText {
    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    static func day(_ date: Date) -> String { formatter("yyyy-MM-dd").string(from: date) }
    static func clock(_ date: Date) -> String { formatter("HH:mm").string(from: date) }
    static func date(_ day: String) -> Date? { formatter("yyyy-MM-dd").date(from: day) }
    static func spokenDay(_ date: Date) -> String { formatter("M月d日").string(from: date) }
    static func money(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number.locale(Locale(identifier: "en_US")))
    }
}

/// 口述的一筆支出，例如「記帳，午餐 120 元，刷卡」。
struct SpokenExpense: Equatable {
    enum Pay: String { case cash, card, bank }

    var item: String
    var amount: Int
    var pay: Pay
    var daysAgo: Int
    /// 主人有沒有明講付款方式；沒講才套用習慣。
    var saidPay = false

    static func parse(_ raw: String) -> SpokenExpense? {
        var text = raw.replacingOccurrences(of: "(?<=[0-9]),(?=[0-9]{3})", with: "", options: .regularExpression)
        var pay = Pay.cash
        var saidPay = false
        for (word, kind) in [("信用卡", Pay.card), ("刷卡", .card), ("轉帳", .bank), ("帳戶扣款", .bank),
                             ("付現金", .cash), ("付現", .cash), ("現金", .cash)] where text.contains(word) {
            pay = kind
            saidPay = true
            text = text.replacingOccurrences(of: word, with: "")
        }
        var daysAgo = 0
        for (word, days) in [("前天", 2), ("昨天", 1), ("今天", 0)] where text.contains(word) {
            daysAgo = days
            text = text.replacingOccurrences(of: word, with: "")
        }
        // 取最後一個數字當金額，所以「買 3 杯咖啡 180 元」會是 180。
        guard let range = text.range(of: "[0-9]+(?!.*[0-9])", options: .regularExpression)
                ?? text.range(of: "[零一二兩三四五六七八九十百千萬]+(?=(元|塊|圓|$|[，。 ]))", options: .regularExpression),
              let amount = Int(text[range]) ?? ChineseNumber.parse(String(text[range])),
              (1...1_000_000).contains(amount) else { return nil }
        text.removeSubrange(range)
        for word in ["新台幣", "塊錢", "元", "塊", "圓", "花了", "用了", "花", "共"] {
            text = text.replacingOccurrences(of: word, with: "")
        }
        let item = text.trimmingCharacters(in: CharacterSet(charactersIn: "，,。.、：: ").union(.whitespacesAndNewlines))
        return SpokenExpense(item: item.isEmpty ? "口述支出" : String(item.prefix(40)), amount: amount,
                             pay: pay, daysAgo: daysAgo, saidPay: saidPay)
    }
}

enum ChineseNumber {
    /// 「一百二十」「兩千五」「三萬」；看不懂就回傳 nil。
    static func parse(_ text: String) -> Int? {
        let digits: [Character: Int] = ["零": 0, "一": 1, "二": 2, "兩": 2, "三": 3, "四": 4, "五": 5,
                                        "六": 6, "七": 7, "八": 8, "九": 9]
        let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000]
        var total = 0, section = 0, digit = 0, lastUnit = 1, sawZero = false
        for char in text {
            if let value = digits[char] {
                if value == 0 { sawZero = true }
                digit = value
            } else if let unit = units[char] {
                section += (digit == 0 ? 1 : digit) * unit
                digit = 0
                lastUnit = unit
                sawZero = false
            } else if char == "萬" {
                total += (section + digit) * 10000
                section = 0
                digit = 0
                lastUnit = 10000
                sawZero = false
            } else {
                return nil
            }
        }
        // 「兩千五」是 2500，「兩千零五」是 2005。
        let tail = digit > 0 && lastUnit >= 100 && !sawZero ? digit * lastUnit / 10 : digit
        let value = total + section + tail
        return value > 0 ? value : nil
    }
}

/// 傳給「載具自動記帳」的格式，欄位名稱與網頁那邊一致。
struct ExpensePayload: Codable {
    struct Item: Codable {
        let id: String
        let d: String
        let a: Int
        let m: String
        let pay: String
    }

    var kind = "jarvis-expenses"
    var v = 1
    let items: [Item]

    func text() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return nil }
        return "賈維斯記帳 " + String(decoding: data, as: UTF8.self)
    }
}
