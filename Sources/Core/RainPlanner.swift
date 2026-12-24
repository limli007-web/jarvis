import Foundation

struct HourSlot: Equatable {
    let start: Date
    let rain: Double
    let chance: Int
    let snow: Double
}

struct HourlyForecast: Decodable {
    struct Hourly: Decodable {
        let time: [Double]
        let precipitation: [Double?]
        let precipitation_probability: [Int?]
        let snowfall: [Double?]
    }
    let hourly: Hourly

    var slots: [HourSlot] {
        hourly.time.indices.map { index in
            func at<T>(_ list: [T?]) -> T? { index < list.count ? list[index] : nil }
            return HourSlot(start: Date(timeIntervalSince1970: hourly.time[index]),
                            rain: at(hourly.precipitation) ?? 0,
                            chance: at(hourly.precipitation_probability) ?? 0,
                            snow: at(hourly.snowfall) ?? 0)
        }
    }

    static func url(for city: City) -> URL {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            .init(name: "latitude", value: "\(city.latitude)"), .init(name: "longitude", value: "\(city.longitude)"),
            .init(name: "hourly", value: "precipitation,precipitation_probability,snowfall"),
            .init(name: "timezone", value: "auto"), .init(name: "timeformat", value: "unixtime"),
            .init(name: "forecast_days", value: "4"),
        ]
        return parts.url!
    }
}

struct WeatherAlert: Equatable {
    enum Kind: String { case rain, snow }
    let kind: Kind
    let start: Date
    /// nil 代表現在就通知。
    let fireAt: Date?
    let body: String

    var id: String { "\(kind.rawValue)-\(Int(start.timeIntervalSince1970))" }
}

/// 降雨：開始前 1 小時通知，最晚不少於 30 分鐘。降雪：提前一天。
enum RainPlanner {
    /// 雨量明顯且過半機率，或是機率很高的毛毛雨。
    static func isRainy(_ slot: HourSlot) -> Bool {
        (slot.rain >= 0.3 && slot.chance >= 50) || (slot.rain >= 0.1 && slot.chance >= 70)
    }

    /// 前兩小時都沒下雨，才算「開始下雨」。
    static func rainStarts(_ slots: [HourSlot], now: Date) -> [HourSlot] {
        slots.indices.compactMap { index in
            let slot = slots[index]
            guard isRainy(slot), slot.start > now,
                  !slots[max(0, index - 2)..<index].contains(where: isRainy) else { return nil }
            return slot
        }
    }

    static func plan(_ slots: [HourSlot], city: String, now: Date, calendar: Calendar = .current) -> [WeatherAlert] {
        var alerts: [WeatherAlert] = []
        for slot in rainStarts(slots, now: now) where slot.start < now.addingTimeInterval(48 * 3600) {
            let hour = calendar.component(.hour, from: slot.start)
            // 半夜的雨不吵人，早上晨報會說。
            guard (7..<23).contains(hour) else { continue }
            var fire = slot.start.addingTimeInterval(-3600)
            let wake = calendar.date(bySettingHour: 6, minute: 30, second: 0, of: slot.start)!
            if fire < wake { fire = wake }
            alerts.append(WeatherAlert(
                kind: .rain, start: slot.start, fireAt: fire > now ? fire : nil,
                body: "主人，\(city)大約 \(clock(slot.start, calendar)) 會開始下雨，降雨機率 \(slot.chance)%，記得帶傘。"))
        }
        // 半夜開始、早上還在下的雨，起床時補提醒。
        let started = Set(alerts.map(\.start))
        for (index, slot) in slots.enumerated() where index > 0 && isRainy(slot) && !started.contains(slot.start)
            && calendar.component(.hour, from: slot.start) == 7 && slot.start > now
            && slot.start < now.addingTimeInterval(48 * 3600) && slots[max(0, index - 2)..<index].contains(where: isRainy) {
            let fire = slot.start.addingTimeInterval(-1800)
            alerts.append(WeatherAlert(kind: .rain, start: slot.start, fireAt: fire > now ? fire : nil,
                                       body: "主人，\(city)早上還在下雨，降雨機率 \(slot.chance)%，出門記得帶傘。"))
        }
        if let snow = slots.first(where: { $0.snow >= 0.1 && $0.start > now }) {
            let fire = snow.start.addingTimeInterval(-86400)
            let day = dayWord(snow.start, now: now, calendar)
            alerts.append(WeatherAlert(
                kind: .snow, start: snow.start, fireAt: fire > now ? fire : nil,
                body: "主人，\(city)\(day) \(clock(snow.start, calendar)) 左右可能下雪，請先準備保暖衣物，並留意路面結冰。"))
        }
        return alerts
    }

    /// 晨報用的一句話。
    static func todaySentence(_ slots: [HourSlot], now: Date, calendar: Calendar = .current) -> String? {
        guard let first = rainStarts(slots, now: now).first(where: { calendar.isDate($0.start, inSameDayAs: now) })
        else { return nil }
        return "今天大約 \(clock(first.start, calendar)) 會開始下雨。"
    }

    private static func clock(_ date: Date, _ calendar: Calendar) -> String {
        String(format: "%d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }

    private static func dayWord(_ date: Date, now: Date, _ calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return ["今天", "明天", "後天"].indices.contains(days) ? ["今天", "明天", "後天"][days] : "\(days) 天後"
    }
}
