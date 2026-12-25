import CoreLocation
import Foundation

/// 附近值得避開的一起事故，已經有座標。
struct Hazard: Identifiable, Equatable {
    let id: String
    let what: String
    let place: String
    let time: Date
    let latitude: Double
    let longitude: Double
    let source: String
    /// 對不到路名、只知道和主人同一個行政區時，寫行政區名；這時座標不可用。
    var sharedDistrict: String?

    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }

    /// 只陳述公開資料寫的事，再建議避開；不預測影響範圍。
    func message(from here: CLLocation, isLive: Bool = true) -> String {
        if let sharedDistrict {
            return "主人，\(place)有\(what)，\(isLive ? "和你同在" : "和你上次位置同在")\(sharedDistrict)，確切距離不明。\(source) \(LedgerText.clock(time)) 通報，請先避開這一帶。"
        }
        let meters = location.distance(from: here)
        let side = meters < 200 ? "很靠近你的位置" : "在你\(isLive ? "" : "上次位置的")\(Self.direction(from: here.coordinate, to: location.coordinate))約 \(DistanceText.format(meters))"
        return "主人，\(place)有\(what)，\(side)。\(source) \(LedgerText.clock(time)) 通報，請先避開這一帶。"
    }

    static func direction(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> String {
        let east = (b.longitude - a.longitude) * cos(a.latitude * .pi / 180), north = b.latitude - a.latitude
        let degrees = (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return ["北方", "東北方", "東方", "東南方", "南方", "西南方", "西方", "西北方"][Int((degrees / 45).rounded()) % 8]
    }
}

/// 規則固定：什麼算重大、多近才提醒。寧可少吵，救護和小火警不提醒。
enum HazardRule {
    static let fireRadius = 2000.0
    static let roadRadius = 5000.0
    static let maxAge = 90 * 60.0

    private static let small = ["誤報", "謊報", "誤(", "雜草", "垃圾", "燃燒雜物", "煮食", "演習", "演練", "自動警報"]
    private static let serious = ["工廠", "住宅", "集合", "大樓", "高層", "倉庫", "倉儲", "市場", "商場", "醫院", "爆炸", "瓦斯", "化學", "建築"]
    private static let always = ["爆炸", "危害性化學", "瓦斯", "氣體", "油類管路"]
    private static let finished = ["返隊", "離院", "結案", "取消", "撲滅", "排除"]
    private static let road = ["火燒車", "翻覆", "翻車", "連環", "追撞", "封閉", "死亡", "爆炸", "坍方", "落石", "化學", "油罐"]

    static func isMajor(_ item: Dispatch, now: Date) -> Bool {
        let text = item.type + item.detail
        guard now.timeIntervalSince(item.time) < maxAge, now.timeIntervalSince(item.time) > -600,
              !finished.contains(where: item.state.contains), !small.contains(where: text.contains) else { return false }
        if always.contains(where: text.contains) { return true }
        return text.contains("火") && (item.units.count >= 2 || serious.contains(where: text.contains))
    }

    static func isMajor(_ event: RoadEvent, now: Date) -> Bool {
        let text = (event.comment ?? "") + (event.roadtype ?? "")
        guard let time = event.time, now.timeIntervalSince(time) < maxAge, now.timeIntervalSince(time) > -600,
              !["施工", "演習", "活動"].contains(where: text.contains), !finished.contains(where: text.contains) else { return false }
        return road.contains(where: text.contains)
    }

    /// 地址只對到行政區中心時，距離會差好幾公里；要對到同一條路才採用。
    static func isPrecise(_ found: String, for place: String) -> Bool {
        guard let road = road(in: place) else { return false }
        let found = County.normalize(found)
        return found.contains(road) && (district(in: place).map(found.contains) ?? true)
    }

    static func district(in place: String) -> String? {
        let rest = County.normalize(place).replacingOccurrences(of: "^.{2}[市縣]", with: "", options: .regularExpression)
        return TextTools.matches("^(\\p{Han}{1,3}?[區鄉鎮市])(?=.{2,}|$)", in: rest).first?[1]
    }

    /// 去掉縣市、鄉鎮區、村里後的第一個路名。
    static func road(in place: String) -> String? {
        let rest = County.normalize(place)
            .replacingOccurrences(of: "^.{2}[市縣]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^.{1,3}?[區鄉鎮市](?=.{2,})", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^.{1,3}?[村里](?=\\p{Han}{1,5}(?:路|街|大道))", with: "", options: .regularExpression)
        return TextTools.matches("^(\\p{Han}{1,6}?(?:大道|路|街))", in: rest).first?[1]
    }
}
