import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router.shared
    @State private var alarms = AlarmService()
    @State private var startListening = false
    @State private var showsEntry = true
    @AppStorage("butlerName") private var name = "賈維斯"

    var body: some View {
        ZStack {
            tabs
                .accessibilityHidden(showsEntry)
            if showsEntry {
                EntryView(name: ButlerName.clean(name), onFinish: enter)
                    .transition(.opacity)
            }
        }
        .statusBarHidden(showsEntry)
        .sheet(item: $router.incident) { IncidentView(request: $0) }
        .sheet(item: $router.nearby) { NearbyView(request: $0) }
        .sheet(item: $router.postCheck) { PostCheckView(request: $0) }
        #if DEBUG
        .sheet(isPresented: .constant(UserDefaults.standard.string(forKey: "openPage") == "permissions")) {
            NavigationStack { PermissionView() }
        }
        #endif
    }

    private func enter() {
        withAnimation(.easeOut(duration: 0.4)) { showsEntry = false }
    }

    private var tabs: some View {
        TabView(selection: $router.tab) {
            Tab("今日", systemImage: "sun.horizon.fill", value: AppTab.today) { TodayView() }
            Tab("對話", systemImage: "mic.fill", value: AppTab.chat) { ChatView(startListening: $startListening) }
            Tab("記帳", systemImage: "dollarsign.circle.fill", value: AppTab.ledger) { LedgerView() }
            Tab("設定", systemImage: "gearshape.fill", value: AppTab.settings) { SettingsView() }
        }
        .tint(.accentColor)
        .environment(alarms)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { WeatherAlertService.scheduleBackgroundRefresh() }
            guard phase == .active else { return }
            alarms.refresh()
            runPending()
            BatteryMonitor.shared.start()
            Task { await alarms.updateOldAlarmText() }
            Task { if VoiceChoice.current != .system { await NaturalVoice.shared.prepare() } }
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "quiet") { return }
            #endif
            Task {
                await WeatherPlace.askPermissionIfNeeded()
                if WeatherAlertService.isOn { _ = await WeatherAlertService.requestPermission() }
                await WeatherAlertService.refresh(inBackground: false)
            }
        }
        .onChange(of: router.pending) { if scenePhase == .active { runPending() } }
        // 開著時每三分鐘查一次附近事故。
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                if !WeatherPlace.isUndecided { await HazardService.shared.check(inBackground: false) }
                try? await Task.sleep(for: .seconds(180))
            }
        }
        #if DEBUG
        .task {
            let options = UserDefaults.standard
            if let tab = options.string(forKey: "startTab").flatMap(AppTab.init) { router.tab = tab }
            if let text = options.string(forKey: "incident") { showsEntry = false; router.incident = IncidentRequest(text: text) }
            if let text = options.string(forKey: "post") { showsEntry = false; router.postCheck = PostCheckRequest(text: text) }
            if let words = options.string(forKey: "nearby") { showsEntry = false; router.nearby = NearbyRequest(words: words) }
            if options.bool(forKey: "sampleHazard") { showsEntry = false; try? await Task.sleep(for: .seconds(14)); HazardService.shared.showSample() }
            if options.bool(forKey: "autoBriefing") { router.request(.briefing) }
        }
        #endif
    }

    private func runPending() {
        guard let action = router.takePending() else { return }
        // 從鬧鐘、Siri 或動作按鈕進來時要立刻做事，不播開場。
        showsEntry = false
        switch action {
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
        }
    }
}

enum ButlerName {
    static func clean(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "賈維斯" : trimmed
    }
}
