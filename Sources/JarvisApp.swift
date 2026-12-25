import SwiftData
import SwiftUI
import UserNotifications

@main
struct JarvisApp: App {
    init() {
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
