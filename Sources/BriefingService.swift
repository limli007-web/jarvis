import Foundation
import Observation

struct Story: Codable, Identifiable, Sendable {
    let title: String
    let summary: String
    let outlets: [String]
    let region: Region
    let link: URL
    let date: Date
    var id: URL { link }
}

struct Briefing: Codable, Sendable {
    var date: Date
    var weather: String?
    var stories: [Story]
    var missing: [String]
}

enum NewsClient {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        return URLSession(configuration: config)
    }()

    static func data(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// 剛解鎖時網路可能還沒接上，失敗就等一秒再試一次。
    static func dataWithRetry(_ url: URL) async -> Data? {
        if let first = try? await data(url) { return first }
        try? await Task.sleep(for: .seconds(1))
        return try? await data(url)
    }

    static func weather(_ city: City) async -> String? {
        guard let data = await dataWithRetry(Forecast.url(for: city)),
              let forecast = try? JSONDecoder().decode(Forecast.self, from: data) else { return nil }
        return forecast.sentence(city: city.name)
    }

    static func topStories(boost: [Topic: Double] = [:], now: Date = Date()) async -> (picked: [RankedNews], missing: [String]) {
        let feeds = Feed.all + [Feed.trending(.domestic), Feed.trending(.world)]
        let items = await withTaskGroup(of: [NewsItem].self) { group in
            for feed in feeds {
                group.addTask { await dataWithRetry(feed.url).map { RSSParser.parse($0, feed: feed) } ?? [] }
            }
            return await group.reduce(into: [NewsItem]()) { $0 += $1 }
        }
        let direct = Set(items.filter { $0.trendRank == nil }.map(\.outlet))
        var missing = Set(Feed.all.map(\.outlet)).subtracting(direct).sorted()
        if !items.contains(where: { $0.trendRank != nil }) { missing.append(Feed.trendingOutlet) }
        return (NewsRanker.pick(items, now: now, boost: boost), missing)
    }
}

@MainActor
@Observable
final class BriefingService {
    static let shared = BriefingService()

    private(set) var briefing: Briefing?
    private(set) var isWorking = false
    private(set) var notice = ""
    @ObservationIgnored private var task: Task<Void, Never>?

    private init() {
        if let data = try? Data(contentsOf: Self.cacheURL) {
            briefing = try? JSONDecoder().decode(Briefing.self, from: data)
        }
    }

    func start(opening: String? = nil) {
        stop()
        task = Task { await run(opening: opening) }
    }

    func stop() {
        task?.cancel()
        task = nil
        isWorking = false
        Butler.shared.stop()
    }

    /// 邊準備邊唸：天氣先出聲，新聞摘要好一則唸一則。
    private func run(opening: String?) async {
        isWorking = true
        notice = ""
        let butler = Butler.shared
        butler.enqueue(opening ?? "主人，\(Butler.hello())。為你播報今天的重點。")
        if let battery = BatteryMonitor.shared.dueReminder() { butler.enqueue(battery) }

        HabitStore.shared.learn { $0.used("briefing", at: Date()) }
        async let news = NewsClient.topStories(boost: HabitStore.shared.active.topicBoost)
        let place = await WeatherPlace.resolve()
        async let slots = WeatherAlertService.slots(for: place)
        let weather = await NewsClient.weather(place)
        let rain = RainPlanner.todaySentence(await slots, now: Date())
        guard !Task.isCancelled else { return }
        if let weather { butler.enqueue(weather) }
        if let rain { butler.enqueue(rain) }
        if let schedule = PersonalData.schedule(daysAhead: 0) { butler.enqueue(schedule) }
        if let due = LedgerStore.shared.snapshot?.dueSoonSentence(now: Date()) { butler.enqueue(due) }
        let (picked, missing) = await news
        guard !Task.isCancelled else { return }

        guard !picked.isEmpty else {
            readPrevious(weather: weather)
            isWorking = false
            return
        }

        var fresh = Briefing(date: Date(), weather: weather, stories: [], missing: missing)
        briefing = fresh
        butler.enqueue("今天有 \(picked.count) 則重點新聞。")
        for (index, ranked) in picked.enumerated() {
            let summary = await SummaryStore.shared.summary(for: ranked.item)
            guard !Task.isCancelled else { return }
            fresh.stories.append(Story(title: ranked.item.title, summary: summary, outlets: ranked.outlets,
                                       region: ranked.item.region, link: ranked.item.link, date: ranked.item.date))
            briefing = fresh
            butler.enqueue("第 \(index + 1) 則，\(ranked.item.region.rawValue)。\(summary)")
        }
        butler.enqueue("以上是今天的晨報，祝主人有美好的一天。")
        if !missing.isEmpty { notice = "這次抓不到：\(missing.joined(separator: "、"))" }
        if let data = try? JSONEncoder().encode(fresh) {
            try? data.write(to: Self.cacheURL, options: .atomic)
        }
        isWorking = false
    }

    private func readPrevious(weather: String?) {
        let butler = Butler.shared
        guard let old = briefing, !old.stories.isEmpty else {
            notice = "抓不到新聞，請檢查網路。"
            butler.enqueue(notice)
            return
        }
        let style = Date.FormatStyle(locale: Locale(identifier: "zh_TW")).month().day().hour().minute()
        notice = "現在抓不到新聞，以下是 \(old.date.formatted(style)) 的晨報。"
        butler.enqueue(notice)
        for story in old.stories { butler.enqueue(story.summary) }
    }

    private static var cacheURL: URL {
        URL.applicationSupportDirectory.appending(path: "briefing.json")
    }
}
