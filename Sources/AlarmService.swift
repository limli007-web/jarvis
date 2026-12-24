import AlarmKit
import Foundation
import Observation
import SwiftUI

struct ButlerAlarmMetadata: AlarmMetadata {}

enum AlarmServiceError: LocalizedError {
    case notAuthorized
    var errorDescription: String? {
        "沒有鬧鐘權限。請到「設定 → App → 賈維斯」開啟鬧鐘。"
    }
}

@MainActor
@Observable
final class AlarmService {
    private static let dailyIDKey = "dailyAlarmID"
    private let manager = AlarmManager.shared

    /// 以系統回報的為準，不只看自己存的設定。
    private(set) var dailyIsRegistered = false
    private(set) var isAuthorized = false

    func refresh() {
        isAuthorized = manager.authorizationState == .authorized
        let ids = Set(((try? manager.alarms) ?? []).map(\.id))
        dailyIsRegistered = savedDailyID.map { ids.contains($0) } ?? false
    }

    /// 先排新的、成功後才取消舊的，中途失敗也不會變成沒有鬧鐘。
    func setDaily(hour: Int, minute: Int, name: String) async throws {
        let everyDay: [Locale.Weekday] = [
            .sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday,
        ]
        let time = Alarm.Schedule.Relative.Time(hour: hour, minute: minute)
        let previous = savedDailyID
        let id = try await schedule(.relative(.init(time: time, repeats: .weekly(everyDay))), name: name)
        savedDailyID = id
        if let previous { try? manager.cancel(id: previous) }
        refresh()
    }

    func cancelDaily() throws {
        if let id = savedDailyID { try manager.cancel(id: id) }
        savedDailyID = nil
        refresh()
    }

    func testInOneMinute(name: String) async throws {
        _ = try await schedule(.fixed(Date().addingTimeInterval(60)), name: name)
        refresh()
    }

    private func schedule(_ schedule: Alarm.Schedule, name: String) async throws -> UUID {
        guard try await manager.requestAuthorization() == .authorized else {
            refresh()
            throw AlarmServiceError.notAuthorized
        }
        let id = UUID()
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: "\(name)：該起床了"),
            secondaryButton: AlarmButton(
                text: "聽晨報", textColor: .white, systemImageName: "speaker.wave.2.fill"),
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert),
            metadata: ButlerAlarmMetadata(),
            tintColor: Color.orange
        )
        let configuration = AlarmManager.AlarmConfiguration(
            schedule: schedule,
            attributes: attributes,
            secondaryIntent: ListenBriefingIntent(alarmID: id.uuidString)
        )
        _ = try await manager.schedule(id: id, configuration: configuration)
        return id
    }

    private var savedDailyID: UUID? {
        get { UserDefaults.standard.string(forKey: Self.dailyIDKey).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: Self.dailyIDKey) }
    }
}
