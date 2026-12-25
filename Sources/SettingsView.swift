import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(AlarmService.self) private var alarms
    @AppStorage("butlerName") private var name = "賈維斯"
    @AppStorage(WeatherPlace.key) private var place = WeatherPlace.current
    @AppStorage("wakeMinutes") private var wakeMinutes = 7 * 60
    @Query private var memories: [MemoryItem]
    @AppStorage(VoiceChoice.key) private var voice = VoiceChoice.fallback
    @AppStorage(VoiceChoice.speedKey) private var speed = VoiceSpeed.normal
    @AppStorage(WeatherAlertService.enabledKey) private var weatherAlerts = true
    @AppStorage(HazardService.enabledKey) private var hazardAlerts = true
    @AppStorage(HazardService.travelKey) private var followsMovement = false
    @AppStorage(MapApp.key) private var mapApp = MapApp.apple
    @State private var checks: [CheckResult] = []
    @State private var message = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("起床鬧鐘") {
                    DatePicker("每天", selection: wakeTime, displayedComponents: .hourAndMinute)
                    Button(alarms.dailyIsRegistered ? "更新鬧鐘" : "開啟鬧鐘") {
                        perform("每天 \(ClockText.format(wakeMinutes)) 會叫你") {
                            try await alarms.setDaily(hour: wakeMinutes / 60, minute: wakeMinutes % 60)
                        }
                    }
                    if alarms.dailyIsRegistered {
                        Label("系統已登記 \(alarms.dailyMinutes.map(ClockText.format) ?? "")", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Button("關閉鬧鐘", role: .destructive) {
                            perform("鬧鐘已關閉") { try alarms.cancelDaily() }
                        }
                    }
                    Button("測試：1 分鐘後響") {
                        perform("請鎖定螢幕，等 1 分鐘") {
                            try await alarms.testInOneMinute()
                        }
                    }
                    if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                }

                Section("管家") {
                    LabeledContent("名字") {
                        TextField("名字", text: $name).multilineTextAlignment(.trailing)
                    }
                    Picker("天氣地點", selection: $place) {
                        Text(WeatherPlace.current).tag(WeatherPlace.current)
                        ForEach(City.all) { Text($0.name).tag($0.name) }
                    }
                    if place == WeatherPlace.current, WeatherPlace.isDenied,
                       let settings = URL(string: UIApplication.openSettingsURLString) {
                        Link("定位沒有開啟，點這裡到設定允許", destination: settings)
                    }
                    NavigationLink { MemoryView() } label: {
                        LabeledContent("記憶", value: "\(memories.count) 件")
                    }
                    NavigationLink("使用習慣") { HabitView() }
                    NavigationLink("授權與連接") { PermissionView() }
                }

                Section {
                    Picker("聲音", selection: $voice) {
                        ForEach(VoiceChoice.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("語速", selection: $speed) {
                        ForEach(VoiceSpeed.allCases) { Text($0.label).tag($0) }
                    }
                    Button("試聽") { sample() }
                } header: {
                    Text("聲音")
                } footer: {
                    Text(NaturalVoice.isInstalled ? "一號到六號是裝在 app 裡的 AI 語音，不用連網。換聲音時會自動試聽。" : "這個版本沒有裝入 AI 語音，會使用系統聲音。")
                }

                Section {
                    Toggle("下雨、下雪前提醒", isOn: $weatherAlerts)
                    if let updated = WeatherAlertService.lastUpdate {
                        LabeledContent("上次更新", value: updated.formatted(TodayView.stamp))
                    }
                } header: {
                    Text("天氣提醒")
                } footer: {
                    Text("下雨前約 1 小時、下雪前 1 天通知。想要更準時，請在「捷徑」新增每天幾個固定時間的自動化，動作選「更新天氣提醒」。")
                }

                Section {
                    Toggle("附近重大事故提醒", isOn: $hazardAlerts)
                    if hazardAlerts {
                        Toggle("移動時在背景檢查", isOn: $followsMovement)
                        if followsMovement, !HazardService.shared.canFollow, let settings = URL(string: UIApplication.openSettingsURLString) {
                            Link("定位要選「永遠」才有效，點這裡設定", destination: settings)
                        }
                        if let time = HazardService.shared.checkedAt { LabeledContent("上次檢查", value: time.formatted(TodayView.stamp)) }
                    }
                    Picker("導航使用", selection: $mapApp) { ForEach(MapApp.allCases) { Text($0.rawValue).tag($0) } }
                } header: {
                    Text("附近事故與地圖")
                } footer: {
                    Text("2 公里內的重大火災、5 公里內的重大車禍會提醒你避開，同一起只提醒一次。消防局只公開到路名，距離是估計值。app 開著時每 3 分鐘檢查；關閉時由 iOS 決定，可能延遲或漏掉。")
                }

                Section {
                    LabeledContent("目前電量", value: BatteryMonitor.shared.percent.map { "\($0)%" } ?? "無法取得")
                } header: {
                    Text("電量提醒")
                } footer: {
                    Text("低於 \(BatteryRule.threshold)% 且沒在充電時會提醒一次。app 關閉時，需要在「捷徑」新增電池電量自動化，動作選「電量提醒」。")
                }

                Section {
                    ForEach(checks) { check in
                        Label {
                            VStack(alignment: .leading) {
                                Text(check.title)
                                Text(check.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: check.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(check.passed ? .green : .red)
                        }
                    }
                } header: {
                    Text("手機能力")
                } footer: {
                    Text("對話與記憶只在這支手機處理。連網只用來抓天氣、新聞、公開事故資料和查詢所在縣市，天氣用的位置只精確到約 1 公里；找附近地點和換算事故距離時，位置或地址會送到 Apple 地圖。")
                }
            }
            .disabled(busy)
            .navigationTitle("設定")
            .task { checks = await Diagnostics.run() }
            .onChange(of: weatherAlerts) { Task { await WeatherAlertService.refresh(inBackground: false) } }
            .onChange(of: hazardAlerts) { HazardService.shared.updateMonitoring(); Task { await HazardService.shared.check(inBackground: false) } }
            .onChange(of: followsMovement) {
                if followsMovement { HazardService.shared.askToFollow() }
                HazardService.shared.updateMonitoring()
            }
            .onChange(of: voice) { sample() }
            .onChange(of: speed) { sample() }
        }
    }

    private func sample() {
        Butler.shared.say("主人，\(Butler.hello())。今天也要好好照顧自己喔。")
    }

    private var wakeTime: Binding<Date> {
        Binding {
            Calendar.current.date(
                bySettingHour: wakeMinutes / 60, minute: wakeMinutes % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            wakeMinutes = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
            if alarms.dailyIsRegistered { message = "時間已改，請按「更新鬧鐘」才會生效" }
        }
    }

    private func perform(_ success: String, _ action: @escaping @MainActor () async throws -> Void) {
        busy = true
        Task { @MainActor in
            do {
                try await action()
                message = success
            } catch {
                message = "失敗：\(error.localizedDescription)"
            }
            busy = false
        }
    }
}

struct MemoryView: View {
    @Environment(\.modelContext) private var store
    @Query(sort: \MemoryItem.createdAt, order: .reverse) private var memories: [MemoryItem]

    var body: some View {
        List {
            ForEach(memories) { MemoryRow(memory: $0) }
                .onDelete { offsets in
                    offsets.map { memories[$0] }.forEach(store.delete)
                    try? store.save()
                }
        }
        .overlay {
            if memories.isEmpty {
                ContentUnavailableView("還沒有記憶", systemImage: "brain",
                                       description: Text("在對話中說「記住，……」，管家就會存在這裡。"))
            }
        }
        .navigationTitle("記憶")
        .toolbar { if !memories.isEmpty { EditButton() } }
    }
}

private struct MemoryRow: View {
    @Bindable var memory: MemoryItem

    var body: some View {
        TextField("內容", text: $memory.text, axis: .vertical)
    }
}
