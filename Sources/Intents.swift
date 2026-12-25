import AlarmKit
import AppIntents
import Foundation

/// 鬧鐘畫面上的「聽晨報」：停掉鬧鐘、打開 app、開始播報。
struct ListenBriefingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "聽晨報（鬧鐘）"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @Parameter(title: "鬧鐘編號")
    var alarmID: String

    init() { alarmID = "" }

    init(alarmID: String) { self.alarmID = alarmID }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try? AlarmManager.shared.stop(id: id)
        }
        Router.shared.request(.wakeUp)
        return .result()
    }
}

struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "跟管家說話"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.request(.talk)
        return .result()
    }
}

struct PlayBriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "播報晨報"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.request(.briefing)
        return .result()
    }
}

/// 給「捷徑 → 自動化 → 電池電量」使用；不打開 app，直接在背景開口。
struct BatteryReminderIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "電量提醒"
    static let description = IntentDescription("請管家用語音提醒你充電。")

    @MainActor
    func perform() async throws -> some IntentResult {
        await BatteryMonitor.shared.remindNow()
        return .result()
    }
}

/// 給「捷徑」的定時自動化使用，準時更新降雨通知。
struct UpdateWeatherAlertsIntent: AppIntent {
    static let title: LocalizedStringResource = "更新天氣提醒"
    static let description = IntentDescription("抓取最新預報，重新安排下雨和下雪的通知。")

    @MainActor
    func perform() async throws -> some IntentResult {
        await WeatherAlertService.refresh(inBackground: true)
        return .result()
    }
}

/// 其他 app 的內容經由捷徑交給管家。
struct HandOverIntent: AppIntent {
    static let title: LocalizedStringResource = "交給賈維斯"
    static let description = IntentDescription("把訊息、郵件或任何文字放進賈維斯的收件匣，可用來擬回覆。")

    @Parameter(title: "內容")
    var text: String

    @Parameter(title: "來源", default: "其他 app")
    var source: String

    @MainActor
    func perform() async throws -> some IntentResult {
        Inbox.shared.add(source: source, text: text)
        return .result()
    }
}

struct FindNearbyIntent: AppIntent {
    static let title: LocalizedStringResource = "找附近地點"
    static let openAppWhenRun = true

    @Parameter(title: "找什麼", default: "停車場")
    var words: String

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.nearby = NearbyRequest(words: words)
        return .result()
    }
}

/// 給「捷徑」自動化使用，例如連上車用藍牙時檢查。
struct CheckHazardsIntent: AppIntent {
    static let title: LocalizedStringResource = "檢查附近事故"
    static let description = IntentDescription("附近有重大火災或車禍時，通知你避開。")

    @MainActor
    func perform() async throws -> some IntentResult {
        await HazardService.shared.check(inBackground: true)
        return .result()
    }
}

/// 可放進分享選單：把截圖或文字直接送去查證。
struct CheckPostIntent: AppIntent {
    static let title: LocalizedStringResource = "查證貼文"
    static let description = IntentDescription("比對新聞、查核文章和消防出勤，看看有沒有其他來源提到。")
    static let openAppWhenRun = true

    @Parameter(title: "截圖", supportedContentTypes: [.image])
    var image: IntentFile?

    @Parameter(title: "文字")
    var text: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.postCheck = PostCheckRequest(text: text ?? "", image: image?.data)
        return .result()
    }
}

struct NearbyIncidentIntent: AppIntent {
    static let title: LocalizedStringResource = "附近發生什麼事"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.incident = IncidentRequest(text: "附近發生什麼事")
        return .result()
    }
}

struct ButlerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkIntent(),
                    phrases: ["跟\(.applicationName)說話", "呼叫\(.applicationName)"],
                    shortTitle: "跟管家說話", systemImageName: "mic.fill")
        AppShortcut(intent: PlayBriefingIntent(),
                    phrases: ["用\(.applicationName)播報晨報", "\(.applicationName)晨報"],
                    shortTitle: "播報晨報", systemImageName: "newspaper.fill")
        AppShortcut(intent: BatteryReminderIntent(),
                    phrases: ["\(.applicationName)電量提醒"],
                    shortTitle: "電量提醒", systemImageName: "battery.25percent")
        AppShortcut(intent: NearbyIncidentIntent(),
                    phrases: ["問\(.applicationName)附近發生什麼事"],
                    shortTitle: "附近發生什麼事", systemImageName: "exclamationmark.triangle.fill")
        AppShortcut(intent: FindNearbyIntent(),
                    phrases: ["用\(.applicationName)找附近地點"],
                    shortTitle: "找附近地點", systemImageName: "map.fill")
        AppShortcut(intent: CheckHazardsIntent(),
                    phrases: ["用\(.applicationName)檢查附近事故"],
                    shortTitle: "檢查附近事故", systemImageName: "location.fill.viewfinder")
        AppShortcut(intent: CheckPostIntent(),
                    phrases: ["用\(.applicationName)查證貼文"],
                    shortTitle: "查證貼文", systemImageName: "checkmark.shield.fill")
        AppShortcut(intent: UpdateWeatherAlertsIntent(),
                    phrases: ["用\(.applicationName)更新天氣提醒"],
                    shortTitle: "更新天氣提醒", systemImageName: "cloud.rain.fill")
    }
}
