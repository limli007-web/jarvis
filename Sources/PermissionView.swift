import AVFoundation
import SwiftUI
import UserNotifications

/// 一次看完每項授權的狀態與用途。
struct PermissionView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var notifications = false
    @State private var refresh = 0

    var body: some View {
        List {
            Section {
                row("行事曆", "晨報唸行程、查明天有什麼事", PersonalData.canReadCalendar) { await PersonalData.requestCalendar() }
                row("提醒事項", "用說的新增提醒", PersonalData.canUseReminders) { await PersonalData.requestReminders() }
                row("通知", "下雨、下雪前，和附近有重大事故時提醒", notifications) { await WeatherAlertService.requestPermission() }
                row("定位", "當地天氣與附近事故", !WeatherPlace.isDenied && !WeatherPlace.isUndecided) {
                    await WeatherPlace.askPermissionIfNeeded()
                    return !WeatherPlace.isDenied && !WeatherPlace.isUndecided
                }
                row("麥克風", "語音對話", AVAudioApplication.shared.recordPermission == .granted) {
                    await AVAudioApplication.requestRecordPermission()
                }
            } header: {
                Text("可以授權的資料")
            } footer: {
                Text("iPhone 已同步的 Google、Outlook 行事曆，開啟行事曆授權後也看得到。")
            }
            .id(refresh)

            Section {
                Text("說「打開 LINE」「打開 Spotify」可直接開啟 app。")
                Text("說「附近的咖啡廳」「導航到台中車站」，可搭配 Apple 或 Google 地圖。")
                Text("說「Threads 上桃園火災」，會打開 Threads 並搜尋。")
                Text("說「執行捷徑 回家模式」，可執行你在「捷徑」建立的任何流程。")
                NavigationLink("收件匣：其他 app 交過來的內容") { InboxView() }
            } header: {
                Text("連接其他 app")
            } footer: {
                Text("iOS 不允許 app 直接讀取 LINE、Threads、Instagram、銀行等 app 的內容，沒有授權可以打開這件事。要把內容交給賈維斯，請用「捷徑」的「交給賈維斯」動作，或在「今日」頁按「查證貼文」。")
            }
        }
        .navigationTitle("授權與連接")
        .task(id: scenePhase) {
            notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
            refresh += 1
        }
    }

    private func row(_ title: String, _ purpose: String, _ granted: Bool, _ request: @escaping @MainActor () async -> Bool) -> some View {
        LabeledContent {
            if granted {
                Label("已開啟", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("開啟") {
                    Task {
                        // 之前拒絕過就不會再跳詢問，只能到系統設定開。
                        if await !request(), let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
                        refresh += 1
                    }
                }
                .buttonStyle(.bordered)
            }
        } label: {
            Text(title)
            Text(purpose)
        }
    }
}
