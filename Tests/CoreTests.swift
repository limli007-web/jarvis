import XCTest
@testable import Jarvis

final class CoreTests: XCTestCase {
    private let feed = Feed(outlet: "中央社", region: .domestic, url: URL(string: "https://example.com")!)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ title: String, _ body: String, outlet: String = "中央社",
                      region: Region = .domestic, hoursAgo: Double = 1) -> NewsItem {
        NewsItem(title: title, body: body, link: URL(string: "https://example.com/\(outlet)/\(title.hashValue)")!,
                 date: now.addingTimeInterval(-hoursAgo * 3600), outlet: outlet, region: region)
    }

    func testParsesFeedAndRemovesByline() {
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel><title>x</title>
            <item><title>台船測試</title><link>https://www.cna.com.tw/a</link>
            <pubDate>Thu, 24 Dec 2026 18:50:57 +0800</pubDate>
            <description><![CDATA[（中央社記者甲台北24日電）<b>今天</b>完成測試。]]></description></item>
            <item><title>壞連結</title><link>tel:110</link><pubDate>Thu, 24 Dec 2026 18:50:57 +0800</pubDate></item>
            </channel></rss>
            """
        let items = RSSParser.parse(Data(xml.utf8), feed: feed)
        XCTAssertEqual(items.map(\.title), ["台船測試"])
        XCTAssertEqual(items.first?.body, "今天 完成測試。")
    }

    func testParsesBothDateStyles() {
        XCTAssertEqual(RSSParser.date("Thu, 24 Dec 2026 11:11:04 GMT"),
                       RSSParser.date("Thu, 24 Dec 2026 19:11:04 +0800"))
        XCTAssertNotNil(RSSParser.date("Thu, 24 Dec 2026 11:11:04 GMT"))
    }

    func testMergesSameStoryAndRanksCoverageFirst() {
        let picked = NewsRanker.pick([
            item("某市議員參加地方活動", "某市議員今天上午參加地方活動，與民眾互動交流並合影。", hoursAgo: 0.1),
            item("寒流來襲 18縣市低溫特報", "氣象署今天對18縣市發布低溫特報，寒流將影響至週日。", hoursAgo: 5),
            item("寒流南下 18縣市發布低溫特報", "寒流南下，氣象署發布低溫特報，提醒民眾注意保暖...…", outlet: "自由時報", hoursAgo: 4),
        ], now: now)
        XCTAssertEqual(picked.count, 2)
        XCTAssertEqual(picked[0].outlets, ["中央社", "自由時報"])
    }

    func testParsesTrendingAndUsesFullArticleFromOtherOutlet() {
        let xml = """
            <rss version="2.0"><channel><item><title>首波寒流南下 18縣市低溫特報 - udn</title>
            <link>https://news.google.com/a</link><pubDate>\(rfc(now.addingTimeInterval(-7200)))</pubDate>
            <description>&lt;ol&gt;&lt;li&gt;&lt;a href="x"&gt;寒流&lt;/a&gt;&lt;font color="#6f6f6f"&gt;TVBS&lt;/font&gt;&lt;/li&gt;&lt;/ol&gt;</description>
            </item></channel></rss>
            """
        let trend = RSSParser.parse(Data(xml.utf8), feed: .trending(.domestic))
        XCTAssertEqual(trend.first?.title, "首波寒流南下 18縣市低溫特報")
        XCTAssertEqual(trend.first?.alsoReportedBy, ["TVBS"])
        XCTAssertEqual(trend.first?.relatedHeadlines, ["寒流"])

        let article = item("寒流來襲 氣象署發布低溫特報", "首波寒流南下，氣象署對18縣市發布低溫特報，影響至週日。")
        let picked = NewsRanker.pick(trend + [article], now: now)
        XCTAssertEqual(picked.count, 1)
        XCTAssertEqual(picked.first?.item.outlet, "中央社")
        XCTAssertEqual(picked.first?.outlets, ["中央社", "TVBS", "udn"])
    }

    private func rfc(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }

    func testDropsOldAndPromotionalItems() {
        let picked = NewsRanker.pick([
            item("昨天以前的舊聞", "這是一則超過二十四小時以前發布的新聞內容，不應該出現。", hoursAgo: 30),
            item("今彩539開獎", "今彩539今天開獎，中獎號碼分別為26、14、15、16、07，請民眾對獎。"),
            item("影音節目", "【更多內容 請見影片】 訂閱【自由追新聞】 全新的視界！新聞話題不漏接"),
        ], now: now)
        XCTAssertTrue(picked.isEmpty)
    }

    func testRejectsSummaryWithInventedNumber() {
        let news = item("爆炸 27死", "爆炸案死亡人數增至27人，另外有37人受傷。")
        XCTAssertTrue(LocalModel.accept("爆炸案造成27人死亡、37人受傷。", for: news))
        XCTAssertFalse(LocalModel.accept("爆炸案造成72人死亡、37人受傷。", for: news))
    }

    func testCommands() {
        XCTAssertEqual(Command.parse("記住，我對花生過敏。"), .remember("我對花生過敏"))
        XCTAssertEqual(Command.parse("你記得什麼？"), .listMemories)
        XCTAssertEqual(Command.parse("播報今天的新聞"), .briefing)
        XCTAssertEqual(Command.parse("今天天氣如何？"), .weather)
        XCTAssertEqual(Command.parse("明天天氣如何？"), .chat("明天天氣如何？"))
        XCTAssertEqual(Command.parse("水為什麼會沸騰"), .chat("水為什麼會沸騰"))
    }

    func testFindsRelevantMemoryAmongMany() {
        let filler = (0..<30).map { "第\($0)件無關的事" }
        let found = MemorySearch.relevant(to: "我媽媽生日是哪天", in: filler + ["我媽媽生日是五月三日"])
        XCTAssertEqual(found.count, 10)
        XCTAssertEqual(found.first, "我媽媽生日是五月三日")
    }

    func testLeadingSentencesDropsCutOffTail() {
        XCTAssertEqual(TextTools.leadingSentences("第一句。第二句。第三句被截...…"), "第一句。第二句。")
    }

    func testBatteryRemindsOncePerDrop() {
        var rule = BatteryRule()
        XCTAssertFalse(rule.shouldRemind(percent: 40, isCharging: false))
        XCTAssertTrue(rule.shouldRemind(percent: 39, isCharging: false))
        XCTAssertFalse(rule.shouldRemind(percent: 30, isCharging: false))
        XCTAssertFalse(rule.shouldRemind(percent: 30, isCharging: true))
        XCTAssertTrue(rule.shouldRemind(percent: 35, isCharging: false))
        XCTAssertFalse(rule.shouldRemind(percent: nil, isCharging: false))
    }

    @MainActor
    func testWakeUpStartsWithMaster() async {
        let greeting = Butler.greeting()
        XCTAssertTrue(greeting.hasPrefix("主人，"))
        XCTAssertFalse(greeting.contains("賈維斯"))
        let voices = await VoiceStyle.loadVoices()
        print("LIVE voices:", voices.map(VoiceStyle.label), greeting)
    }

    /// 真實網路：只印出結果供檢查，來源暫時斷線不算失敗。
    func testLivePipeline() async {
        print("LIVE weather:", await NewsClient.weather(.named("台北")) ?? "nil")
        let (picked, missing) = await NewsClient.topStories()
        print("LIVE missing:", missing)
        for news in picked {
            print("LIVE [\(news.item.region.rawValue)] \(news.outlets.count)家 \(news.outlets.prefix(4)) \(news.item.title) | \(news.item.body.prefix(70))")
        }
    }
}
