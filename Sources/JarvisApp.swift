import SwiftData
import SwiftUI
import UserNotifications

@main
struct JarvisApp: App {
    init() {
        // 事故地址要用中文比對；手機是其他語言時，讓地圖資料也回中文（下次開啟生效）。
        if Locale.preferredLanguages.first?.hasPrefix("zh-Hant") != true { UserDefaults.standard.set(["zh-Hant-TW"], forKey: "AppleLanguages") }
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        // 被 iOS 因移動而喚醒時，要馬上接上定位才收得到更新。
        _ = HazardService.shared
    }

    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [MemoryItem.self, ExpenseEntry.self])
            .backgroundTask(.appRefresh(WeatherAlertService.taskID)) {
                await WeatherAlertService.scheduleBackgroundRefresh()
                await HazardService.shared.check(inBackground: true)
                _ = await WeatherAlertService.refresh(inBackground: true)
            }
    }
}
