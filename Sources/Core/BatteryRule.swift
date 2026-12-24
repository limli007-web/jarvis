import Foundation

/// 低於 40% 且沒在充電時提醒一次；充電或回到 40% 以上才會重新計算。
struct BatteryRule {
    static let threshold = 40
    var hasReminded = false

    /// percent 為 nil 代表系統沒有提供電量。
    mutating func shouldRemind(percent: Int?, isCharging: Bool) -> Bool {
        guard let percent else { return false }
        guard percent < Self.threshold, !isCharging else {
            hasReminded = false
            return false
        }
        defer { hasReminded = true }
        return !hasReminded
    }

    static func sentence(percent: Int) -> String {
        "主人，手機電量剩下 \(percent)%，記得幫我充電喔。"
    }
}
