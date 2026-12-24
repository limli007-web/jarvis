import Foundation

enum Topic: String, Codable, CaseIterable {
    case politics = "政治", money = "財經", society = "社會", world = "國際", tech = "科技", health = "健康", weather = "天氣災害"

    private var words: [String] {
        switch self {
        case .politics: ["總統", "立委", "立法院", "行政院", "市長", "議員", "民進黨", "國民黨", "民眾黨", "選舉", "罷免"]
        case .money: ["股", "台積電", "央行", "利率", "匯率", "通膨", "房市", "營收", "關稅", "油價", "美元"]
        case .society: ["警", "車禍", "火警", "詐騙", "法院", "檢方", "判刑", "命案", "酒駕"]
        case .world: ["美國", "中國", "日本", "俄", "烏克蘭", "以色列", "歐盟", "川普", "聯合國", "韓國"]
        case .tech: ["AI", "人工智慧", "晶片", "手機", "半導體", "太空", "機器人", "蘋果", "資安"]
        case .health: ["醫", "疫", "病", "健保", "藥", "疫苗", "癌", "流感"]
        case .weather: ["寒流", "颱風", "豪雨", "低溫", "地震", "氣象", "降雨", "高溫", "土石流"]
        }
    }

    static func classify(_ text: String) -> Topic? {
        let scored = allCases.map { topic in (topic, topic.words.filter(text.contains).count) }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return best.0
    }
}

/// 從使用紀錄統計出來的習慣。全部是看得懂的次數，不是黑盒子。
struct Habits: Codable, Equatable {
    struct Usage: Codable, Equatable {
        let action: String
        let day: String
        let hour: Int
    }

    static let actionNames = ["briefing": "播報晨報", "spending": "查本月花費", "weather": "查天氣", "schedule": "查行程"]

    var topics: [String: Int] = [:]
    /// 品項 → 付款方式 → 次數
    var pays: [String: [String: Int]] = [:]
    var usages: [Usage] = []

    mutating func opened(_ topic: Topic) { topics[topic.rawValue, default: 0] += 1 }

    mutating func paid(_ item: String, with pay: String) { pays[item, default: [:]][pay, default: 0] += 1 }

    mutating func used(_ action: String, at date: Date) {
        usages.append(Usage(action: action, day: LedgerText.day(date), hour: Calendar.current.component(.hour, from: date)))
        if usages.count > 300 { usages.removeFirst(usages.count - 300) }
    }

    /// 至少點過 5 則才開始影響排序，加分有上限，重大新聞不會被擠掉。
    var topicBoost: [Topic: Double] {
        let total = topics.values.reduce(0, +)
        guard total >= 5 else { return [:] }
        return Dictionary(uniqueKeysWithValues: Topic.allCases.compactMap { topic in
            topics[topic.rawValue].map { (topic, min(2, 3 * Double($0) / Double(total))) }
        })
    }

    /// 同一品項至少 3 次、七成以上用同一種方式，才當成習慣。
    func usualPay(for item: String) -> String? {
        guard let counts = pays[item], let best = counts.max(by: { $0.value < $1.value }) else { return nil }
        let total = counts.values.reduce(0, +)
        return total >= 3 && Double(best.value) / Double(total) >= 0.7 ? best.key : nil
    }

    /// 最近 14 天裡，至少 3 天在這個時段（前後一小時）做過、而今天還沒做的事。
    func suggestion(now: Date) -> String? {
        let hour = Calendar.current.component(.hour, from: now), today = LedgerText.day(now)
        let since = LedgerText.day(now.addingTimeInterval(-14 * 86400))
        let counts = Self.actionNames.keys.sorted().compactMap { action -> (String, Int)? in
            let mine = usages.filter { $0.action == action && $0.day >= since }
            guard !mine.contains(where: { $0.day == today }) else { return nil }
            let days = Set(mine.filter { abs($0.hour - hour) <= 1 }.map(\.day)).count
            return days >= 3 ? (action, days) : nil
        }
        return counts.max { $0.1 < $1.1 }?.0
    }

    struct Line: Identifiable, Equatable {
        enum Target: Equatable { case topics, pay(String), action(String) }
        let target: Target
        let text: String
        let basis: String
        var id: String { text }
    }

    var lines: [Line] {
        var result: [Line] = []
        let boosted = topicBoost.sorted { $0.value > $1.value }.prefix(2).map(\.key.rawValue)
        if !boosted.isEmpty {
            result.append(Line(target: .topics, text: "你常看\(boosted.joined(separator: "、"))新聞，晨報會優先挑選",
                               basis: "依你點開的 \(topics.values.reduce(0, +)) 則新聞"))
        }
        for item in pays.keys.sorted() {
            guard let pay = usualPay(for: item) else { continue }
            let label = ["cash": "現金", "card": "信用卡", "bank": "轉帳"][pay] ?? pay
            result.append(Line(target: .pay(item), text: "\(item)通常用\(label)付",
                               basis: "依你記過的 \(pays[item]!.values.reduce(0, +)) 次"))
        }
        for (action, name) in Self.actionNames.sorted(by: { $0.key < $1.key }) {
            let mine = usages.filter { $0.action == action }
            let byHour = Dictionary(grouping: mine, by: \.hour).mapValues { Set($0.map(\.day)).count }
            if let peak = byHour.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), peak.value >= 3 {
                result.append(Line(target: .action(action), text: "你常在 \(peak.key) 點左右\(name)", basis: "依 \(peak.value) 天的紀錄"))
            }
        }
        return result
    }

    mutating func forget(_ target: Line.Target) {
        switch target {
        case .topics: topics = [:]
        case .pay(let item): pays[item] = nil
        case .action(let action): usages.removeAll { $0.action == action }
        }
    }
}

enum FactSpotter {
    /// 主人說到自己的事時，先問要不要記住，不會偷偷存。
    static func fact(in text: String) -> String? {
        guard (4...60).contains(text.count), !["？", "?", "嗎", "什麼", "怎麼", "哪", "幫我", "如果"].contains(where: text.contains) else { return nil }
        let patterns = ["我(很|最|不|比較)?(喜歡|愛|討厭|吃|喝|習慣)", "我對.+過敏", "我(現在)?住", "我在.+(工作|上班|上學|讀書)",
                        "我(的)?.{0,6}生日", "我(有)?養", "我(每天|每週|平常|通常)", "我(女兒|兒子|太太|先生|老婆|老公|媽媽|爸爸).{0,6}(叫|是)"]
        return patterns.contains { !TextTools.matches($0, in: text).isEmpty } ? text : nil
    }
}
