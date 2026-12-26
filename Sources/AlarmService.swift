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
    private static let textVersionKey = "alarmTextVersion"
    private static let textVersion = 2
    private let manager = AlarmManager.shared

    /// 以系統回報的為準，不只看自己存的設定。
    private(set) var dailyIsRegistered = false
    /// 系統實際會響的時間（當天第幾分鐘），不是設定頁選擇器的值。
    private(set) var dailyMinutes: Int?
    private(set) var isAuthorized = false

    func refresh() {
        isAuthorized = manager.authorizationState == .authorized
        let id = savedDailyID
        let daily = ((try? manager.alarms) ?? []).first { $0.id == id }
        dailyIsRegistered = daily != nil
        dailyMinutes = Self.minutes(of: daily?.schedule)
    }

    nonisolated static func minutes(of schedule: Alarm.Schedule?) -> Int? {
        guard case .relative(let relative)? = schedule else { return nil }
        return relative.time.hour * 60 + relative.time.minute
    }

    /// 先排新的、成功後才取消舊的，中途失敗也不會變成沒有鬧鐘。
    func setDaily(hour: Int, minute: Int) async throws {
        let everyDay: [Locale.Weekday] = [
            .sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday,
        ]
        let time = Alarm.Schedule.Relative.Time(hour: hour, minute: minute)
        let previous = savedDailyID
        let id = try await schedule(.relative(.init(time: time, repeats: .weekly(everyDay))))
        savedDailyID = id
        UserDefaults.standard.set(Self.textVersion, forKey: Self.textVersionKey)
        if let previous { try? manager.cancel(id: previous) }
        refresh()
    }

    /// 鬧鐘文字在排程當下就固定了，所以更新 app 後要用原本的時間重排一次。
    func updateOldAlarmText() async {
        guard UserDefaults.standard.integer(forKey: Self.textVersionKey) < Self.textVersion,
              let id = savedDailyID,
              let alarm = ((try? manager.alarms) ?? []).first(where: { $0.id == id }),
              alarm.state == .scheduled,
              case .relative(let schedule)? = alarm.schedule else { return }
        try? await setDaily(hour: schedule.time.hour, minute: schedule.time.minute)
    }

    func cancelDaily() throws {
        if let id = savedDailyID { try manager.cancel(id: id) }
        savedDailyID = nil
        refresh()
    }

    func testInOneMinute() async throws {
        _ = try await schedule(.fixed(Date().addingTimeInterval(60)))
        refresh()
    }

    private func schedule(_ schedule: Alarm.Schedule) async throws -> UUID {
        guard try await manager.requestAuthorization() == .authorized else {
            refresh()
            throw AlarmServiceError.notAuthorized
        }
        let id = UUID()
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: "主人，該起床囉"),
            secondaryButton: AlarmButton(
                text: "聽晨報", textColor: .white, systemImageName: "speaker.wave.2.fill"),
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert),
            metadata: ButlerAlarmMetadata(),
            tintColor: Color("Signal")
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
