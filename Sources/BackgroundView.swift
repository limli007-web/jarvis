import SwiftUI

struct BackgroundView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(BackgroundMode.key) private var mode = BackgroundMode.saver
    @AppStorage("askedToFollow") private var hasAsked = false
    @State private var runner = BackgroundRunner.shared
    @State private var hazards = HazardService.shared
    @State private var canRefresh = true
    @State private var power = PowerState()

    var body: some View {
        List {
            Section {
                Picker("背景運行", selection: $mode) { ForEach(BackgroundMode.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                Text(mode.explanation)
            } footer: {
                Text("請不要在 app 切換畫面把賈維斯往上滑掉，滑掉後 iOS 會停止大部分的背景工作。")
            }

            if mode != .off {
                Section("需要的授權") {
                    status("移動時喚醒", ok: hazards.canFollow, needs: "定位要選「永遠」") {
                        if hasAsked { openSettings() } else { hasAsked = true; hazards.askToFollow() }
                    }
                    status("背景 App 重新整理", ok: canRefresh, needs: power.isLowPowerMode ? "低耗電模式會暫停這一項" : "請到設定開啟") { openSettings() }
                }
                Section {
                    Text("省電中：電量低於 20% 或低耗電模式時，最久 1 小時才查一次。").foregroundStyle(power.isTight ? .primary : .secondary)
                    Text("新聞摘要等充電時先做好，早上播報就不用重算。").foregroundStyle(.secondary)
                } header: {
                    Text("自動省電")
                }
            }

            Section {
                LabeledContent("最近 24 小時", value: BackgroundRun.summary(runner.runs, now: Date()))
                ForEach(runner.runs.suffix(30).reversed()) { run in
                    LabeledContent {
                        Text("\((run.seconds * 10).rounded() / 10, specifier: "%.1f") 秒")
                    } label: {
                        Text(run.result)
                        Text("\(run.date.formatted(TodayView.stamp))・\(run.source)")
                    }
                }
            } header: {
                Text("背景執行紀錄")
            } footer: {
                Text("實際耗電請看 iPhone「設定 → 電池」裡賈維斯的比例。")
            }
        }
        .navigationTitle("背景運行")
        .onChange(of: mode) { hazards.updateMonitoring(); BackgroundRunner.schedule() }
        .task(id: scenePhase) {
            canRefresh = UIApplication.shared.backgroundRefreshStatus == .available
            power = BackgroundRunner.power
        }
    }

    private func status(_ title: String, ok: Bool, needs: String, action: @escaping () -> Void) -> some View {
        LabeledContent {
            if ok {
                Label("已開啟", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("開啟", action: action).buttonStyle(.bordered)
            }
        } label: {
            Text(title)
            if !ok { Text(needs) }
        }
    }

    private func openSettings() {
        if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
    }
}
