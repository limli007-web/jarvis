import Foundation

/// 「今日」頁的起床鬧鐘。
struct WakeAlarm: Equatable {
    let time: String
    /// 選好了但還沒按「更新鬧鐘」的時間；沒有就是 nil。
    let pending: String?

    /// registered 是系統已登記的時間，picked 是設定頁選擇器的時間，單位都是當天第幾分鐘。
    init(isRegistered: Bool, registered: Int?, picked: Int) {
        guard isRegistered, let registered else {
            time = isRegistered ? "已開啟" : "未開啟"
            pending = nil
            return
        }
        time = ClockText.format(registered)
        pending = registered == picked ? nil : ClockText.format(picked)
    }
}
