import Foundation

struct ReminderDraft: Equatable {
    let title: String
    let date: Date

    /// 「提醒我明天下午三點半打給媽媽」「30 分鐘後提醒我關火」；沒聽到時間就回傳 nil。
    static func parse(_ raw: String, now: Date, calendar: Calendar = .current) -> ReminderDraft? {
        var text = raw
        for word in ["請提醒我", "幫我設提醒", "幫我提醒", "記得提醒我", "提醒我", "提醒"] { text = text.replacingOccurrences(of: word, with: "") }
        let number = "([0-9]+|[零一二兩三四五六七八九十]+)"
        func value(_ string: String) -> Int? { Int(string) ?? ChineseNumber.parse(string) ?? (string == "零" ? 0 : nil) }

        if let match = TextTools.matches(number + " ?個?(分鐘|小時|鐘頭)(半)?(以?後|之後)", in: text).first, let amount = value(match[1]) {
            let minutes = match[2] == "分鐘" ? amount : amount * 60 + (match[3].isEmpty ? 0 : 30)
            text = text.replacingOccurrences(of: match[0], with: "")
            return draft(text, now.addingTimeInterval(Double(minutes) * 60))
        }

        var offset: Int?
        var period = ""
        for (word, days, part) in [("大後天", 3, ""), ("後天", 2, ""), ("明天", 1, ""), ("明早", 1, "早上"), ("明晚", 1, "晚上"),
                                   ("今晚", 0, "晚上"), ("今天", 0, "")] where text.contains(word) {
            offset = days
            period = part
            text = text.replacingOccurrences(of: word, with: "")
            break
        }
        let pattern = "(凌晨|早上|上午|中午|下午|傍晚|晚上)? ?" + number + " ?[點:：] ?(半|[0-9]+|[零一二三四五六七八九十]+)? ?分?"
        guard let match = TextTools.matches(pattern, in: text).first, var hour = value(match[2]), (0...24).contains(hour) else {
            guard let offset, offset > 0 else { return nil }
            let day = calendar.date(byAdding: .day, value: offset, to: now)!
            return draft(text, calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day)!)
        }
        if !match[1].isEmpty { period = match[1] }
        let minute = match[3] == "半" ? 30 : value(match[3]) ?? 0
        guard minute < 60 else { return nil }
        if ["下午", "傍晚", "晚上"].contains(period), hour < 12 { hour += 12 }
        if period == "中午", hour < 11 { hour += 12 }
        hour %= 24
        text = text.replacingOccurrences(of: match[0], with: "")

        let day = calendar.date(byAdding: .day, value: offset ?? 0, to: now)!
        var date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        if date <= now, offset == nil {
            // 沒說上下午時，取下一個會到的時間。
            if period.isEmpty, hour < 12, let later = calendar.date(byAdding: .hour, value: 12, to: date), later > now {
                date = later
            } else {
                date = calendar.date(byAdding: .day, value: 1, to: date)!
            }
        }
        return date > now ? draft(text, date) : nil
    }

    private static func draft(_ text: String, _ date: Date) -> ReminderDraft {
        let title = text.trimmingCharacters(in: CharacterSet(charactersIn: "，,。.、：:要的時候 ").union(.whitespacesAndNewlines))
        return ReminderDraft(title: title.isEmpty ? "提醒事項" : title, date: date)
    }
}

/// 可以直接打開的 app。只開啟，不讀取裡面的內容。
struct LinkedApp {
    let names: [String]
    let url: URL

    static let all: [LinkedApp] = [
        (["LINE", "賴"], "line://"), (["Instagram", "IG"], "instagram://app"), (["Facebook", "臉書", "FB"], "fb://"),
        (["Messenger"], "fb-messenger://"), (["YouTube"], "youtube://"), (["Spotify"], "spotify://"),
        (["Google 地圖", "Google地圖", "Google Maps"], "comgooglemaps://"), (["Gmail"], "googlegmail://"),
        (["WhatsApp"], "whatsapp://"), (["Telegram"], "tg://"), (["Threads", "Thread", "脆"], "barcelona://"), (["Netflix"], "nflx://"),
        (["Waze"], "waze://"), (["地圖"], "maps://"), (["訊息", "簡訊"], "sms:"), (["郵件"], "message://"),
        (["Claude", "克勞德"], "claude://"), (["捷徑"], "shortcuts://"),
    ].map { LinkedApp(names: $0.0, url: URL(string: $0.1)!) }

    static func find(_ text: String) -> LinkedApp? {
        let lower = text.lowercased()
        return all.first { $0.names.contains { lower.contains($0.lowercased()) } }
    }
}
