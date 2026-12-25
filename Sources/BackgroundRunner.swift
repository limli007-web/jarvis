import BackgroundTasks
import CoreLocation
import Observation
import UIKit

/// 所有背景喚醒都走這裡：先看電量和移動距離，再決定要不要做事。
@MainActor
@Observable
final class BackgroundRunner {
    static let shared = BackgroundRunner()
    nonisolated static let preparationID = "app.jarvis.prepare-briefing"

    private(set) var runs: [BackgroundRun] = []
    @ObservationIgnored private var isRunning = false

    private init() {
        if let data = try? Data(contentsOf: Self.file) { runs = (try? JSONDecoder().decode([BackgroundRun].self, from: data)) ?? [] }
    }

    static var power: PowerState {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        return PowerState(percent: BatteryMonitor.shared.percent, isCharging: BatteryMonitor.shared.isCharging,
                          isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    func run(_ source: String, at location: CLLocation? = nil) async {
        let mode = BackgroundMode.current
        guard mode != .off, !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        let start = Date(), power = Self.power, last = HazardService.lastCheck
        let moved = location.flatMap { here in last.map { here.distance(from: $0.location) } }
        var elapsed = last.map { start.timeIntervalSince($0.time) }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "noGap") { elapsed = nil }
        #endif

        var done: [String] = []
        if HazardService.isOn, PowerPolicy.shouldCheckHazards(mode, power, elapsed: elapsed, moved: moved) {
            if let location { await HazardService.shared.check(at: location, isLive: true) } else { await HazardService.shared.check(inBackground: true) }
            done.append("查事故")
        }
        let weatherAge = WeatherAlertService.lastUpdate.map { start.timeIntervalSince($0) }
        // iOS 每次大約只給 30 秒；事故查太久時，天氣留到下一次。
        if !Task.isCancelled, Date().timeIntervalSince(start) < 14, WeatherAlertService.isOn,
           PowerPolicy.shouldUpdateWeather(mode, power, elapsed: weatherAge, moved: moved) {
            done.append(await WeatherAlertService.refresh(inBackground: true) ? "更新天氣" : "天氣連線失敗")
        }
        // 沒做事的喚醒只花幾毫秒，除非是為了省電才略過，否則不記。
        if done.isEmpty, !power.isTight { return }
        record(source, start, done.isEmpty ? "為了省電略過" : done.joined(separator: "、"))
    }

    func record(_ source: String, _ start: Date, _ result: String) {
        runs = BackgroundRun.trimmed(runs + [BackgroundRun(date: start, source: source, seconds: Date().timeIntervalSince(start), result: result)], now: Date())
        if let data = try? JSONEncoder().encode(runs) { try? data.write(to: Self.file, options: .atomic) }
    }

    /// 進入背景時預約：短時間的檢查，以及只在充電時做的新聞整理。
    static func schedule() {
        let mode = BackgroundMode.current
        guard mode != .off else {
            BGTaskScheduler.shared.cancelAllTaskRequests()
            return
        }
        if WeatherAlertService.isOn || HazardService.isOn {
            let request = BGAppRefreshTaskRequest(identifier: WeatherAlertService.taskID)
            let delay = PowerPolicy.refreshDelay(mode, power, hour: Calendar.current.component(.hour, from: Date()))
            request.earliestBeginDate = Date().addingTimeInterval(delay)
            try? BGTaskScheduler.shared.submit(request)
        }
        let request = BGProcessingTaskRequest(identifier: preparationID)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = true
        let wake = UserDefaults.standard.object(forKey: "wakeMinutes") as? Int ?? 7 * 60
        request.earliestBeginDate = PowerPolicy.preparationTime(wakeMinutes: wake, now: Date())
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 一定要在 app 啟動完成前登記。
    nonisolated static func registerPreparation() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: preparationID, using: .main) { task in
            let work = Task { @MainActor in
                schedule()
                let isDone = await shared.prepareBriefing()
                task.setTaskCompleted(success: isDone)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    /// 摘要最耗運算，充電時先做；早上播報仍會抓最新新聞，同一則就直接用做好的摘要。
    func prepareBriefing() async -> Bool {
        let start = Date()
        let picked = await NewsClient.topStories(boost: HabitStore.shared.active.topicBoost).picked
        var count = 0
        for ranked in picked {
            guard !Task.isCancelled else { break }
            _ = await SummaryStore.shared.summary(for: ranked.item)
            count += 1
        }
        record("充電時整理", start, picked.isEmpty ? "抓不到新聞" : "先整理 \(count) 則新聞")
        return !picked.isEmpty && !Task.isCancelled
    }

    private static var file: URL { URL.applicationSupportDirectory.appending(path: "background.json") }
}

/// 做過的新聞摘要留兩天，同一則不用再請 AI 做一次。
@MainActor
final class SummaryStore {
    static let shared = SummaryStore()

    private struct Entry: Codable { let text: String; let date: Date }
    private var entries: [String: Entry] = [:]

    private init() {
        if let data = try? Data(contentsOf: Self.file) { entries = (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:] }
    }

    func summary(for item: NewsItem) async -> String {
        let key = item.link.absoluteString
        if let saved = entries[key] { return saved.text }
        let text = await LocalModel.summarize(item)
        // 模型沒成功時會退回原文，不要把退回的內容存起來。
        guard LocalModel.isAvailable, !Task.isCancelled, text != item.title, text != TextTools.leadingSentences(item.body) else { return text }
        entries[key] = Entry(text: text, date: Date())
        entries = entries.filter { $0.value.date.timeIntervalSinceNow > -2 * 86400 }
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: Self.file, options: .atomic) }
        return text
    }

    private static var file: URL { URL.applicationSupportDirectory.appending(path: "summaries.json") }
}
