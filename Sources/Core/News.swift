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

    /// 只用標題的排名判斷哪些事比較重大，不當作內容來源。
    static func trending(_ region: Region) -> Feed {
        let topic = region == .domestic ? "NATION" : "WORLD"
        return Feed(outlet: "Google 新聞", region: region, url: URL(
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
        let body = TextTools.stripHTML(field("description"))
            .replacingOccurrences(of: "^（中央社[^）]*）", with: "", options: .regularExpression)
        items.append(NewsItem(title: title, body: body, link: link, date: date,
                              outlet: feed.outlet, region: feed.region))
    }
}

/// 規則固定，同樣的輸入一定得到同樣的排序：
/// 多家媒體報導 > 熱門排行 > 新舊。
enum NewsRanker {
    static let threshold = 0.4

    private struct Entry {
        let item: NewsItem
        let title: Set<String>
        let full: Set<String>
    }

    static func pick(_ items: [NewsItem], trending: [Region: [String]], now: Date,
                     domestic: Int = 3, world: Int = 2) -> [RankedNews] {
        let entries = items
            .filter { usable($0, now: now) }
            .sorted { $0.date > $1.date }
            .map { Entry(item: $0, title: TextTools.bigrams($0.title),
                         full: TextTools.bigrams($0.title + " " + $0.body)) }

        var clusters: [[Entry]] = []
        for entry in entries {
            if let index = clusters.firstIndex(where: { sameStory(entry, $0[0]) }) {
                clusters[index].append(entry)
            } else {
                clusters.append([entry])
            }
        }

        let trends = trending.mapValues { $0.map(headlineBigrams) }
        let scored = clusters.map { cluster in
            (cluster: cluster, score: score(cluster, trends: trends, now: now))
        }.sorted { $0.score > $1.score }

        let ranked = scored.map { entry -> RankedNews in
            let lead = representative(entry.cluster)
            let others = Set(entry.cluster.map(\.item.outlet)).subtracting([lead.outlet]).sorted()
            return RankedNews(item: lead, outlets: [lead.outlet] + others)
        }
        let home = ranked.filter { $0.item.region == .domestic }
        let abroad = ranked.filter { $0.item.region == .world }
        return Array(home.prefix(domestic)) + Array(abroad.prefix(world))
    }

    private static func usable(_ item: NewsItem, now: Date) -> Bool {
        let age = now.timeIntervalSince(item.date)
        return age > -3600 && age < 86400 && item.body.count >= 20
            && !["訂閱", "更多內容", "請見影片"].contains(where: item.body.contains)
    }

    private static func sameStory(_ a: Entry, _ b: Entry) -> Bool {
        guard a.item.region == b.item.region else { return false }
        return max(TextTools.containment(a.title, in: b.full),
                   TextTools.containment(b.title, in: a.full)) >= threshold
    }

    /// Google 標題結尾是「 - 媒體名」，比對前去掉。
    private static func headlineBigrams(_ headline: String) -> Set<String> {
        let title = headline.range(of: " - ", options: .backwards).map { String(headline[..<$0.lowerBound]) }
        return TextTools.bigrams(title ?? headline)
    }

    private static func score(_ cluster: [Entry], trends: [Region: [Set<String>]], now: Date) -> Double {
        let coverage = Double(Set(cluster.map(\.item.outlet)).count - 1) * 4
        let newest = cluster.map(\.item.date).max() ?? now
        let freshness = max(0, 1 - now.timeIntervalSince(newest) / 86400)
        let headlines = trends[cluster[0].item.region] ?? []
        let rank = headlines.firstIndex { headline in
            cluster.contains {
                max(TextTools.containment(headline, in: $0.full),
                    TextTools.containment($0.title, in: headline)) >= threshold
            }
        }
        return coverage + freshness + (rank.map { max(1, 8 - Double($0) * 0.2) } ?? 0)
    }

    private static func representative(_ cluster: [Entry]) -> NewsItem {
        cluster.map(\.item).max { a, b in
            if a.isTruncated != b.isTruncated { return a.isTruncated }
            return a.body.count < b.body.count
        }!
    }
}
