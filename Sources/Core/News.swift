import Foundation

enum Region: String, Codable, Sendable { case domestic = "國內", world = "國際" }

struct Feed: Sendable {
    let outlet: String
    let region: Region
    let url: URL

    static let all: [Feed] = {
        func feeds(_ outlet: String, _ base: String, _ paths: [(String, Region)]) -> [Feed] {
            paths.map { Feed(outlet: outlet, region: $0.1, url: URL(string: base + $0.0)!) }
        }
        return feeds("中央社", "https://feeds.feedburner.com/rsscna/", [
            ("politics", .domestic), ("social", .domestic), ("lifehealth", .domestic),
            ("finance", .domestic), ("intworld", .world),
        ]) + feeds("自由時報", "https://news.ltn.com.tw/rss/", [
            ("politics.xml", .domestic), ("society.xml", .domestic),
            ("business.xml", .domestic), ("world.xml", .world),
        ]) + feeds("BBC 中文", "https://feeds.bbci.co.uk/zhongwen/trad/", [("rss.xml", .world)])
    }()

    static let trendingOutlet = "Google 新聞"

    /// 熱門排行：每則附有各家媒體的相關報導，可看出哪些事比較重大。
    static func trending(_ region: Region) -> Feed {
        let topic = region == .domestic ? "NATION" : "WORLD"
        return Feed(outlet: trendingOutlet, region: region, url: URL(
            string: "https://news.google.com/rss/headlines/section/topic/\(topic)?hl=zh-TW&gl=TW&ceid=TW:zh-Hant")!)
    }
}

struct NewsItem: Sendable, Equatable {
    var title: String
    var body: String
    var link: URL
    var date: Date
    var outlet: String
    var region: Region
    /// 在熱門排行中的名次（0 起算）；一般媒體來源為 nil。
    var trendRank: Int?
    /// 熱門排行列出的其他報導媒體。
    var alsoReportedBy: Set<String> = []
    /// 其他媒體對同一件事下的標題；只用來找出同一件事的報導，不當成摘要依據。
    var relatedHeadlines: [String] = []

    /// 摘要唯一能依據的文字。
    var sourceText: String {
        body.isEmpty ? title : title + "\n" + body
    }

    var isTruncated: Bool { body.hasSuffix("…") || body.hasSuffix("...") }
}

struct RankedNews: Sendable {
    let item: NewsItem
    let outlets: [String]
}

final class RSSParser: NSObject, XMLParserDelegate {
    private let feed: Feed
    private var items: [NewsItem] = []
    private var fields: [String: String] = [:]
    private var element = ""
    private var insideItem = false

    private init(feed: Feed) { self.feed = feed }

    static func parse(_ data: Data, feed: Feed) -> [NewsItem] {
        let delegate = RSSParser(feed: feed)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    static func date(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        if name == "item" { insideItem = true; fields = [:] }
        element = name
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideItem { fields[element, default: ""] += string }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        if insideItem { fields[element, default: ""] += String(decoding: block, as: UTF8.self) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        element = ""
        guard name == "item" else { return }
        insideItem = false
        func field(_ key: String) -> String {
            (fields[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let title = TextTools.stripHTML(field("title"))
        // 只接受 https，避免新聞來源塞入會開啟其他 app 的連結。
        guard !title.isEmpty, let link = URL(string: field("link")), link.scheme == "https",
              let date = Self.date(field("pubDate")) else { return }
        if feed.outlet == Feed.trendingOutlet {
            items.append(trendingItem(title: title, link: link, date: date, related: field("description")))
            return
        }
        let body = TextTools.stripHTML(field("description"))
            .replacingOccurrences(of: "^（中央社[^）]*）\\s*", with: "", options: .regularExpression)
        items.append(NewsItem(title: title, body: body, link: link, date: date,
                              outlet: feed.outlet, region: feed.region))
    }

    /// 標題格式是「標題 - 媒體」；說明欄是相關報導清單，媒體名放在 <font> 裡。
    private func trendingItem(title: String, link: URL, date: Date, related: String) -> NewsItem {
        var headline = title
        var outlet = feed.outlet
        if let dash = title.range(of: " - ", options: .backwards) {
            headline = String(title[..<dash.lowerBound])
            outlet = String(title[dash.upperBound...])
        }
        func contents(of tag: String) -> [String] {
            let regex = try! NSRegularExpression(pattern: "<\(tag)[^>]*>([^<]+)</\(tag)>")
            return regex.matches(in: related, range: NSRange(related.startIndex..., in: related))
                .compactMap { Range($0.range(at: 1), in: related).map { TextTools.stripHTML(String(related[$0])) } }
        }
        return NewsItem(title: headline, body: "", link: link, date: date, outlet: outlet, region: feed.region,
                        trendRank: items.count, alsoReportedBy: Set(contents(of: "font")),
                        relatedHeadlines: Array(contents(of: "a").filter { $0 != headline }.prefix(5)))
    }
}

/// 規則固定，同樣的輸入一定得到同樣的排序：熱門名次、報導媒體數、新舊，加上主人常看的主題。
enum NewsRanker {
    static let threshold = 0.45

    private struct Entry {
        let item: NewsItem
        let title: Set<String>
        let full: Set<String>
        /// 熱門排行列出的其他標題。太短的標題容易誤中，不拿來比對。
        let aliases: [Set<String>]
    }

    private static let minimumAliasSize = 8

    static func pick(_ items: [NewsItem], now: Date, boost: [Topic: Double] = [:],
                     domestic: Int = 3, world: Int = 2) -> [RankedNews] {
        let clusters = clusters(items.filter { usable($0, now: now) })
        let scored = clusters.map { (cluster: $0, score: score($0, now: now) + interest($0, boost)) }
            .sorted { $0.score > $1.score }

        func top(_ region: Region, _ count: Int) -> [RankedNews] {
            scored.filter { $0.cluster[0].region == region }.prefix(count).map { entry in
                let lead = representative(entry.cluster)
                let others = outlets(entry.cluster).subtracting([lead.outlet]).sorted()
                return RankedNews(item: lead, outlets: [lead.outlet] + others)
            }
        }
        return top(.domestic, domestic) + top(.world, world)
    }

    /// 熱門排行先當群組的種子，其他媒體的報導再併進去。
    private static func clusters(_ items: [NewsItem]) -> [[NewsItem]] {
        let ordered = items.sorted {
            ($0.trendRank ?? .max, $1.date) < ($1.trendRank ?? .max, $0.date)
        }
        var groups: [[Entry]] = []
        for item in ordered {
            let entry = Entry(item: item, title: TextTools.bigrams(item.title),
                              full: TextTools.bigrams(item.title + " " + item.body),
                              aliases: item.relatedHeadlines.map(TextTools.bigrams)
                                  .filter { $0.count >= minimumAliasSize })
            if let index = bestMatch(entry, in: groups) {
                groups[index].append(entry)
            } else {
                groups.append([entry])
            }
        }
        return groups.map { $0.map(\.item) }
    }

    private static func usable(_ item: NewsItem, now: Date) -> Bool {
        let age = now.timeIntervalSince(item.date)
        guard age > -3600 && age < 86400,
              !["開獎", "中獎號碼", "頭獎"].contains(where: item.title.contains) else { return false }
        if item.trendRank != nil { return true }
        return item.body.count >= 20 && !["訂閱", "更多內容", "請見影片"].contains(where: item.body.contains)
    }

    /// 併入最像的那一群，同分時取排在前面的。
    private static func bestMatch(_ entry: Entry, in groups: [[Entry]]) -> Int? {
        var best: (index: Int, score: Double)?
        for (index, group) in groups.enumerated() {
            let score = similarity(entry, group[0])
            if score >= threshold && score > (best?.score ?? 0) { best = (index, score) }
        }
        return best?.index
    }

    private static func similarity(_ a: Entry, _ b: Entry) -> Double {
        guard a.item.region == b.item.region else { return 0 }
        func overlap(_ title: Set<String>, _ full: Set<String>, _ other: Entry) -> Double {
            max(TextTools.containment(title, in: other.full), TextTools.containment(other.title, in: full))
        }
        let direct = overlap(a.title, a.full, b)
        // 各家標題用字不同，所以熱門新聞也用它的其他標題去找有內文的報導；兩則熱門新聞之間不這樣比。
        guard (a.item.trendRank == nil) != (b.item.trendRank == nil) else { return direct }
        let (trend, article) = a.item.trendRank == nil ? (b, a) : (a, b)
        return trend.aliases.reduce(direct) { max($0, overlap($1, $1, article)) }
    }

    private static func outlets(_ cluster: [NewsItem]) -> Set<String> {
        cluster.reduce(into: []) { $0.formUnion($1.alsoReportedBy.union([$1.outlet])) }
    }

    private static func score(_ cluster: [NewsItem], now: Date) -> Double {
        let coverage = Double(min(outlets(cluster).count - 1, 5)) * 1.5
        let trend = cluster.compactMap(\.trendRank).min().map { max(0, 8 - Double($0) * 0.3) } ?? 0
        let newest = cluster.map(\.date).max() ?? now
        return coverage + trend + max(0, 1 - now.timeIntervalSince(newest) / 86400)
    }

    /// 依主人常看的主題小幅加分。
    private static func interest(_ cluster: [NewsItem], _ boost: [Topic: Double]) -> Double {
        guard !boost.isEmpty, let topic = Topic.classify(cluster.map(\.title).joined()) else { return 0 }
        return boost[topic] ?? 0
    }

    /// 優先用內文完整的那篇；都沒有內文時只剩標題。
    private static func representative(_ cluster: [NewsItem]) -> NewsItem {
        cluster.max { a, b in
            if a.body.isEmpty != b.body.isEmpty { return a.body.isEmpty }
            if a.isTruncated != b.isTruncated { return a.isTruncated }
            return a.body.count < b.body.count
        }!
    }
}
