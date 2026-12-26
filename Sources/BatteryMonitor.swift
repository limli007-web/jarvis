import UIKit

/// app 執行時監看電量。app 關閉時 iOS 不允許監看，改由捷徑自動化觸發 BatteryReminderIntent。
@MainActor
final class BatteryMonitor {
    static let shared = BatteryMonitor()
    private static let remindedKey = "batteryReminded"
    private var tokens: [NSObjectProtocol] = []

    func start() {
        guard tokens.isEmpty else { return check() }
        UIDevice.current.isBatteryMonitoringEnabled = true
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in BatteryMonitor.shared.check() }
            })
        }
        check()
    }

    var percent: Int? {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        return level < 0 ? nil : Int((level * 100).rounded())
    }

    var isCharging: Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return [.charging, .full].contains(UIDevice.current.batteryState)
    }

    private func check() {
        // 正在聽主人說話就先不提醒，下次電量變動再判斷。
        guard !Butler.shared.isListening else { return }
        if let sentence = dueReminder() { Butler.shared.enqueue(sentence) }
    }

    /// 該提醒時回傳要說的話，並記下已提醒過。
    func dueReminder() -> String? {
        var rule = BatteryRule(hasReminded: UserDefaults.standard.bool(forKey: Self.remindedKey))
        let due = rule.shouldRemind(percent: percent, isCharging: isCharging)
        UserDefaults.standard.set(rule.hasReminded, forKey: Self.remindedKey)
        guard due, let percent else { return nil }
        return BatteryRule.sentence(percent: percent)
    }

    /// 捷徑自動化已經判斷過電量，所以一定會說。
    func remindNow() async {
        guard !Butler.shared.isListening else { return }
        UserDefaults.standard.set(true, forKey: Self.remindedKey)
        Butler.shared.enqueue(percent.map(BatteryRule.sentence) ?? "主人，手機電量偏低，記得幫我充電喔。")
        await Butler.shared.waitUntilQuiet()
    }
}
