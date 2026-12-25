import Foundation

/// 固定指令由程式判斷，不交給模型猜，結果才可靠。
enum Command: Equatable {
    case remember(String), listMemories, briefing, weather, chat(String)
    case expense(SpokenExpense), expenseUnclear, spending, bills
    case incident(String), schedule(Int), reminder(String), openApp(String), shortcut(String), reply(String)
    case place(PlaceRequest), threads(String), verify(String)

    static func parse(_ raw: String) -> Command {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["請幫我記住", "幫我記住", "請你記住", "請記住", "你要記住", "記住"] where text.hasPrefix(prefix) {
            let fact = text.dropFirst(prefix.count)
                .trimmingCharacters(in: CharacterSet(charactersIn: "，,：:。 "))
            return fact.isEmpty ? .chat(text) : .remember(fact)
        }
        for prefix in ["請幫我記帳", "幫我記帳", "幫我記一筆", "記一筆帳", "記一筆", "記帳"] where text.hasPrefix(prefix) {
            return SpokenExpense.parse(String(text.dropFirst(prefix.count))).map(Command.expense) ?? .expenseUnclear
        }
        for prefix in ["執行捷徑", "跑捷徑"] where text.hasPrefix(prefix) {
            let name = text.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: "，,：:。「」 "))
            if !name.isEmpty { return .shortcut(name) }
        }
        for prefix in ["幫我回覆", "幫我回", "擬回覆"] where text.hasPrefix(prefix) {
            let message = text.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: "，,：:。 \n"))
            if message.count >= 2 { return .reply(message) }
        }
        for prefix in ["幫我查證", "查證"] where text.hasPrefix(prefix) {
            let post = text.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: "，,：:。 \n"))
            return .verify(post.count >= 6 ? post : "")
        }
        if text.contains("提醒我") { return .reminder(text) }
        if let place = PlaceRequest.parse(text) { return .place(place) }
        if text.hasPrefix("打開") || text.hasPrefix("開啟") { return .openApp(String(text.dropFirst(2))) }
        if ["行程", "行事曆"].contains(where: text.contains), text.count <= 16 {
            return .schedule(text.contains("後天") ? 2 : text.contains("明天") ? 1 : 0)
        }
        if let topic = ThreadsSearch.topic(in: text) { return .threads(topic) }
        if IncidentQuery.isIncident(text) { return .incident(text) }
        if ["卡費", "信用卡帳單"].contains(where: text.contains), text.count <= 20 { return .bills }
        if ["花了多少", "花多少", "本月支出", "這個月支出", "這個月開銷", "本月開銷"].contains(where: text.contains),
           !["上個月", "去年", "昨天", "今天"].contains(where: text.contains) {
            return .spending
        }
        if ["你記得什麼", "你記住了什麼", "你記得哪些", "你記住哪些"].contains(where: text.contains) { return .listMemories }
        if text.contains("晨報") { return .briefing }
        if text.contains("新聞"), ["今天", "播", "唸", "念", "報", "有什麼", "最新"].contains(where: text.contains) {
            return .briefing
        }
        if text.contains("天氣"), text.count <= 12, !["明天", "後天", "下週", "昨天"].contains(where: text.contains) {
            return .weather
        }
        return .chat(text)
    }
}

enum MemorySearch {
    /// 記憶不多時全部給模型；多了才挑相關的，避免塞爆模型一次能讀的長度。
    static func relevant(to query: String, in memories: [String], limit: Int = 10) -> [String] {
        guard memories.count > limit else { return memories }
        let target = TextTools.bigrams(query)
        let scored = memories.enumerated().map { offset, text in
            (offset: offset, text: text, score: target.intersection(TextTools.bigrams(text)).count)
        }
        return scored.sorted { ($0.score, -$0.offset) > ($1.score, -$1.offset) }.prefix(limit).map(\.text)
    }
}
