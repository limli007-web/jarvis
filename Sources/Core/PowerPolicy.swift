import Foundation

enum BackgroundMode: String, CaseIterable, Identifiable {
    case off = "關閉", saver = "省電", active = "積極"

    static let key = "backgroundMode"
    static var current: BackgroundMode { UserDefaults.standard.string(forKey: key).flatMap(BackgroundMode.init) ?? .saver }
    var id: String { rawValue }

    var explanation: String {
        switch self {
        case .off: "關掉 app 後不做任何檢查。已排好的下雨提醒和鬧鐘仍會響。"
        case .saver: "離開上次檢查地點超過約 1.2 公里，且隔 5 分鐘以上才檢查。不持續開 GPS，平常建議用這個。"
        case .active: "移動約 500 公尺、隔 3 分鐘就檢查，提醒比較快，也比較耗電。開車、旅行時再用。"
        }
    }
}

struct PowerState: Equatable {
    /// 0 到 100；系統沒提供時是 nil。
    var percent: Int?
    var isCharging = false
    var isLowPowerMode = false

    /// 該優先保留電力的時候。
    var isTight: Bool { !isCharging && (isLowPowerMode || (percent ?? 100) < 20) }
}

/// 什麼時候值得花電檢查。全部是固定規則，方便測試和說明。
enum PowerPolicy {
    /// app 開著時，兩次檢查之間隔幾秒。沒移動時附近的情況變化慢，不用查那麼勤。
    static func foregroundInterval(_ power: PowerState, moved: Double?) -> TimeInterval {
        if power.isCharging { return 180 }
        let base: TimeInterval = (moved ?? 1000) >= 300 ? 180 : 480
        return power.isTight ? base * 2 : base
    }

    /// 背景被喚醒時要不要真的查事故。
    static func shouldCheckHazards(_ mode: BackgroundMode, _ power: PowerState, elapsed: TimeInterval?, moved: Double?) -> Bool {
        guard mode != .off else { return false }
        guard let elapsed, elapsed >= 0 else { return true }
        let moved = moved ?? 0
        if power.isTight { return elapsed >= 3600 || (moved >= 3000 && elapsed >= 900) }
        if moved >= (mode == .active ? 500 : 1200) { return elapsed >= (mode == .active ? 180 : 300) }
        return elapsed >= (mode == .active ? 600 : 1200)
    }

    /// 每次都會排好 48 小時的雨，預報每小時才更新，不用每次喚醒都抓。
    static func shouldUpdateWeather(_ mode: BackgroundMode, _ power: PowerState, elapsed: TimeInterval?, moved: Double?) -> Bool {
        guard mode != .off else { return false }
        guard let elapsed, elapsed >= 0 else { return true }
        if power.isTight { return elapsed >= 4 * 3600 }
        if (moved ?? 0) >= 10000 { return elapsed >= 1800 }
        return elapsed >= (mode == .active || power.isCharging ? 3600 : 2 * 3600)
    }

    /// 跟 iOS 預約下一次喚醒最早要等多久。
    static func refreshDelay(_ mode: BackgroundMode, _ power: PowerState, hour: Int) -> TimeInterval {
        if power.isTight { return 2 * 3600 }
        if hour >= 23 || hour < 5 { return 2 * 3600 }
        return mode == .active ? 900 : 1800
    }

    /// 起床前兩個半小時起，接著電源時先把新聞摘要做好。
    static func preparationTime(wakeMinutes: Int, now: Date, calendar: Calendar = .current) -> Date {
        let minutes = (wakeMinutes - 150 + 1440) % 1440
        return calendar.nextDate(after: now, matching: DateComponents(hour: minutes / 60, minute: minutes % 60), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(6 * 3600)
    }
}

/// 一次背景喚醒的紀錄，讓主人自己看得到到底有沒有運行、花了多久。
struct BackgroundRun: Codable, Identifiable, Equatable {
    let date: Date
    let source: String
    let seconds: Double
    let result: String
    var id: Date { date }

    static func trimmed(_ runs: [BackgroundRun], now: Date) -> [BackgroundRun] {
        Array(runs.filter { now.timeIntervalSince($0.date) < 7 * 86400 }.suffix(200))
    }

    static func summary(_ runs: [BackgroundRun], now: Date) -> String {
        let recent = runs.filter { now.timeIntervalSince($0.date) < 86400 }
        guard !recent.isEmpty else { return "還沒有紀錄" }
        return "\(recent.count) 次，共 \(Int(recent.map(\.seconds).reduce(0, +).rounded(.up))) 秒"
    }
}
