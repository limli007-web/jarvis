import Foundation
import UIKit
import Vision

/// 截圖在手機上辨識，不上傳；只有關鍵字會送到新聞搜尋。
enum PostChecker {
    static func read(_ image: Data) async throws -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: "zh-Hant"), Locale.Language(identifier: "en-US")]
        request.usesLanguageCorrection = true
        return try await request.perform(on: image).compactMap { $0.topCandidates(1).first?.string }
    }

    static func check(_ post: Post, keywords given: [String] = [], now: Date = Date()) async -> PostCheck {
        var result = PostCheck(post: post)
        // 主人自己改過關鍵字，就完全照他的。
        let district = given.isEmpty ? post.district : nil
        result.keywords = given.isEmpty ? await LocalModel.keywords(for: post) : given
        if let district, !result.keywords.contains(where: { $0.contains(district) }) { result.keywords.insert(district, at: min(1, result.keywords.count)) }
        result.summary = await LocalModel.summarize(post)

        // 貼文沒寫縣市就不猜是主人附近，免得拿別處的出勤來對。
        let county = County.find(in: post.text)
        result.county = county
        async let articles = news(result.keywords, days: post.isOld ? 60 : post.age == nil ? 7 : 2, now: now)
        async let checks = news(result.keywords + ["查核"], days: 365, now: now)
        async let active = IncidentClient.alerts(now: now)
        if let county, IncidentQuery.mentions(post.text), !post.isOld {
            let (list, status) = await IncidentClient.dispatches(county)
            result.fire = status
            result.dispatches = Array(PostCheck.nearby(list, post: post, now: now).prefix(3))
        }
        if let county {
            result.alerts = Array((await active ?? []).filter { $0.concerns(county) && post.text.contains($0.title) }.prefix(2))
        }
        let found = await articles
        result.newsWorked = found != nil
        let matched = PostCheck.matching(found ?? [], keywords: result.keywords, district: district)
        let doubted = PostCheck.matching(await checks ?? [], keywords: result.keywords, district: district) + matched
        var seen: Set<URL> = []
        result.factChecks = Array(doubted.filter { PostCheck.isFactCheck($0) && seen.insert($0.link).inserted }.prefix(3))
        result.news = Array(PostCheck.withoutReprints(matched.filter { !PostCheck.isFactCheck($0) }.sorted { $0.date > $1.date }).prefix(5))
        return result
    }

    private static func news(_ words: [String], days: Int, now: Date) async -> [NewsItem]? {
        guard !words.isEmpty else { return [] }
        var parts = URLComponents(string: "https://news.google.com/rss/search")!
        parts.queryItems = [.init(name: "q", value: words.joined(separator: " ") + " when:\(days)d"), .init(name: "hl", value: "zh-TW"),
                            .init(name: "gl", value: "TW"), .init(name: "ceid", value: "TW:zh-Hant")]
        let feed = Feed(outlet: Feed.trendingOutlet, region: .domestic, url: parts.url!)
        guard let data = await NewsClient.dataWithRetry(feed.url) else { return nil }
        return RSSParser.parse(data, feed: feed).filter { now.timeIntervalSince($0.date) < Double(days) * 86400 }
    }
}
