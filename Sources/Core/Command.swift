import Foundation

/// 固定指令由程式判斷，不交給模型猜，結果才可靠。
enum Command: Equatable {
    case remember(String), listMemories, briefing, weather, chat(String)

    static func parse(_ raw: String) -> Command {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["請幫我記住", "幫我記住", "請你記住", "請記住", "你要記住", "記住"] where text.hasPrefix(prefix) {
            let fact = text.dropFirst(prefix.count)
                .trimmingCharacters(in: CharacterSet(charactersIn: "，,：:。 "))
            return fact.isEmpty ? .chat(text) : .remember(fact)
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
