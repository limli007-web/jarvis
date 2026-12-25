import CoreLocation
import MapKit
import UIKit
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
    func testWakeUpStartsWithMaster() {
        XCTAssertTrue(Butler.greeting().hasPrefix("主人，"))
        XCTAssertFalse(Butler.greeting().contains("賈維斯"))
    }

    func testSpokenTextReadsNumbersAndSplitsSentences() {
        XCTAssertEqual(SpokenText.normalize("上午7:00，剩 39%，共 1,250 元"), "上午7點整，剩 百分之39，共 1250 元")
        XCTAssertEqual(SpokenText.normalize("晚上10:05"), "晚上10點零5分")
        XCTAssertEqual(SpokenText.chunks("主人，早安。該起床囉！。"), ["主人，早安。", "該起床囉！"])
    }

    func testNaturalVoiceProducesSound() async throws {
        try XCTSkipUnless(NaturalVoice.isInstalled, "沒有語音模型")
        await NaturalVoice.shared.prepare()
        for voice in VoiceChoice.allCases where voice != .system {
            let start = Date()
            let made = await NaturalVoice.shared.synthesize("主人，早安。該起床囉。", speaker: voice.rawValue, speed: 0.96)
            let samples = try XCTUnwrap(made)
            let seconds = Double(samples.count) / NaturalVoice.sampleRate
            print("LIVE voice \(voice.label) audio \(seconds)s in \(Date().timeIntervalSince(start))s")
            XCTAssertGreaterThan(seconds, 1)
            XCTAssertGreaterThan(samples.map(abs).max() ?? 0, 0.05)
        }
    }

    func testSpokenExpenses() {
        func parse(_ text: String) -> SpokenExpense? { SpokenExpense.parse(text) }
        XCTAssertEqual(parse("，午餐 120 元"), .init(item: "午餐", amount: 120, pay: .cash, daysAgo: 0))
        XCTAssertEqual(parse("昨天計程車250塊刷卡"), .init(item: "計程車", amount: 250, pay: .card, daysAgo: 1, saidPay: true))
        XCTAssertEqual(parse("買3杯咖啡 1,180 元。"), .init(item: "買3杯咖啡", amount: 1180, pay: .cash, daysAgo: 0))
        XCTAssertEqual(parse("晚餐一百二十元"), .init(item: "晚餐", amount: 120, pay: .cash, daysAgo: 0))
        XCTAssertNil(parse("午餐"))
        XCTAssertEqual(["兩千五", "兩千零五", "三萬兩千", "十五", "一百零八"].map(ChineseNumber.parse), [2500, 2005, 32000, 15, 108])
    }

    func testLedgerCommands() {
        XCTAssertEqual(Command.parse("記帳，午餐 120 元"),
                       .expense(.init(item: "午餐", amount: 120, pay: .cash, daysAgo: 0)))
        XCTAssertEqual(Command.parse("幫我記帳"), .expenseUnclear)
        XCTAssertEqual(Command.parse("這個月花了多少？"), .spending)
        XCTAssertEqual(Command.parse("卡費還有多少沒繳"), .bills)
    }

    func testLedgerSnapshot() throws {
        let text = """
            賈維斯同步 {"kind":"ledger","v":1,"at":1798120800000,"month":"2026-12","out":12345,"inc":52000,"cash":345,\
            "card":10000,"bank":2000,"pend":0,"cats":{"餐飲":3200,"交通":800},\
            "bills":[{"bank":"國泰","due":"2026-12-27","left":9200},{"bank":"富邦","due":null,"left":0}],"imported":["man-1"]}
            """
        let ledger = try XCTUnwrap(LedgerSnapshot.parse(text))
        let today = try XCTUnwrap(LedgerText.date("2026-12-24"))
        XCTAssertTrue(ledger.spendingSentence(now: today, waiting: [120]).contains("支出 12,345 元，最多的是餐飲，3,200 元"))
        XCTAssertEqual(ledger.billSentence(), "國泰卡費還要繳 9,200 元，12月27日截止。")
        XCTAssertEqual(ledger.dueSoonSentence(now: today), "提醒主人，國泰卡費12月27日截止。")
        XCTAssertNil(ledger.dueSoonSentence(now: try XCTUnwrap(LedgerText.date("2026-12-20"))))
        XCTAssertTrue(ledger.spendingSentence(now: try XCTUnwrap(LedgerText.date("2027-01-02")), waiting: []).contains("重新同步"))
        XCTAssertNil(LedgerSnapshot.parse("午餐 120"))
        print("LIVE payload:", ExpensePayload(items: [.init(id: "man-1798120800000", d: "2026-12-24", a: 120, m: "午餐", pay: "cash")]).text() ?? "")
    }

    // MARK: 天氣提醒

    private var taipei: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return calendar
    }

    private func moment(_ text: String) -> Date { DispatchParser.date(text)! }

    private func hours(from start: Date, count: Int = 72, rainAt: Set<Int> = [], snowAt: Set<Int> = []) -> [HourSlot] {
        (0..<count).map { HourSlot(start: start.addingTimeInterval(Double($0) * 3600), rain: rainAt.contains($0) ? 2 : 0,
                                   chance: rainAt.contains($0) ? 80 : 10, snow: snowAt.contains($0) ? 1 : 0) }
    }

    func testRainAlertComesOneHourBefore() {
        let start = moment("2026-12-25 08:00")
        // 15–17 點同一場雨只提醒一次；隔天凌晨 3 點的雨不吵人；隔天 7 點的雨改在 6:30 提醒。
        let slots = hours(from: start, rainAt: [7, 8, 9, 19, 23])
        let alerts = RainPlanner.plan(slots, city: "桃園市", now: moment("2026-12-25 08:10"), calendar: taipei)
        XCTAssertEqual(alerts.map(\.start), [moment("2026-12-25 15:00"), moment("2026-12-26 07:00")])
        XCTAssertEqual(alerts.map(\.fireAt), [moment("2026-12-25 14:00"), moment("2026-12-26 06:30")])
        XCTAssertTrue(alerts[0].body.contains("15:00"))
        XCTAssertEqual(RainPlanner.todaySentence(slots, now: start, calendar: taipei), "今天大約 15:00 會開始下雨。")
    }

    func testOvernightRainIsMentionedInTheMorning() {
        let start = moment("2026-12-25 22:00")
        let alerts = RainPlanner.plan(hours(from: start, count: 24, rainAt: Set(5...12)), city: "桃園市",
                                      now: start.addingTimeInterval(60), calendar: taipei)
        XCTAssertEqual(alerts.map(\.fireAt), [moment("2026-12-26 06:30")])
        XCTAssertTrue(alerts.first?.body.contains("早上還在下雨") ?? false)
        XCTAssertTrue(RainPlanner.isRainy(HourSlot(start: start, rain: 0.1, chance: 94, snow: 0)))
        XCTAssertFalse(RainPlanner.isRainy(HourSlot(start: start, rain: 0.1, chance: 55, snow: 0)))
    }

    func testRainSoonFiresNowAndSnowOneDayAhead() {
        let start = moment("2026-12-25 08:00")
        let soon = RainPlanner.plan(hours(from: start, rainAt: [1]), city: "桃園市", now: moment("2026-12-25 08:25"), calendar: taipei)
        XCTAssertEqual(soon.count, 1)
        XCTAssertNil(soon[0].fireAt)
        let snow = RainPlanner.plan(hours(from: start, snowAt: [50, 51]), city: "南投縣", now: start, calendar: taipei)
        XCTAssertEqual(snow.map(\.kind), [.snow])
        XCTAssertEqual(snow[0].fireAt, start.addingTimeInterval(26 * 3600))
        XCTAssertTrue(snow[0].body.contains("後天"))
    }

    // MARK: 突發事故

    func testParsesEveryCityLayout() {
        let kaohsiung = """
            <table id="dataTable"><tr><th width="1%">序 號</th><th>受理時間</th><th>案類</th><th>案別</th><th>發生地點</th><th>派遣分隊</th><th>執行狀況</th></tr>
            <tr><td>2</td><td>2026/12/25 01:00:17</td><td>火災</td><td>汽機車</td><td>高雄市楠梓區朝仁路</td><td>後勁分隊,楠梓分隊</td><td>已出動</td></tr></table>
            """
        let taoyuan = """
            <div class="table "><div class="tr"><div class="th">發生時間</div><div class="th">案類</div></div>
            <div class="tr"><div class="td text-nowrap"><span class="title">發生時間</span><date>2026-12-24 23:05</date></div>
            <div class="td"><span class="title">案類</span>火災</div><div class="td"><span class="title">案別</span>一般(集合)住宅</div>
            <div class="td"><span class="title">發生地點</span>桃園市桃園區南華街</div>
            <div class="td text-left"><span class="title">派遣分隊</span>三民分隊,埔子分隊</div></div></div>
            """
        let taichung = """
            <ul class="list rwd-table"><li class="list_head"><span class="w15">受理時間</span></li><li>
            <span class="w15 list_word" data-th="受理時間：">2026/12/25 00:56:07</span><span class="w15 list_word" data-th="案類：">緊急救護</span>
            <span class="w15 list_word" data-th="案別">急病</span><span class="w25 list_word" data-th="發生地點：">大雅區中山北路117巷
            <button type="button" js_addr="x"><span class="sr-only">google 地圖</span></button>
            <div class="modal fade map_box" id="exampleModal"><div class="modal-body"><iframe id="map"></iframe></div>
            <div class="modal-footer">發生地點：大雅區中山北路117巷 </div></div></span>
            <span class="w20 list_word" data-th="派遣分隊：">大雅分隊</span><span class="w10 list_word" data-th="執行狀況：">已出動</span></li></ul>
            """
        let changhua = """
            <li class="list_date"><span data-th="受理時間：" class="w20"><span class="sr-only">受理時間</span>2026/12/25 00:47:22</span>
            <span data-th="案類：" class="w10"><span class="sr-only">案類</span>緊急救護</span><span data-th="發生地點：" class="w25"><span class="sr-only">發生地點</span><a href="#">福興鄉番婆街 <img src="x"></a></span>
            <span data-th="派遣分隊：" class="w15"><span class="sr-only">派遣分隊</span>福興分隊</span></li>
            """
        let nantou = """
            <tr><td data-th="受理案件">2026-12-25 00:25</td><td data-th="案類" class="x">緊急救護</td><td data-th="案別">車禍</td>
            <td data-th="發生地點">南投縣水里鄉中山路</td><td data-th="派遣分隊">水里分隊</td><td data-th="執行狀況"><span>已返隊</span></td></tr>
            """
        XCTAssertEqual(DispatchParser.parse(kaohsiung), [Dispatch(time: moment("2026/12/25 01:00"), type: "火災", detail: "汽機車",
            place: "高雄市楠梓區朝仁路", units: ["後勁分隊", "楠梓分隊"], state: "已出動")])
        XCTAssertEqual(DispatchParser.parse(taoyuan), [Dispatch(time: moment("2026-12-24 23:05"), type: "火災", detail: "一般(集合)住宅",
            place: "桃園市桃園區南華街", units: ["三民分隊", "埔子分隊"], state: "")])
        XCTAssertEqual(DispatchParser.parse(taichung), [Dispatch(time: moment("2026/12/25 00:56"), type: "緊急救護", detail: "急病",
            place: "大雅區中山北路117巷", units: ["大雅分隊"], state: "已出動")])
        XCTAssertEqual(DispatchParser.parse(changhua).first?.place, "福興鄉番婆街")
        XCTAssertEqual(DispatchParser.parse(nantou).first?.state, "已返隊")
    }

    func testIncidentQuestions() {
        XCTAssertTrue(IncidentQuery.isIncident("桃園中正路冒出滾滾濃煙"))
        XCTAssertTrue(IncidentQuery.isIncident("附近發生什麼事？"))
        XCTAssertFalse(IncidentQuery.isIncident("火災險怎麼買"))
        XCTAssertFalse(IncidentQuery.isIncident("地震為什麼會發生"))
        let query = IncidentQuery("臺中西屯冒濃煙")
        XCTAssertEqual(query.county, "台中市")
        XCTAssertEqual(query.kind, .fire)
        XCTAssertTrue(query.isRelevant("西屯工廠火警竄濃煙"))
        XCTAssertFalse(query.isRelevant("台中市長明天宣誓就職"))
        XCTAssertTrue(County.isElsewhere("快訊／臺南柳營工廠突竄火煙", from: "台中市"))
        XCTAssertFalse(County.isElsewhere("台中西屯工廠火警", from: "台中市"))
        XCTAssertFalse(County.isElsewhere("工廠火警 現場竄濃煙", from: "台中市"))
        XCTAssertEqual(LedgerText.clock(LedgerText.date("2026-12-25")!.addingTimeInterval(17 * 3600 + 300)), "17:05")
        XCTAssertEqual(Command.parse("桃園中正路冒出滾滾濃煙"), .incident("桃園中正路冒出滾滾濃煙"))
    }

    func testIncidentPrefersMatchingPlaceAndPutsSafetyFirst() {
        let now = moment("2026-12-25 01:00")
        func item(_ time: String, _ type: String, _ place: String) -> Dispatch {
            Dispatch(time: moment(time), type: type, detail: "", place: place, units: ["甲分隊", "乙分隊"], state: "")
        }
        let query = IncidentQuery("桃園蘆竹南崁路冒濃煙")
        let list = IncidentReport.relevant([item("2026-12-25 00:58", "火災", "桃園市中壢區中山路"), item("2026-12-25 00:40", "火災", "桃園市蘆竹區南崁路"),
                                            item("2026-12-25 00:59", "緊急救護", "桃園市蘆竹區南崁路"), item("2026-12-24 20:00", "火災", "桃園市蘆竹區南崁路")], query: query, now: now)
        XCTAssertEqual(list.map(\.place), ["桃園市蘆竹區南崁路", "桃園市中壢區中山路"])
        var report = IncidentReport(query: query, county: "桃園市", checkedAt: now)
        report.fire = .ok
        XCTAssertTrue(report.sentence().contains("打 119"))
        XCTAssertTrue(report.sentence().contains("不代表沒事"))
        report.dispatches = list
        XCTAssertTrue(report.sentence().contains("桃園市蘆竹區南崁路，出動甲分隊等 2 個單位"))
    }

    func testRoadEventsAndOfficialAlerts() throws {
        let page = """
            {"result":[{"roadtype":"事故","happendate":"2026-12-25","happentime":"00:28:00.0000000","UID":"1","road":"","areaNm":"國道1號","y1":"24.99","x1":"121.30","comment":"追撞"},
            {"roadtype":"道路施工","happendate":"2026-12-25","happentime":"00:28:00.0","UID":"2","road":null,"areaNm":"台9","y1":"24.99","x1":"121.30","comment":"施工"}]}
            """
        let events = try JSONDecoder().decode(RoadEvent.Page.self, from: Data(page.utf8)).result
        XCTAssertEqual(RoadEvent.nearby(events, place: .init(latitude: 25, longitude: 121.31), now: moment("2026-12-25 01:00")).map(\.UID), ["1"])
        let feed = """
            {"entry":[{"id":"a","title":"降雨","author":{"name":"中央氣象署"},"summary":{"@type":"html","#text":"臺中市有大雨"},"status":"Actual","msgType":"Alert","expires":"2026/12/25 上午 03:09:00"}]}
            """
        let alert = try XCTUnwrap(JSONDecoder().decode(OfficialAlert.Feed.self, from: Data(feed.utf8)).entry.first)
        XCTAssertTrue(alert.isActive(moment("2026-12-25 03:00")))
        XCTAssertFalse(alert.isActive(moment("2026-12-25 03:30")))
        XCTAssertTrue(alert.concerns("台中市"))
        XCTAssertFalse(alert.concerns("桃園市"))
    }

    // MARK: 習慣

    func testHabitsNeedEnoughEvidence() {
        var habits = Habits()
        for _ in 0..<2 { habits.paid("午餐", with: "card") }
        XCTAssertNil(habits.usualPay(for: "午餐"))
        habits.paid("午餐", with: "card")
        XCTAssertEqual(habits.usualPay(for: "午餐"), "card")
        for _ in 0..<4 { habits.opened(.tech) }
        XCTAssertTrue(habits.topicBoost.isEmpty)
        habits.opened(.money)
        XCTAssertGreaterThan(habits.topicBoost[.tech] ?? 0, habits.topicBoost[.money] ?? 0)

        let now = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date())!
        for day in 1...3 { habits.used("briefing", at: now.addingTimeInterval(Double(-day) * 86400)) }
        XCTAssertEqual(habits.suggestion(now: now), "briefing")
        XCTAssertNil(habits.suggestion(now: now.addingTimeInterval(6 * 3600)))
        habits.used("briefing", at: now)
        XCTAssertNil(habits.suggestion(now: now))
        habits.forget(.pay("午餐"))
        XCTAssertNil(habits.usualPay(for: "午餐"))
    }

    func testFactSuggestions() {
        XCTAssertNotNil(FactSpotter.fact(in: "我對花生過敏"))
        XCTAssertNotNil(FactSpotter.fact(in: "我每天六點半起床"))
        XCTAssertNil(FactSpotter.fact(in: "我喜歡什麼？"))
        XCTAssertNil(FactSpotter.fact(in: "水為什麼會沸騰"))
    }

    // MARK: 跨 app

    func testReminderTimes() {
        let now = moment("2026-12-25 10:00")
        func parse(_ text: String) -> ReminderDraft? { ReminderDraft.parse(text, now: now, calendar: taipei) }
        XCTAssertEqual(parse("提醒我明天下午三點半打給媽媽"), .init(title: "打給媽媽", date: moment("2026-12-26 15:30")))
        XCTAssertEqual(parse("30分鐘後提醒我關火"), .init(title: "關火", date: moment("2026-12-25 10:30")))
        XCTAssertEqual(parse("提醒我一小時半後開會"), .init(title: "開會", date: moment("2026-12-25 11:30")))
        XCTAssertEqual(parse("提醒我今晚8點倒垃圾"), .init(title: "倒垃圾", date: moment("2026-12-25 20:00")))
        XCTAssertEqual(parse("提醒我3點吃藥"), .init(title: "吃藥", date: moment("2026-12-25 15:00")))
        XCTAssertNil(parse("提醒我買牛奶"))
    }

    func testAppCommands() {
        XCTAssertEqual(Command.parse("打開 LINE"), .openApp(" LINE"))
        XCTAssertEqual(LinkedApp.find("打開 line")?.url.scheme, "line")
        XCTAssertEqual(Command.parse("執行捷徑 回家模式"), .shortcut("回家模式"))
        XCTAssertEqual(Command.parse("明天有什麼行程"), .schedule(1))
        XCTAssertEqual(Command.parse("幫我回覆：明天可以吃飯嗎"), .reply("明天可以吃飯嗎"))
    }

    func testThreadsCommands() {
        XCTAssertEqual(Command.parse("Threads 上桃園火災"), .threads("桃園火災"))
        XCTAssertEqual(Command.parse("幫我在脆上搜尋台北停電"), .threads("台北停電"))
        XCTAssertEqual(Command.parse("搜尋 thread 花蓮地震的貼文"), .threads("花蓮地震"))
        XCTAssertEqual(Command.parse("讀取 Threads 上面的即時新聞"), .threads("即時新聞"))
        XCTAssertEqual(Command.parse("脆皮烤雞怎麼做"), .chat("脆皮烤雞怎麼做"))
        XCTAssertEqual(Command.parse("Threads 是什麼"), .chat("Threads 是什麼"))
        XCTAssertEqual(Command.parse("打開 Threads"), .openApp(" Threads"))
        XCTAssertEqual(Command.parse("查證貼文"), .verify(""))
        let url = ThreadsSearch.url("桃園火災&x=1")
        XCTAssertEqual(url.host(), "www.threads.com")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "桃園火災&x=1")
    }

    func testReadsScreenshotLines() {
        let now = moment("2026-12-25 12:00")
        let post = Post(lines: ["10:21", "Threads", "some.user_1 3天", "翻譯", "桃園南門市場失火了", "消防車好多台", "2,063", "29"], now: now)
        XCTAssertEqual(post.text, "桃園南門市場失火了\n消防車好多台")
        XCTAssertTrue(post.isOld)
        XCTAssertFalse(Post(lines: ["user 5分鐘", "台中西屯冒濃煙"], now: now).isOld)
        XCTAssertTrue(Post(lines: ["abc 2026-12-1", "台中西屯冒濃煙"], now: now).isOld)
        XCTAssertNil(Post(lines: ["台中西屯冒濃煙"], now: now).age)
        XCTAssertTrue(Post("https://www.threads.com/@a/post/b").isOnlyLink)
        XCTAssertEqual(post.accept("桃園 南門市場 爆炸"), ["桃園", "南門市場"])
        XCTAssertNil(post.accept("爆炸 三十人"))
        XCTAssertTrue(post.fallbackKeywords.contains { $0.contains("桃園") })
    }

    func testTellsApartEventsInTheSameCounty() {
        let post = Post("臺南柳營工廠突然冒出濃煙，現場傳出爆炸聲")
        XCTAssertEqual(post.district, "柳營")
        XCTAssertNil(Post("台中冒濃煙").district)
        XCTAssertNil(Post("台北今天停電").district)
        XCTAssertNil(Post("柳營工廠失火").district)
        let same = item("影／現場傳出爆炸聲 台南柳營工廠大火", "", outlet: "udn")
        let copy = item("影／現場傳出爆炸聲 台南柳營工廠大火 | udn", "", outlet: "LINE TODAY")
        let another = item("台南分租套房傳爆炸聲 9人送醫", "", outlet: "TVBS")
        let found = PostCheck.matching([same, copy, another], keywords: ["台南", "柳營", "爆炸聲"], district: post.district)
        XCTAssertEqual(PostCheck.withoutReprints(found), [same])
        XCTAssertFalse(IncidentQuery("台中冒濃煙").isRelevant("台中消防跨大隊模擬工廠火災"))
    }

    func testPostCheckNeverVouches() {
        let now = moment("2026-12-25 12:00")
        let words = ["桃園", "南門市場", "火警"]
        let good = item("快訊／桃園南門市場火警 濃煙竄天", "", outlet: "中央社")
        let other = item("桃園市長出席耶誕活動", "", outlet: "自由時報")
        let rumor = item("【查核】網傳桃園南門市場火警影片是舊影片", "", outlet: "台灣事實查核中心")
        XCTAssertEqual(PostCheck.matching([good, other, rumor], keywords: words).count, 2)
        XCTAssertTrue(PostCheck.isFactCheck(rumor))
        XCTAssertFalse(PostCheck.isFactCheck(good))
        var check = PostCheck(post: Post("桃園南門市場失火"))
        check.newsWorked = true
        XCTAssertTrue(check.sentence().contains("不代表是假的"))
        check.news = [good]
        XCTAssertTrue(check.sentence().contains("還沒有證實"))
        XCTAssertEqual(check.headline, "只有一種來源提到類似內容")
        check.factChecks = [rumor]
        XCTAssertTrue(check.headline.contains("查核"))
        let list = [Dispatch(time: moment("2026-12-25 11:30"), type: "火災", detail: "", place: "桃園市桃園區南門市場", units: [], state: ""),
                    Dispatch(time: moment("2026-12-25 11:40"), type: "火災", detail: "", place: "桃園市中壢區環北路", units: [], state: "")]
        XCTAssertEqual(PostCheck.nearby(list, post: Post("桃園南門市場失火"), now: now).map(\.place), ["桃園市桃園區南門市場"])
        XCTAssertTrue(PostCheck.nearby(list, post: Post(lines: ["a 3天", "桃園南門市場失火"], now: now), now: now).isEmpty)
    }

    func testBackgroundWorkSavesPower() {
        let normal = PowerState(percent: 80), low = PowerState(percent: 15), saving = PowerState(percent: 80, isLowPowerMode: true)
        let charging = PowerState(percent: 15, isCharging: true)
        XCTAssertFalse(normal.isTight)
        XCTAssertTrue(low.isTight)
        XCTAssertTrue(saving.isTight)
        XCTAssertFalse(charging.isTight)

        XCTAssertEqual(PowerPolicy.foregroundInterval(normal, moved: 1000), 180)
        XCTAssertEqual(PowerPolicy.foregroundInterval(normal, moved: 0), 480)
        XCTAssertEqual(PowerPolicy.foregroundInterval(low, moved: 0), 960)
        XCTAssertEqual(PowerPolicy.foregroundInterval(charging, moved: 0), 180)

        func check(_ mode: BackgroundMode, _ power: PowerState, _ minutes: Double?, _ moved: Double?) -> Bool {
            PowerPolicy.shouldCheckHazards(mode, power, elapsed: minutes.map { $0 * 60 }, moved: moved)
        }
        XCTAssertFalse(check(.off, normal, nil, 9000))
        XCTAssertTrue(check(.saver, normal, nil, nil))
        XCTAssertFalse(check(.saver, normal, 10, 100))
        XCTAssertTrue(check(.saver, normal, 6, 1600))
        XCTAssertFalse(check(.saver, normal, 2, 1600))
        XCTAssertTrue(check(.saver, normal, 25, 0))
        XCTAssertTrue(check(.active, normal, 4, 600))
        XCTAssertFalse(check(.active, low, 10, 1600))
        XCTAssertTrue(check(.saver, low, 20, 4000))
        XCTAssertFalse(PowerPolicy.shouldUpdateWeather(.saver, normal, elapsed: 3600, moved: 500))
        XCTAssertTrue(PowerPolicy.shouldUpdateWeather(.saver, normal, elapsed: 2400, moved: 20000))
        XCTAssertEqual(PowerPolicy.refreshDelay(.saver, normal, hour: 14), 1800)
        XCTAssertEqual(PowerPolicy.refreshDelay(.active, normal, hour: 2), 7200)
        XCTAssertEqual(PowerPolicy.preparationTime(wakeMinutes: 420, now: moment("2026-12-25 23:00"), calendar: taipei), moment("2026-12-26 04:30"))

        let now = moment("2026-12-25 12:00")
        let runs = [BackgroundRun(date: now.addingTimeInterval(-9 * 86400), source: "移動", seconds: 2, result: "查事故"),
                    BackgroundRun(date: now.addingTimeInterval(-600), source: "移動", seconds: 2.4, result: "查事故")]
        XCTAssertEqual(BackgroundRun.trimmed(runs, now: now).count, 1)
        XCTAssertEqual(BackgroundRun.summary(runs, now: now), "1 次，共 3 秒")
    }

    func testLiveBackgroundWork() async {
        await BackgroundRunner.shared.run("測試", at: CLLocation(latitude: 24.1477, longitude: 120.6736))
        await BackgroundRunner.shared.run("測試", at: CLLocation(latitude: 24.1479, longitude: 120.6736))
        _ = await BackgroundRunner.shared.prepareBriefing()
        print("LIVE background", await BackgroundRunner.shared.runs.map { "\($0.source)|\($0.result)|\($0.seconds)" })
    }

    func testPlaceCommands() {
        XCTAssertEqual(Command.parse("附近的停車場"), .place(.nearby("停車場", nil)))
        XCTAssertEqual(Command.parse("附近有什麼好吃的餐廳？"), .place(.nearby("餐廳", nil)))
        XCTAssertEqual(Command.parse("幫我找咖啡廳"), .place(.nearby("咖啡廳", nil)))
        XCTAssertEqual(Command.parse("附近有什麼建築物"), .place(.nearby("附近建築物", nil)))
        XCTAssertEqual(Command.parse("附近的書店"), .place(.nearby("書店", nil)))
        XCTAssertEqual(Command.parse("用 Google 地圖找寵物店"), .place(.nearby("寵物店", .google)))
        XCTAssertEqual(Command.parse("導航到台中車站"), .place(.navigate("台中車站", nil)))
        XCTAssertEqual(Command.parse("用蘋果地圖導航到高雄巨蛋"), .place(.navigate("高雄巨蛋", .apple)))
        XCTAssertEqual(Command.parse("打開 Google 地圖"), .openApp(" Google 地圖"))
        XCTAssertEqual(Command.parse("附近發生什麼事"), .incident("附近發生什麼事"))
        XCTAssertEqual(Command.parse("附近加油站失火了"), .incident("附近加油站失火了"))
        XCTAssertEqual(Command.parse("咖啡怎麼泡"), .chat("咖啡怎麼泡"))
        XCTAssertEqual(MapApp.google.directions(to: "24.1,120.6").absoluteString, "https://www.google.com/maps/dir/?api=1&destination=24.1,120.6")
    }

    func testOnlyMajorHazardsCount() throws {
        let now = moment("2026-12-25 12:00")
        func fire(_ detail: String, _ units: [String], time: String = "2026-12-25 11:40", state: String = "已出動", type: String = "火災") -> Bool {
            HazardRule.isMajor(Dispatch(time: moment(time), type: type, detail: detail, place: "台中市西區民權路", units: units, state: state), now: now)
        }
        XCTAssertTrue(fire("工廠", ["甲"]))
        XCTAssertTrue(fire("其他", ["甲", "乙"]))
        XCTAssertFalse(fire("其他", ["甲"]))
        XCTAssertFalse(fire("雜草", ["甲", "乙"]))
        XCTAssertFalse(fire("誤(謊)報", ["甲", "乙"]))
        XCTAssertTrue(fire("公用氣體及油類管路災害", ["甲"], type: "災害搶救"))
        XCTAssertFalse(fire("工廠", ["甲"], time: "2026-12-25 09:00"))
        XCTAssertFalse(fire("工廠", ["甲"], state: "返隊中"))
        XCTAssertFalse(fire("急病", ["甲", "乙"], type: "緊急救護"))
        func road(_ comment: String) throws -> Bool {
            let json = "{\"UID\":\"1\",\"roadtype\":\"事故\",\"comment\":\"\(comment)\",\"happendate\":\"2026-12-25\",\"happentime\":\"11:50:00\"}"
            return HazardRule.isMajor(try JSONDecoder().decode(RoadEvent.self, from: Data(json.utf8)), now: now)
        }
        XCTAssertTrue(try road("國道一號三車追撞，占用內側車道"))
        XCTAssertFalse(try road("追撞事故已排除"))
        XCTAssertFalse(try road("車多回堵"))
        for (place, name) in [("台中市潭子區大德北路", "大德北路"), ("彰化市永安街", "永安街"), ("彰化縣社頭鄉社斗路一段", "社斗路"),
                              ("台中市大里區大里路", "大里路"), ("台北市中正區市民大道三段", "市民大道"), ("桃園市桃園區南華街", "南華街"), ("南投縣草屯鎮碧山里碧山南路", "碧山南路")] {
            XCTAssertEqual(HazardRule.road(in: place), name)
        }
        XCTAssertNil(HazardRule.road(in: "南投縣仁愛鄉"))
        XCTAssertTrue(HazardRule.isPrecise("403臺灣臺中市西區民權路", for: "台中市西區民權路"))
        XCTAssertFalse(HazardRule.isPrecise("臺灣臺中市西區", for: "台中市西區民權路"))
        let hazard = Hazard(id: "a", what: "火災（工廠）", place: "台中市西區民權路", time: moment("2026-12-25 11:40"),
                            latitude: 24.16, longitude: 120.6736, source: "台中市消防局")
        XCTAssertEqual(HazardRule.district(in: "彰化縣社頭鄉社斗路一段"), "社頭鄉")
        XCTAssertNil(HazardRule.district(in: "彰化市永安街"))
        XCTAssertFalse(HazardRule.isPrecise("404台灣臺中市北區民權路", for: "台中市西區民權路"))
        var vague = hazard
        vague.sharedDistrict = "西區"
        XCTAssertTrue(vague.message(from: CLLocation(latitude: 24.1477, longitude: 120.6736)).contains("和你同在西區"))
        let text = hazard.message(from: CLLocation(latitude: 24.1477, longitude: 120.6736))
        XCTAssertTrue(text.contains("北方約 1.4 公里"), text)
        XCTAssertTrue(text.contains("避開"))
        XCTAssertEqual(Hazard.direction(from: .init(latitude: 24, longitude: 120), to: .init(latitude: 23.9, longitude: 119.9)), "西南方")
    }

    func testLiveNearby() async {
        let center = CLLocationCoordinate2D(latitude: 24.1477, longitude: 120.6736)
        for word in ["停車場", "咖啡廳", "餐廳", "便利商店", "附近建築物", "書店"] {
            let found = await NearbyClient.search(word, around: center)
            print("LIVE nearby \(word) \(found?.count ?? -1)", (found ?? []).prefix(3).map { "\($0.name)|\($0.address)|\(Int($0.distance))m" })
        }
        for county in ["台中市", "彰化縣", "南投縣"] {
            let list = await IncidentClient.dispatches(county).0
            for item in list.prefix(3) {
                let address = County.find(in: item.place) == nil ? county + item.place : item.place
                let spot = await NearbyClient.locate(address: address, near: center)
                print("LIVE geocode \(address) units \(item.units.count) \(item.type) ->", spot.map { "\($0.coordinate.latitude),\($0.coordinate.longitude)" } ?? "nil")
            }
            print("LIVE fires \(county)", list.filter(\.isFire).prefix(4).map { "\($0.type)/\($0.detail)/\($0.units.count)/\($0.state)" })
        }
    }

    func testLiveGeocoders() async {
        for (address, lat, lon) in [("台中市潭子區大德北路", 24.21, 120.70), ("彰化市永安街", 24.08, 120.54), ("桃園市桃園區南華街", 24.99, 121.31),
                                    ("高雄市楠梓區朝仁路", 22.72, 120.33), ("台中市西區民權路", 24.14, 120.67), ("台中市北屯區崇德路", 24.17, 120.68)] {
            let center = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            let spot = await NearbyClient.locate(address: address, near: center)
            print("LIVE geo \(address) =>", spot.map { "\($0.coordinate.latitude),\($0.coordinate.longitude)" } ?? "nil",
                  "| area", await NearbyClient.area(at: CLLocation(latitude: lat, longitude: lon)))
        }
        await HazardService.shared.check(at: CLLocation(latitude: 24.2111, longitude: 120.7069), isLive: true)
        let hazards = await HazardService.shared.hazards
        print("LIVE hazards", hazards.map { $0.message(from: CLLocation(latitude: 24.2111, longitude: 120.7069)) })
    }

    func testLivePostCheck() async throws {
        let lines = ["threads_user 2小時", "台南柳營工廠突然冒出濃煙", "現場傳出爆炸聲，好多消防車"]
        let image = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 420)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 900, height: 420))
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 40, y: 60 + index * 100), withAttributes: [.font: UIFont.systemFont(ofSize: 44)])
            }
        }
        do { print("LIVE ocr:", Post(lines: try await PostChecker.read(image.pngData()!))) } catch { print("LIVE ocr error", error) }
        let check = await PostChecker.check(Post(lines: lines))
        print("LIVE post keywords", check.keywords, "news", check.news.map { "\($0.outlet):\($0.title)" }, "checks", check.factChecks.map(\.title), "fire", check.fire as Any)
        print("LIVE post says:", check.sentence())
    }

    func testLiveIncident() async {
        let report = await IncidentClient.report(IncidentQuery("台中附近救護車好多"))
        print("LIVE incident fire \(report.fire) \(report.dispatches.count) road \(report.road) alert \(report.alert) \(report.alerts.map(\.title)) news \(report.newsStatus) \(report.news.count)")
        print("LIVE incident says:", report.sentence())
        let slots = await WeatherAlertService.slots(for: City.named("台北"))
        print("LIVE hourly \(slots.count)", RainPlanner.plan(slots, city: "台北市", now: Date()).map(\.body))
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
