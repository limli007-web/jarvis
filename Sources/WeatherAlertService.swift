import BackgroundTasks
import Foundation
import UserNotifications

/// 每次更新都重排接下來 48 小時的降雨通知，預報變了通知也會跟著變。
@MainActor
enum WeatherAlertService {
    nonisolated static let taskID = "app.jarvis.weather-refresh"
    static let enabledKey = "weatherAlertsOn"
    private static let sentKey = "sentWeatherAlerts"
    private static let updatedKey = "weatherAlertsUpdatedAt"

    static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var lastUpdate: Date? { UserDefaults.standard.object(forKey: updatedKey) as? Date }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func slots(for city: City) async -> [HourSlot] {
        guard let data = await NewsClient.dataWithRetry(HourlyForecast.url(for: city)),
              let forecast = try? JSONDecoder().decode(HourlyForecast.self, from: data) else { return [] }
        return forecast.slots
    }

    /// 背景執行時不能重新定位，改用上一次的地點。
    @discardableResult
    static func refresh(inBackground: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard isOn else {
            await removePending(center)
            return true
        }
        let city = inBackground ? WeatherPlace.lastKnown : await WeatherPlace.resolve()
        async let official = IncidentClient.alerts()
        let slots = await slots(for: city)
        guard !slots.isEmpty else { return false }

        let now = Date()
        var sent = (UserDefaults.standard.dictionary(forKey: sentKey) as? [String: Double] ?? [:])
            .filter { now.timeIntervalSince1970 - $0.value < 3 * 86400 }
        await removePending(center)
        for alert in RainPlanner.plan(slots, city: city.name, now: now) {
            // 同一場雨的開始時間可能前後微調，三小時內算同一場，不重複通知。
            let start = alert.start.timeIntervalSince1970
            let duplicate = sent.contains { key, _ in
                key.hasPrefix(alert.kind.rawValue)
                    && abs((Double(key.split(separator: "-").last ?? "") ?? 0) - start) < (alert.kind == .snow ? 86400 : 10800)
            }
            if duplicate { continue }
            if alert.fireAt == nil { sent[alert.id] = now.timeIntervalSince1970 }
            await add(center, id: alert.id, title: alert.kind == .snow ? "降雪提醒" : "快下雨了", body: alert.body, at: alert.fireAt)
        }
        for item in (await official ?? []) where item.isWeather && item.concerns(city.name) && sent[item.id] == nil {
            sent[item.id] = now.timeIntervalSince1970
            await add(center, id: "official-\(item.id)", title: "\(item.agency)：\(item.title)",
                      body: String(item.summary.prefix(150)), at: nil)
        }
        UserDefaults.standard.set(sent, forKey: sentKey)
        UserDefaults.standard.set(now, forKey: updatedKey)
        return true
    }

    /// iOS 自己決定何時執行，不保證準時；要準時請用捷徑自動化。
    static func scheduleBackgroundRefresh() {
        guard isOn || HazardService.isOn else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func removePending(_ center: UNUserNotificationCenter) async {
        let ids = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix("rain-") || $0.hasPrefix("snow-") }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    private static func add(_ center: UNUserNotificationCenter, id: String, title: String, body: String, at date: Date?) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = date.map {
            UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: $0), repeats: false)
        }
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

/// app 開著時也要顯示通知橫幅。
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    /// 點事故通知時，直接打開那起事故的查詢頁。
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["incident"] as? String else { return }
        await MainActor.run { Router.shared.incident = IncidentRequest(text: text) }
    }
}
