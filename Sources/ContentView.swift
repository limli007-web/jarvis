import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("butlerName") private var name = "賈維斯"
    @AppStorage("wakeMinutes") private var wakeMinutes = 7 * 60

    @State private var alarms = AlarmService()
    @State private var butler = Butler.shared
    @State private var checks: [CheckResult] = []
    @State private var reply = ""
    @State private var message = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("起床鬧鐘") {
                    DatePicker("每天", selection: wakeTime, displayedComponents: .hourAndMinute)
                    Button(alarms.dailyIsRegistered ? "更新鬧鐘" : "開啟鬧鐘") {
                        perform("每天 \(timeText) 會叫你") {
                            try await alarms.setDaily(
                                hour: wakeMinutes / 60, minute: wakeMinutes % 60, name: butlerName)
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
                            try await alarms.testInOneMinute(name: butlerName)
                        }
                    }
                    if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                }

                Section("手機能力檢查") {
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
                    Button("讓本地 AI 說一句話") {
                        perform("") {
                            reply = try await Diagnostics.askModel(name: butlerName)
                            butler.speak(reply)
                        }
                    }
                    if !reply.isEmpty { Text(reply) }
                }

                Section("管家") {
                    TextField("名字", text: $name)
                    Button("試聽聲音") { butler.speak(Butler.greeting(name: butlerName)) }
                }
            }
            .disabled(busy)
            .navigationTitle(butlerName)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            alarms.refresh()
            butler.greetIfRequested(name: butlerName)
            Task { checks = await Diagnostics.run() }
        }
        .onChange(of: butler.greetingRequestedAt) {
            if scenePhase == .active { butler.greetIfRequested(name: butlerName) }
        }
    }

    private var butlerName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "賈維斯" : trimmed
    }

    private var timeText: String {
        String(format: "%02d:%02d", wakeMinutes / 60, wakeMinutes % 60)
    }

    private var wakeTime: Binding<Date> {
        Binding {
            Calendar.current.date(
                bySettingHour: wakeMinutes / 60, minute: wakeMinutes % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            wakeMinutes = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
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
