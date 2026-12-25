import CoreLocation
import Foundation

/// 消防局公開的一筆即時出勤。
struct Dispatch: Equatable, Identifiable {
    let time: Date
    let type: String
    let detail: String
    let place: String
    let units: [String]
    let state: String

    var id: String { "\(time.timeIntervalSince1970)\(place)\(type)" }
    var isFire: Bool { (type + detail).contains("火") || type.contains("災害搶救") }
}

struct FireSource {
    let county: String
    let url: URL
    /// false：網站格式讀不到或不希望程式讀取，只提供連結。
    let isReadable: Bool

    static let all: [FireSource] = [
        ("桃園市", "https://www.tyfd.gov.tw/cht/index.php?act=caselist", true),
        ("高雄市", "https://119dts.fdkc.gov.tw/DTS/caselist/html", true),
        ("台中市", "https://www.fire.taichung.gov.tw/caselist/index.asp?Parser=99,8,226", true),
        ("彰化縣", "https://www.chfd.gov.tw/RealInfo/index.aspx?Parser=99,3,29", true),
        ("南投縣", "https://www.ntfd.gov.tw/index.php?act=caselist", true),
        ("屏東縣", "https://ptloc119.ptfire.gov.tw/DTS/caselist/html", true),
        ("澎湖縣", "https://119dts.phfd.gov.tw/DTS/caselist/html", true),
        ("宜蘭縣", "https://nfa119.e-land.gov.tw/DTS/caselist/html", true),
        ("新竹市", "https://119.hcfd.gov.tw/DTS/caselist/html", true),
        ("台東縣", "https://dt.ttfd.gov.tw/DTS/caselist/html", true),
        ("基隆市", "https://klc-dt.klfd.klcg.gov.tw/DTS/caselist/html", true),
        ("雲林縣", "https://119.ylfire.gov.tw/DTS/caselist/html", true),
        ("苗栗縣", "https://119mlfire.mlfd.gov.tw/DTS/caselist/html", true),
        ("台南市", "https://119dts.tncfd.gov.tw/DTS/caselist/html", false),
        ("台北市", "https://service119.tfd.gov.tw/service119/accCase", false),
        ("新北市", "https://e.ntpc.gov.tw/", false),
        ("新竹縣", "https://fire.hsinchu.gov.tw/cht/index.php?code=list&ids=262", false),
        ("嘉義縣", "https://cycfb.cyhg.gov.tw/DisasterPrevent.aspx?n=5F10482409025004&sms=ED4E0CDDC2EA92E6", false),
        ("嘉義市", "https://cyfd.chiayi.gov.tw/DisasterPrevent.aspx?n=12579&sms=0", false),
    ].map { FireSource(county: $0.0, url: URL(string: $0.1)!, isReadable: $0.2) }

    static func named(_ county: String) -> FireSource? { all.first { $0.county == county } }
}

enum DispatchParser {
    /// 各縣市版面不同，但欄位名稱一致，所以依欄位名稱取值，不綁死某個版面。
    static func parse(_ html: String) -> [Dispatch] {
        var clean = html
        for pattern in ["<!--[\\s\\S]*?-->", "<script[\\s\\S]*?</script>", "<style[\\s\\S]*?</style>",
                        "<button[\\s\\S]*?</button>", "<div class=\"modal[\\s\\S]*?</iframe>[\\s\\S]*?</div>[\\s\\S]*?</div>",
                        "<span class=\"sr-only\">[\\s\\S]*?</span>"] {
            clean = clean.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        var header: [String] = []
        var found: [Dispatch] = []
        let rows = clean.replacingOccurrences(of: "<(tr|li|div class=\"tr\")(?=[\\s>])", with: "\u{1}<$1", options: .regularExpression)
            .split(separator: "\u{1}").map(String.init)
        for row in rows where row.contains("<td") || row.contains("<th") || row.contains("data-th") || row.contains("class=\"title\"") {
            var fields: [String: String] = [:]
            let labelled = TextTools.matches("data-th=\"([^\"]*)\"[^>]*>([\\s\\S]*?)(?=<(?:span|td|div)[^>]*data-th=|</li>|</tr>|$)", in: row)
                + TextTools.matches("<span class=\"title\">([^<]*)</span>([\\s\\S]*?)</div>", in: row)
            if !labelled.isEmpty {
                for match in labelled { fields[label(match[1])] = TextTools.stripHTML(match[2]) }
            } else {
                let cells = TextTools.matches("<t[dh][^>]*>([\\s\\S]*?)</t[dh]>", in: row).map { TextTools.stripHTML($0[1]) }
                if cells.contains(where: { $0.contains("地點") }) { header = cells.map(label); continue }
                for (name, value) in zip(header, cells) { fields[name] = value }
            }
            guard let time = fields["時間"].flatMap(date), let place = fields["地點"], !place.isEmpty else { continue }
            let units = (fields["分隊"] ?? "").split(whereSeparator: { ",，、 ".contains($0) }).map(String.init)
            found.append(Dispatch(time: time, type: fields["案類"] ?? "", detail: fields["案別"] ?? "",
                                  place: place, units: units, state: fields["狀況"] ?? ""))
        }
        return found.sorted { $0.time > $1.time }
    }

    private static func label(_ raw: String) -> String {
        for (key, name) in [("時間", "時間"), ("受理", "時間"), ("地點", "地點"), ("案別", "案別"), ("案類", "案類"),
                            ("分隊", "分隊"), ("狀況", "狀況"), ("狀態", "狀況")] where raw.contains(key) { return name }
        return raw
    }

    static func date(_ text: String) -> Date? {
        guard let match = TextTools.matches("(20[0-9]{2})[-/]([0-9]{1,2})[-/]([0-9]{1,2}) +([0-9]{1,2}):([0-9]{2})", in: text).first
        else { return nil }
        let parts = match.dropFirst().compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4]))
    }
}

/// 警察廣播電臺的即時路況。
struct RoadEvent: Decodable, Identifiable, Equatable {
    struct Page: Decodable { let result: [RoadEvent] }

    let UID: String
    let roadtype: String?
    let areaNm: String?
    let road: String?
    let comment: String?
    let happendate: String?
    let happentime: String?
    let x1: String?
    let y1: String?

    var id: String { UID }
    var time: Date? { DispatchParser.date("\(happendate ?? "") \(happentime ?? "")") }

    func distance(from place: CLLocationCoordinate2D) -> Double? {
        guard let x = x1.flatMap(Double.init), let y = y1.flatMap(Double.init), x > 100, y > 20 else { return nil }
        return CLLocation(latitude: y, longitude: x)
            .distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
    }

    /// 施工和例行管制不是突發狀況。
    static func nearby(_ events: [RoadEvent], place: CLLocationCoordinate2D, now: Date, radius: Double = 8000) -> [RoadEvent] {
        events.filter { event in
            guard let type = event.roadtype, !type.contains("施工"), !type.contains("管制"),
                  let time = event.time, now.timeIntervalSince(time) < 3 * 3600,
                  let distance = event.distance(from: place) else { return false }
            return distance <= radius
        }.sorted { ($0.time ?? .distantPast) > ($1.time ?? .distantPast) }
    }
}

/// 國家災害防救科技中心彙整的官方示警。
struct OfficialAlert: Decodable, Identifiable, Equatable {
    struct Feed: Decodable { let entry: [OfficialAlert] }
    private struct Author: Decodable { let name: String }
    private struct Body: Decodable {
        let text: String
        enum CodingKeys: String, CodingKey { case text = "#text" }
    }
    private enum Keys: String, CodingKey { case id, title, author, summary, status, msgType, expires }

    let id: String
    let title: String
    let agency: String
    let summary: String
    let isActual: Bool
    let expires: Date?

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        id = try box.decode(String.self, forKey: .id)
        title = try box.decode(String.self, forKey: .title)
        agency = (try? box.decode(Author.self, forKey: .author).name) ?? ""
        summary = (try? box.decode(Body.self, forKey: .summary).text) ?? ""
        isActual = (try? box.decode(String.self, forKey: .status)) == "Actual"
            && (try? box.decode(String.self, forKey: .msgType)) != "Cancel"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "yyyy/M/d a hh:mm:ss"
        expires = (try? box.decode(String.self, forKey: .expires)).flatMap(formatter.date)
    }

    func isActive(_ now: Date) -> Bool { isActual && (expires.map { $0 > now } ?? false) }

    var isWeather: Bool {
        ["降雨", "大雨", "豪雨", "雷雨", "颱風", "淹水", "強風", "低溫", "降雪", "雪"].contains(where: title.contains)
    }

    /// 縣市可能寫成「臺中市」「台中」，先統一再比對。
    func concerns(_ county: String) -> Bool {
        let name = County.normalize(county)
        guard name.count >= 2 else { return false }
        return County.normalize(summary + title).contains(name.prefix(2))
    }
}

enum County {
    static let names = ["台北市", "新北市", "桃園市", "台中市", "台南市", "高雄市", "基隆市", "新竹市", "新竹縣", "苗栗縣",
                        "彰化縣", "南投縣", "雲林縣", "嘉義市", "嘉義縣", "屏東縣", "宜蘭縣", "花蓮縣", "台東縣",
                        "澎湖縣", "金門縣", "連江縣"]

    static func normalize(_ text: String) -> String { text.replacingOccurrences(of: "臺", with: "台") }

    /// 標題點名了別的縣市、又沒提到這裡，就是別處的事。
    static func isElsewhere(_ text: String, from county: String) -> Bool {
        let text = normalize(text)
        guard !text.contains(county.prefix(2)) else { return false }
        return names.contains { text.contains($0.prefix(2)) }
    }

    /// 先找全名，再找簡稱；「新竹」「嘉義」有市也有縣，簡稱時取市。
    static func find(in text: String) -> String? {
        let text = normalize(text)
        return names.first(where: text.contains) ?? names.first { text.contains($0.prefix(2)) }
    }
}

struct IncidentQuery: Equatable {
    enum Kind { case fire, traffic, other }

    let text: String
    let county: String?
    let kind: Kind

    private static let fire = ["濃煙", "冒煙", "黑煙", "失火", "起火", "火災", "火警", "燒起來", "爆炸", "消防車"]
    private static let traffic = ["車禍", "追撞", "塞車", "封路", "警車"]
    private static let other = ["救護車", "淹水", "停電", "地震", "瓦斯味", "事故", "出事", "巨響", "警報"]
    private static let cues = ["看到", "聽到", "看見", "聽見", "附近", "這邊", "那邊", "這裡", "那裡", "哪", "怎麼了", "發生",
                               "冒", "查", "好多", "有人", "外面", "起來"]

    init(_ text: String) {
        self.text = text
        county = County.find(in: text)
        kind = Self.fire.contains(where: text.contains) ? .fire
            : Self.traffic.contains(where: text.contains) ? .traffic : .other
    }

    static func mentions(_ text: String) -> Bool { (fire + traffic + other).contains(where: text.contains) }

    /// 「火災險怎麼買」這類一般問題不算事故。
    static func isIncident(_ text: String) -> Bool {
        guard text.count <= 40 else { return false }
        if ["附近發生什麼", "附近怎麼了", "外面怎麼了", "發生什麼事"].contains(where: text.contains) { return true }
        guard (fire + traffic + other).contains(where: text.contains), !text.contains("險"), !text.contains("為什麼會") else { return false }
        return cues.contains(where: text.contains) || County.find(in: text) != nil
    }

    var searchWords: String {
        switch kind {
        case .fire: "(火警 OR 火災 OR 濃煙 OR 爆炸)"
        case .traffic: "(車禍 OR 事故 OR 追撞)"
        case .other: "(事故 OR 意外 OR 停電 OR 淹水 OR 火警)"
        }
    }

    /// 搜尋引擎會混進無關報導，標題真的提到事故才算。
    func isRelevant(_ title: String) -> Bool {
        let words = switch kind {
        case .fire: ["火", "濃煙", "黑煙", "燒", "爆"]
        case .traffic: ["車禍", "事故", "撞", "翻車", "封閉", "回堵"]
        case .other: ["事故", "意外", "火警", "火災", "爆炸", "停電", "淹水", "撞", "傷", "地震", "外洩"]
        }
        return words.contains(where: title.contains) 
            && !["火鍋", "煙火", "演練", "演習", "模擬", "宣導"].contains(where: title.contains)
    }

    func searchURL(county: String) -> URL {
        var parts = URLComponents(string: "https://news.google.com/rss/search")!
        parts.queryItems = [.init(name: "q", value: "\(county) \(searchWords) when:1d"), .init(name: "hl", value: "zh-TW"),
                            .init(name: "gl", value: "TW"), .init(name: "ceid", value: "TW:zh-Hant")]
        return parts.url!
    }
}

struct IncidentReport {
    enum Status { case ok, failed, linkOnly }

    let query: IncidentQuery
    let county: String
    let checkedAt: Date
    var dispatches: [Dispatch] = []
    var roads: [RoadEvent] = []
    var alerts: [OfficialAlert] = []
    var news: [NewsItem] = []
    var fire: Status = .failed
    var road: Status = .failed
    var alert: Status = .failed
    var newsStatus: Status = .failed

    /// 地點有對上的排前面；看到煙火時只看火災與搶救。
    static func relevant(_ dispatches: [Dispatch], query: IncidentQuery, now: Date) -> [Dispatch] {
        let words = TextTools.bigrams(County.normalize(query.text))
        let recent = dispatches.filter { now.timeIntervalSince($0.time) < 3 * 3600 && now.timeIntervalSince($0.time) > -600 }
        let matching = query.kind == .fire ? recent.filter(\.isFire)
            : query.kind == .traffic ? recent.filter { ($0.type + $0.detail).contains("車禍") || $0.type.contains("交通") } : recent
        func score(_ item: Dispatch) -> Int {
            let place = County.normalize(item.place).replacingOccurrences(of: "^.{2}[市縣]", with: "", options: .regularExpression)
            return words.intersection(TextTools.bigrams(place)).count
        }
        return matching.map { ($0, score($0)) }
            .sorted { ($0.1, $0.0.time) > ($1.1, $1.0.time) }.map(\.0)
    }

    /// 只陳述查到的事實，不推論是同一件事。
    func sentence() -> String {
        var parts: [String] = []
        if query.kind == .fire { parts.append("主人，如果你看到火或濃煙，請先遠離並打 119。") }
        switch fire {
        case .ok:
            if let first = dispatches.first {
                let clock = LedgerText.clock(first.time)
                let units = first.units.isEmpty ? "" : "，出動\(first.units[0])\(first.units.count > 1 ? "等 \(first.units.count) 個單位" : "")"
                parts.append("\(county)消防局 \(clock) 受理\(first.type)\(first.detail.isEmpty ? "" : "，\(first.detail)")，地點在\(first.place)\(units)。")
                if dispatches.count > 1 { parts.append("近三小時另有 \(dispatches.count - 1) 件類似案件。") }
            } else {
                parts.append("\(county)消防局近三小時沒有對應的公開出勤，但不代表沒事。")
            }
        case .linkOnly: parts.append("\(county)的消防出勤要開官方網頁查看。")
        case .failed: parts.append("目前連不上\(county)消防局的出勤資料。")
        }
        if let first = roads.first { parts.append("警廣路況：\(first.areaNm ?? "")，\((first.comment ?? "").prefix(60))。") }
        if let first = news.first { parts.append("相關新聞：\(first.title)。") }
        if let first = alerts.first { parts.append("官方示警：\(first.title)。") }
        return parts.joined()
    }
}
