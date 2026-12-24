import AlarmKit
import AppIntents
import Foundation

/// 鬧鐘畫面上的「聽晨報」：停掉鬧鐘、打開 app、請管家開口。
struct ListenBriefingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "聽晨報"
    static let openAppWhenRun = true

    @Parameter(title: "鬧鐘編號")
    var alarmID: String

    init() { alarmID = "" }

    init(alarmID: String) { self.alarmID = alarmID }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try? AlarmManager.shared.stop(id: id)
        }
        Butler.shared.requestGreeting()
        return .result()
    }
}
