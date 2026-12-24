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

    static func weather(_ city: City) async -> String? {
        guard let data = try? await data(Forecast.url(for: city)),
              let forecast = try? JSONDecoder().decode(Forecast.self, from: data) else { return nil }
        return forecast.sentence(city: city.name)
    }

    static func topStories(now: Date = Date()) async -> (picked: [RankedNews], missing: [String]) {
        await withTaskGroup(of: (Feed, Bool, [NewsItem]).self) { group in
            let trends = [Feed.trending(.domestic), Feed.trending(.world)]
            for feed in Feed.all + trends {
                group.addTask {
                    let items = (try? await data(feed.url)).map { RSSParser.parse($0, feed: feed) } ?? []
                    return (feed, feed.outlet == trends[0].outlet, items)
                }
            }
            var items: [NewsItem] = []
            var trending: [Region: [String]] = [:]
            for await (feed, isTrend, found) in group {
                if isTrend { trending[feed.region] = found.map(\.title) } else { items += found }
            }
            let outlets = Set(items.map(\.outlet))
            let missing = Set(Feed.all.map(\.outlet)).subtracting(outlets).sorted()
            return (NewsRanker.pick(items, trending: trending, now: now), missing)
        }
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

    func start(city: City, opening: String? = nil) {
        stop()
        task = Task { await run(city: city, opening: opening) }
    }

    func stop() {
        task?.cancel()
        task = nil
        isWorking = false
        Butler.shared.stop()
    }

    /// 邊準備邊唸：天氣先出聲，新聞摘要好一則唸一則。
    private func run(city: City, opening: String?) async {
        isWorking = true
        notice = ""
        let butler = Butler.shared
        if let opening { butler.enqueue(opening) }

        async let news = NewsClient.topStories()
        let weather = await NewsClient.weather(city)
        guard !Task.isCancelled else { return }
        if let weather { butler.enqueue(weather) }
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
            let summary = await LocalModel.summarize(ranked.item)
            guard !Task.isCancelled else { return }
            fresh.stories.append(Story(title: ranked.item.title, summary: summary, outlets: ranked.outlets,
                                       region: ranked.item.region, link: ranked.item.link, date: ranked.item.date))
            briefing = fresh
            butler.enqueue("第 \(index + 1) 則，\(ranked.item.region.rawValue)。\(summary)")
        }
        butler.enqueue("以上是今天的晨報。")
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
