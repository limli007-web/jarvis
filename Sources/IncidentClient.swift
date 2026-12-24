import CoreLocation
import Foundation

/// 同時查所有公開來源；任何一個失敗都不影響其他來源。
enum IncidentClient {
    static func alerts(now: Date = Date()) async -> [OfficialAlert]? {
        let url = URL(string: "https://alerts.ncdr.nat.gov.tw/JSONAtomFeed.ashx")!
        guard let data = try? await NewsClient.data(url),
              let feed = try? JSONDecoder().decode(OfficialAlert.Feed.self, from: data) else { return nil }
        return feed.entry.filter { $0.isActive(now) }
    }

    static func report(_ query: IncidentQuery, now: Date = Date()) async -> IncidentReport {
        let place = await WeatherPlace.resolve()
        let county = query.county ?? County.find(in: place.name) ?? place.name
        var report = IncidentReport(query: query, county: county, checkedAt: now)

        async let fireResult = Self.dispatches(county)
        async let roadResult = Self.roadEvents()
        async let alertResult = Self.alerts(now: now)
        async let newsResult = Self.news(query, county: county)

        let (list, status) = await fireResult
        report.fire = status
        report.dispatches = Array(IncidentReport.relevant(list, query: query, now: now).prefix(8))
        if let events = await roadResult {
            report.road = .ok
            // 問的是別的縣市時，「附近」沒有意義，改用地名比對。
            let here = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            report.roads = Array((County.find(in: place.name) == county
                ? RoadEvent.nearby(events, place: here, now: now)
                : events.filter { County.normalize(($0.comment ?? "") + ($0.areaNm ?? "")).contains(county.prefix(2)) }).prefix(5))
        }
        if let active = await alertResult {
            report.alert = .ok
            report.alerts = Array(active.filter { $0.concerns(county) }.prefix(5))
        }
        if let items = await newsResult {
            report.newsStatus = .ok
            report.news = Array(items.filter { now.timeIntervalSince($0.date) < 12 * 3600 && query.isRelevant($0.title)
                && !County.isElsewhere($0.title, from: county) }.sorted { $0.date > $1.date }.prefix(5))
        }
        return report
    }

    private static func dispatches(_ county: String) async -> ([Dispatch], IncidentReport.Status) {
        guard let source = FireSource.named(county), source.isReadable else { return ([], .linkOnly) }
        guard let data = try? await NewsClient.data(source.url) else { return ([], .failed) }
        let html = String(decoding: data, as: UTF8.self)
        let found = DispatchParser.parse(html)
        // 有表頭但沒有案件是「目前沒有案件」；連表頭都沒有代表網站改版。
        return (found, found.isEmpty && !html.contains("地點") ? .failed : .ok)
    }

    private static func roadEvents() async -> [RoadEvent]? {
        let url = URL(string: "https://rtr.pbs.gov.tw/NMP103_PbsWS/resources/roadData/opendata")!
        guard let data = try? await NewsClient.data(url) else { return nil }
        return try? JSONDecoder().decode(RoadEvent.Page.self, from: data).result
    }

    private static func news(_ query: IncidentQuery, county: String) async -> [NewsItem]? {
        let feed = Feed(outlet: Feed.trendingOutlet, region: .domestic, url: query.searchURL(county: county))
        guard let data = try? await NewsClient.data(feed.url) else { return nil }
        return RSSParser.parse(data, feed: feed)
    }
}
