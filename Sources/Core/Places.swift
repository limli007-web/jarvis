import CoreLocation
import Foundation
import MapKit

enum MapApp: String, CaseIterable, Identifiable {
    case apple = "Apple 地圖", google = "Google 地圖"

    static let key = "mapApp"
    static var preferred: MapApp { UserDefaults.standard.string(forKey: key).flatMap(MapApp.init) ?? .apple }
    var id: String { rawValue }

    /// 兩家都是官方公開的網址格式，不需要金鑰。
    func directions(to place: String) -> URL {
        switch self {
        case .apple: Self.url("https://maps.apple.com/", [("daddr", place)])
        case .google: Self.url("https://www.google.com/maps/dir/", [("api", "1"), ("destination", place)])
        }
    }

    func search(_ words: String, near center: CLLocationCoordinate2D? = nil) -> URL {
        switch self {
        case .apple:
            Self.url("https://maps.apple.com/", [("q", words)] + (center.map { [("sll", "\($0.latitude),\($0.longitude)")] } ?? []))
        case .google: Self.url("https://www.google.com/maps/search/", [("api", "1"), ("query", words)])
        }
    }

    private static func url(_ base: String, _ items: [(String, String)]) -> URL {
        var parts = URLComponents(string: base)!
        parts.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return parts.url!
    }
}

struct PlaceKind: Equatable {
    let name: String
    let words: [String]
    let categories: [MKPointOfInterestCategory]

    static let buildings = PlaceKind(name: "附近建築物", words: ["建築", "大樓", "地標", "有什麼地方", "有哪些地方", "有什麼店"], categories: [
        .museum, .library, .school, .university, .hospital, .hotel, .theater, .movieTheater, .stadium, .bank, .police, .fireStation,
        .postOffice, .publicTransport, .store, .nationalMonument, .landmark, .castle, .conventionCenter, .musicVenue])

    /// 比較長、比較明確的詞放前面，「停車場」才不會被別的詞搶走。
    static let all: [PlaceKind] = [
        .init(name: "停車場", words: ["停車場", "停車位", "停車"], categories: [.parking]),
        .init(name: "咖啡廳", words: ["咖啡"], categories: [.cafe]),
        .init(name: "餐廳", words: ["餐廳", "吃的", "吃飯", "美食", "小吃"], categories: [.restaurant]),
        .init(name: "便利商店", words: ["便利商店", "超商"], categories: []),
        .init(name: "加油站", words: ["加油站", "加油"], categories: [.gasStation]),
        .init(name: "充電站", words: ["充電站", "充電樁"], categories: [.evCharger]),
        .init(name: "廁所", words: ["廁所", "洗手間"], categories: [.restroom]),
        .init(name: "醫院", words: ["醫院", "診所", "急診"], categories: [.hospital]),
        .init(name: "藥局", words: ["藥局", "藥房"], categories: [.pharmacy]),
        .init(name: "提款機", words: ["提款機", "ATM", "atm"], categories: [.atm]),
        .init(name: "超市", words: ["超市", "賣場"], categories: [.foodMarket]),
        .init(name: "飯店", words: ["飯店", "旅館", "民宿"], categories: [.hotel]),
        .init(name: "公園", words: ["公園"], categories: [.park]),
        buildings,
    ]

    static func find(in text: String) -> PlaceKind? { all.first { $0.words.contains(where: text.contains) } }
}

enum PlaceRequest: Equatable {
    /// words 是要搜尋的詞；app 有值時直接用那個地圖 app 搜尋。
    case nearby(String, MapApp?)
    case navigate(String, MapApp?)

    static func parse(_ raw: String) -> PlaceRequest? {
        guard raw.count <= 40, !IncidentQuery.mentions(raw) else { return nil }
        var text = raw.trimmingCharacters(in: CharacterSet(charactersIn: "，,。？?！! \n"))
        var app: MapApp?
        for (pattern, found) in [("(?i)(?:用|在|開|打開)? ?google ?(?:地圖|maps?)(?:上|裡)? ?", MapApp.google),
                                 ("(?i)(?:用|在|開|打開)? ?(?:蘋果|apple) ?(?:地圖|maps?)(?:上|裡)? ?", .apple)] {
            if let range = text.range(of: pattern, options: .regularExpression) {
                app = found
                text.removeSubrange(range)
            }
        }
        // 只說「打開 Google 地圖」時交給開啟 app 的指令。
        guard !text.isEmpty else { return nil }

        let go = TextTools.matches("^(?:請|幫我|我要|我想)*(?:導航到|導航去|導航|帶我去|帶我到|開車去|開車到|怎麼去|怎麼到)(.{2,})$", in: text).first?[1]
            ?? TextTools.matches("^(.{2,})(?:怎麼去|怎麼走|要怎麼去)$", in: text).first?[1]
        let isNear = ["附近", "最近的", "這邊有", "這裡有", "周邊", "旁邊有"].contains(where: text.contains)
        if let go, !isNear { return .navigate(go.trimmingCharacters(in: .whitespaces), app) }

        let isAsking = isNear || app != nil || text.range(of: "^(?:請|幫我|我要|我想)*(?:找|搜尋|查|哪裡有|哪裡可以)", options: .regularExpression) != nil
        guard isAsking else { return nil }
        if let kind = PlaceKind.find(in: text) { return .nearby(kind.name, app) }
        // 不在清單裡的，例如「附近的書店」「用 Google 地圖找寵物店」。
        let tail = TextTools.matches("(?:附近|周邊|最近的)(?:有沒有|哪裡有|有什麼|的|有|找)?(.{2,12})$", in: text).first?[1]
            ?? (app == nil ? nil : TextTools.matches("^(?:請|幫我|我要|我想)*(?:找|搜尋|查)?(.{2,20})$", in: text).first?[1])
        guard let tail, !["新聞", "天氣", "事", "發生", "怎麼", "消息", "下雨"].contains(where: tail.contains) else { return nil }
        return .nearby(tail.trimmingCharacters(in: .whitespaces), app)
    }
}

struct Place: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double
    let distance: Double
    var phone: String?

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    static func == (a: Place, b: Place) -> Bool { a.id == b.id }
}

enum DistanceText {
    static func format(_ meters: Double) -> String {
        meters < 1000 ? "\(max(10, Int((meters / 10).rounded()) * 10)) 公尺" : "\((meters / 100).rounded() / 10) 公里"
    }
}
