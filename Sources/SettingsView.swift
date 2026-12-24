import AVFoundation
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(AlarmService.self) private var alarms
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("butlerName") private var name = "賈維斯"
    @AppStorage("city") private var cityName = "台北"
    @AppStorage("wakeMinutes") private var wakeMinutes = 7 * 60
    @Query private var memories: [MemoryItem]
    @AppStorage(VoiceStyle.styleKey) private var style = VoiceStyle.sweet
    @AppStorage(VoiceStyle.voiceKey) private var voiceID = ""
    @State private var voices: [AVSpeechSynthesisVoice] = []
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
                        Label("系統已登記", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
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
                    Picker("天氣地點", selection: $cityName) {
                        ForEach(City.all) { Text($0.name).tag($0.name) }
                    }
                    NavigationLink { MemoryView() } label: {
                        LabeledContent("記憶", value: "\(memories.count) 件")
                    }
                }

                Section {
                    Picker("個性", selection: $style) {
                        ForEach(VoiceStyle.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("聲音", selection: $voiceID) {
                        Text("自動（音質最好的）").tag("")
                        ForEach(voices, id: \.identifier) { Text(VoiceStyle.label($0)).tag($0.identifier) }
                    }
                    Button("試聽") {
                        Butler.shared.say("主人，\(Butler.hello())。今天也要好好照顧自己喔。")
                    }
                } header: {
                    Text("聲音")
                } footer: {
                    Text("想要更自然的聲音，可在 iPhone 的「設定 → 輔助使用」的朗讀設定中，下載「中文（台灣）」的增強版聲音。")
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
                    Text("對話與記憶只在這支手機處理。連網只用來抓天氣和新聞。")
                }
            }
            .disabled(busy)
            .navigationTitle("設定")
            .task { checks = await Diagnostics.run() }
            .task(id: scenePhase) { if scenePhase == .active { voices = await VoiceStyle.loadVoices() } }
        }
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
