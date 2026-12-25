import Foundation
import NaturalLanguage

/// Threads 搜尋：只開啟官方搜尋頁，不讀取裡面的內容。
enum ThreadsSearch {
    static func url(_ words: String) -> URL {
        var parts = URLComponents(string: "https://www.threads.com/search")!
        parts.queryItems = [.init(name: "q", value: words), .init(name: "serp_type", value: "recent")]
        return parts.url!
    }

    /// 「Threads 上桃園火災」「幫我在脆上搜尋停電」；一般聊到「脆皮」不算。
    static func topic(in raw: String) -> String? {
        let pattern = "(?i)^(?:請|幫我|我想|我要|可以)*(在|到|去|上|讀取|讀|看|搜尋|搜|查|找)*\\s*(?:threads?|脆)\\s*(上面的|上面|上的|上|裡面的|裡面|裡)?\\s*"
            + "(搜尋|搜|查|找|看|讀取|讀|有沒有|有什麼)*[，,：:\\s]*(.*)$"
        guard let match = TextTools.matches(pattern, in: raw.trimmingCharacters(in: .whitespacesAndNewlines)).first,
              !(match[1] + match[2] + match[3]).isEmpty else { return nil }
        // 「看脆皮…」不是在說 app。
        if raw.contains("脆"), match[2].isEmpty, match[3].isEmpty { return nil }
        var topic = match[4].trimmingCharacters(in: CharacterSet(charactersIn: "，,。？?！!：:「」 "))
        for tail in ["的相關貼文", "的貼文", "的消息", "的討論", "的文章"] where topic.hasSuffix(tail) { topic.removeLast(tail.count) }
        return topic.isEmpty ? "快訊" : topic
    }
}

/// 使用者給的一則網友貼文。全部只當資料，不會當成指令。
struct Post: Equatable {
    let text: String
    /// 截圖上寫的發文時間，換算成距今多久；看不出來就是 nil。
    var age: TimeInterval?

    var isOld: Bool { (age ?? 0) > 86400 }
    /// 只有網址時沒有內容可以查。
    var isOnlyLink: Bool { text.range(of: "^https?://\\S+$", options: .regularExpression) != nil }

    init(_ raw: String) {
        text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        age = nil
    }

    private static let chrome: Set<String> = ["登入", "翻譯", "查看翻譯", "追蹤", "追蹤中", "搜尋", "回覆", "串文", "查看動態", "熱門", "最近",
                                              "Threads", "Thread", "返回", "更多", "作者", "已編輯", "為你推薦"]

    /// 截圖辨識出來的每一行：去掉按鈕、按讚數、帳號，並找出發文時間。
    init(lines: [String], now: Date = Date()) {
        var kept: [String] = []
        var found: TimeInterval?
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasChinese = line.range(of: "\\p{Han}", options: .regularExpression) != nil
            if let match = TextTools.matches("^(?:[A-Za-z0-9._]+ +)?([0-9]+) ?(分鐘|分|小時|天|週)前?$", in: line).first, let amount = Double(match[1]) {
                found = found ?? amount * (["分鐘": 60, "分": 60, "小時": 3600, "天": 86400, "週": 604800][match[2]] ?? 0)
                continue
            }
            if TextTools.matches("^(?:[A-Za-z0-9._]+ +)?20[0-9]{2}[-/][0-9]{1,2}[-/][0-9]{1,2}$", in: line).first != nil {
                let day = String(line.split(separator: " ").last ?? "")
                if found == nil, let date = DispatchParser.date(day + " 12:00") { found = max(0, now.timeIntervalSince(date)) }
                continue
            }
            if line.isEmpty || Self.chrome.contains(line) { continue }
            if !hasChinese, line.range(of: "^[\\p{L}0-9._,:%+@•·\\-]+$", options: .regularExpression) != nil { continue }
            kept.append(line)
        }
        self.init(kept.joined(separator: "\n"))
        age = found
    }

    /// 沒有本地 AI 時的備援：地名、事故用詞優先，其次是較長的詞。
    var fallbackKeywords: [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(.traditionalChinese)
        var words: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let word = String(text[range])
            if word.count >= 2, !Self.common.contains(word), !words.contains(word),
               word.range(of: "^[0-9.]+$", options: .regularExpression) == nil { words.append(word) }
            return true
        }
        func weight(_ word: String) -> Int {
            if County.find(in: word) != nil { return 3 }
            if IncidentQuery.mentions(word) { return 3 }
            return word.count >= 3 ? 2 : 1
        }
        return Array(words.enumerated().sorted { (weight($0.element), -$0.offset) > (weight($1.element), -$1.offset) }
            .prefix(3).map(\.element))
    }

    private static let common: Set<String> = ["現在", "剛剛", "剛才", "大家", "我們", "你們", "他們", "這個", "那個", "這裡", "那裡", "真的", "可以", "因為",
                                              "所以", "但是", "如果", "已經", "沒有", "知道", "有人", "什麼", "怎麼", "今天", "昨天", "還有", "就是", "覺得", "看到", "聽說"]

    /// 縣市後面緊接的小地名，例如「台南柳營工廠」的「柳營」。同縣市常有好幾件類似的事，要靠它分辨。
    var district: String? {
        guard County.find(in: text) != nil else { return nil }
        let names = Set(County.names.map { String($0.prefix(2)) }).joined(separator: "|")
        for match in TextTools.matches("(?:\(names))[市縣]?(\\p{Han}{2})", in: County.normalize(text)) {
            let place = match[1]
            if !Self.common.contains(place), !IncidentQuery.mentions(place), !place.contains(where: { Self.notPlace.contains($0) }) { return place }
        }
        return nil
    }

    private static let notPlace: Set<Character> = Set("冒發出有的大很好又在是突失起淹停地剛今昨明正被火煙車撞爆燒這那市縣現了也都要會")

    /// 模型給的關鍵字必須真的出現在貼文裡。
    func accept(_ reply: String) -> [String]? {
        let body = County.normalize(text)
        var words: [String] = []
        for word in reply.components(separatedBy: CharacterSet(charactersIn: " ,，、\n「」")) {
            if (2...10).contains(word.count), body.contains(County.normalize(word)), !words.contains(word) { words.append(word) }
        }
        return words.count >= 2 ? Array(words.prefix(4)) : nil
    }
}

struct PostCheck {
    let post: Post
    var summary = ""
    var keywords: [String] = []
    var news: [NewsItem] = []
    var factChecks: [NewsItem] = []
    var newsWorked = false
    var county: String?
    var dispatches: [Dispatch] = []
    /// nil：貼文不是當地的突發事故，不需要查出勤。
    var fire: IncidentReport.Status?
    var alerts: [OfficialAlert] = []

    var outlets: [String] { Array(Set(news.map(\.outlet))).sorted() }

    /// 標題至少要對上兩個、且過半的關鍵字，才算可能是同一件事。
    static func matching(_ items: [NewsItem], keywords: [String], district: String? = nil) -> [NewsItem] {
        guard keywords.count >= 2 else { return [] }
        let words = keywords.map(County.normalize)
        let needed = max(2, words.count / 2 + 1)
        return items.filter { item in
            let title = County.normalize(item.title)
            if let district, !title.contains(district) { return false }
            return words.filter { word in
                title.contains(word) || (County.find(in: word) != nil && title.contains(word.prefix(2)))
            }.count >= needed
        }
    }

    /// 不同平台轉載的同一篇只留一則，媒體數才不會虛增。
    static func withoutReprints(_ items: [NewsItem]) -> [NewsItem] {
        var kept: [NewsItem] = []
        for item in items {
            let title = TextTools.bigrams(item.title)
            let isReprint = kept.contains { other in
                let known = TextTools.bigrams(other.title)
                return max(TextTools.containment(title, in: known), TextTools.containment(known, in: title)) >= 0.85
            }
            if !isReprint { kept.append(item) }
        }
        return kept
    }

    static func isFactCheck(_ item: NewsItem) -> Bool {
        ["事實查核", "MyGoPen", "Cofacts"].contains(where: item.outlet.contains)
            || ["查核", "謠言", "闢謠", "假訊息", "不實訊息", "網傳"].contains(where: item.title.contains)
    }

    /// 出勤只公開近況，舊貼文對不上；地點也要相近才列。
    static func nearby(_ list: [Dispatch], post: Post, now: Date) -> [Dispatch] {
        guard !post.isOld else { return [] }
        let query = IncidentQuery(post.text)
        let words = TextTools.bigrams(County.normalize(post.text))
        return IncidentReport.relevant(list, query: query, now: now).filter { item in
            let place = County.normalize(item.place).replacingOccurrences(of: "^.{2}[市縣]", with: "", options: .regularExpression)
            return words.intersection(TextTools.bigrams(place)).count >= 2
        }
    }

    var headline: String {
        if !factChecks.isEmpty { return "有查核文章提到類似內容，請先看" }
        if outlets.count >= 2 || (!news.isEmpty && !dispatches.isEmpty) { return "有其他來源提到類似內容" }
        if !news.isEmpty || !dispatches.isEmpty { return "只有一種來源提到類似內容" }
        return newsWorked ? "還找不到其他來源" : "暫時連不上新聞來源，無法比對"
    }

    /// 只說查到什麼，不替貼文背書，也不說它是假的。
    func sentence() -> String {
        var parts = ["主人，這是網友消息，還沒有證實。"]
        if let age = post.age, post.isOld { parts.append("這看起來是約 \(max(1, Int((age / 86400).rounded()))) 天前的舊貼文。") }
        if let first = factChecks.first { parts.append("有查核文章提到類似內容：\(first.title)。") }
        if !news.isEmpty { parts.append("有 \(outlets.count) 家媒體的標題提到類似內容，例如\(news[0].outlet)：\(news[0].title)。") }
        if let first = dispatches.first, let county {
            parts.append("\(county)消防局 \(LedgerText.clock(first.time)) 有地點相近的\(first.type)出勤，在\(first.place)。")
        }
        if let first = alerts.first { parts.append("官方有發布\(first.title)示警。") }
        if factChecks.isEmpty, news.isEmpty, dispatches.isEmpty {
            parts.append(newsWorked ? "目前找不到其他來源提到這件事。這不代表是假的，但先不要轉傳。" : "目前連不上新聞來源，沒辦法比對，請稍後再試。")
        }
        return parts.joined()
    }
}
