import SwiftData
import SwiftUI
import UserNotifications

@main
struct JarvisApp: App {
    init() { UNUserNotificationCenter.current().delegate = NotificationPresenter.shared }

    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [MemoryItem.self, ExpenseEntry.self])
            .backgroundTask(.appRefresh(WeatherAlertService.taskID)) {
                await WeatherAlertService.scheduleBackgroundRefresh()
                _ = await WeatherAlertService.refresh(inBackground: true)
            }
    }
}
