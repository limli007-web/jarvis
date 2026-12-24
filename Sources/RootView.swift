import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router.shared
    @State private var alarms = AlarmService()
    @State private var startListening = false

    var body: some View {
        TabView(selection: $router.tab) {
            Tab("今日", systemImage: "sun.horizon.fill", value: AppTab.today) { TodayView() }
            Tab("對話", systemImage: "mic.fill", value: AppTab.chat) { ChatView(startListening: $startListening) }
            Tab("記帳", systemImage: "dollarsign.circle.fill", value: AppTab.ledger) { LedgerView() }
            Tab("設定", systemImage: "gearshape.fill", value: AppTab.settings) { SettingsView() }
        }
        .tint(.orange)
        .environment(alarms)
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            alarms.refresh()
            runPending()
            BatteryMonitor.shared.start()
            Task { await alarms.updateOldAlarmText() }
            Task { if VoiceChoice.current != .system { await NaturalVoice.shared.prepare() } }
            Task { await WeatherPlace.askPermissionIfNeeded() }
        }
        .onChange(of: router.pending) { if scenePhase == .active { runPending() } }
        #if DEBUG
        .task {
            let options = UserDefaults.standard
            if let tab = options.string(forKey: "startTab").flatMap(AppTab.init) { router.tab = tab }
            if options.bool(forKey: "autoBriefing") { router.request(.briefing) }
        }
        #endif
    }

    private func runPending() {
        switch router.takePending() {
        case .wakeUp:
            router.tab = .today
            BriefingService.shared.start(opening: Butler.greeting())
        case .briefing:
            router.tab = .today
            BriefingService.shared.start()
        case .talk:
            BriefingService.shared.stop()
            router.tab = .chat
            startListening = true
        case nil:
            break
        }
    }
}

enum ButlerName {
    static func clean(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "賈維斯" : trimmed
    }
}
