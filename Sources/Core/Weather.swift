import Foundation

struct City: Identifiable, Hashable, Sendable {
    let name: String
    let latitude: Double
    let longitude: Double
    var id: String { name }

    static let all: [City] = [
        .init(name: "台北", latitude: 25.04, longitude: 121.56), .init(name: "新北", latitude: 25.01, longitude: 121.46),
        .init(name: "基隆", latitude: 25.13, longitude: 121.74), .init(name: "桃園", latitude: 24.99, longitude: 121.30),
        .init(name: "新竹", latitude: 24.80, longitude: 120.97), .init(name: "苗栗", latitude: 24.56, longitude: 120.82),
        .init(name: "台中", latitude: 24.15, longitude: 120.67), .init(name: "彰化", latitude: 24.08, longitude: 120.54),
        .init(name: "南投", latitude: 23.91, longitude: 120.68), .init(name: "雲林", latitude: 23.71, longitude: 120.54),
        .init(name: "嘉義", latitude: 23.48, longitude: 120.45), .init(name: "台南", latitude: 22.99, longitude: 120.21),
        .init(name: "高雄", latitude: 22.63, longitude: 120.30), .init(name: "屏東", latitude: 22.67, longitude: 120.49),
        .init(name: "宜蘭", latitude: 24.76, longitude: 121.75), .init(name: "花蓮", latitude: 23.98, longitude: 121.60),
        .init(name: "台東", latitude: 22.76, longitude: 121.14), .init(name: "澎湖", latitude: 23.57, longitude: 119.58),
        .init(name: "金門", latitude: 24.43, longitude: 118.32), .init(name: "馬祖", latitude: 26.16, longitude: 119.95),
    ]

    static func named(_ name: String) -> City { all.first { $0.name == name } ?? all[0] }
}

struct Forecast: Decodable, Sendable {
    struct Daily: Decodable, Sendable {
        let weather_code: [Int]
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
        let precipitation_probability_max: [Int?]
    }
    let daily: Daily

    func sentence(city: String) -> String? {
        guard let code = daily.weather_code.first, let high = daily.temperature_2m_max.first,
              let low = daily.temperature_2m_min.first else { return nil }
        var text = "\(city)今天\(Self.describe(code))，氣溫 \(Int(low.rounded())) 到 \(Int(high.rounded())) 度"
        if let rain = daily.precipitation_probability_max.first ?? nil {
            text += "，降雨機率 \(rain)%"
            if rain >= 50 { text += "，記得帶傘" }
        }
        return text + "。"
    }

    /// WMO 天氣代碼
    static func describe(_ code: Int) -> String {
        switch code {
        case 0: "晴朗"
        case 1, 2: "晴時多雲"
        case 3: "陰天"
        case 45, 48: "有霧"
        case 51...57: "有毛毛雨"
        case 61...67: "有雨"
        case 71...77, 85, 86: "可能下雪"
        case 80...82: "有陣雨"
        case 95...99: "有雷雨"
        default: "天氣多變"
        }
    }

    static func url(for city: City) -> URL {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            .init(name: "latitude", value: "\(city.latitude)"), .init(name: "longitude", value: "\(city.longitude)"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "Asia/Taipei"), .init(name: "forecast_days", value: "1"),
        ]
        return parts.url!
    }
}
