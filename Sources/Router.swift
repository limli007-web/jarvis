import Foundation
import Observation

enum AppTab: String { case today, chat, ledger, settings }

/// 鬧鐘、Siri、動作按鈕要求的事，等 app 進入前景後執行；逾時作廢。
@MainActor
@Observable
final class Router {
    enum Action { case wakeUp, briefing, talk }

    static let shared = Router()
    var tab = AppTab.today
    var incident: IncidentRequest?
    var nearby: NearbyRequest?
    var postCheck: PostCheckRequest?
    private(set) var pending: Action?
    @ObservationIgnored private var requestedAt = Date.distantPast

    func request(_ action: Action) {
        requestedAt = Date()
        pending = action
    }

    func takePending() -> Action? {
        defer { pending = nil }
        return Date().timeIntervalSince(requestedAt) < 600 ? pending : nil
    }
}
