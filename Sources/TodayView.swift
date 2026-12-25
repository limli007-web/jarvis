import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(AlarmService.self) private var alarms
    @Environment(\.modelContext) private var store
    @AppStorage("wakeMinutes") private var wakeMinutes = 7 * 60
    @State private var service = BriefingService.shared
    @State private var butler = Butler.shared
    @State private var hazards = HazardService.shared

    private var wakeAlarm: WakeAlarm {
        WakeAlarm(isRegistered: alarms.dailyIsRegistered, registered: alarms.dailyMinutes, picked: wakeMinutes)
    }
    private var isPlaying: Bool { service.isWorking || butler.isSpeaking }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        isPlaying ? service.stop() : service.start()
                    } label: {
                        Label(isPlaying ? "停止播報" : "播報晨報",
                              systemImage: isPlaying ? "stop.fill" : "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                if let here = hazards.here, !hazards.hazards.isEmpty {
                    Section("附近有重大事故，請避開") {
                        ForEach(hazards.hazards) { hazard in
                            Button { Router.shared.incident = IncidentRequest(text: "\(hazard.place)\(hazard.what)") } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(hazard.what).font(.headline)
                                        Text("\(hazard.place)・\(hazard.sharedDistrict.map { "同在\($0)" } ?? DistanceText.format(hazard.location.distance(from: here)))・\(LedgerText.clock(hazard.time))").font(.subheadline)
                                    }
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }

                Section {
                    Button { Router.shared.tab = .settings } label: {
                        LabeledContent {
                            Text(wakeAlarm.time)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("起床鬧鐘")
                                    if let pending = wakeAlarm.pending {
                                        Text("已改成 \(pending)，尚未套用").font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            } icon: {
                                Image(systemName: "alarm.fill")
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                    if let weather = service.briefing?.weather {
                        Label(weather, systemImage: "cloud.sun.fill")
                    }
                }

                Section {
                    Button("找附近地點", systemImage: "map.fill") { Router.shared.nearby = NearbyRequest() }
                    Button("附近發生什麼事？", systemImage: "exclamationmark.triangle.fill") {
                        Router.shared.incident = IncidentRequest(text: "")
                    }
                    Button("查證貼文", systemImage: "checkmark.shield.fill") { Router.shared.postCheck = PostCheckRequest() }
                    if let action = HabitStore.shared.active.suggestion(now: Date()), let name = Habits.actionNames[action] {
                        Button("你平常這時候會\(name)", systemImage: "sparkles") { run(action) }
                    }
                }

                if !service.notice.isEmpty {
                    Label(service.notice, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary)
                }

                if let briefing = service.briefing {
                    Section {
                        ForEach(briefing.stories) { StoryRow(story: $0) }
                        if service.isWorking { ProgressView("正在整理新聞").frame(maxWidth: .infinity) }
                    } header: {
                        Text("重點新聞")
                    } footer: {
                        Text("更新於 \(briefing.date.formatted(TodayView.stamp))。摘要由本地 AI 整理，重要資訊請點開原文確認。")
                    }
                } else if service.isWorking {
                    ProgressView("正在抓取新聞").frame(maxWidth: .infinity)
                } else {
                    Text("按「播報晨報」，聽今天的天氣和 5 則重點新聞。").foregroundStyle(.secondary)
                }
            }
            .navigationTitle(Butler.hello())
        }
    }

    private func run(_ action: String) {
        if action == "briefing" { service.start(); return }
        let question = ["spending": "這個月花了多少", "weather": "今天天氣", "schedule": "今天的行程"][action] ?? ""
        Router.shared.tab = .chat
        Task { await Conversation.shared.send(question, name: "賈維斯", store: store) }
    }

    static let stamp = Date.FormatStyle(locale: Locale(identifier: "zh_TW")).month().day().hour().minute()
}

private struct StoryRow: View {
    let story: Story
    @Environment(\.openURL) private var openURL

    private var outletText: String {
        let shown = story.outlets.prefix(2).joined(separator: "、")
        return story.outlets.count > 2 ? "\(shown)等 \(story.outlets.count) 家" : shown
    }

    var body: some View {
        Button {
            if let topic = Topic.classify(story.title) { HabitStore.shared.learn { $0.opened(topic) } }
            openURL(story.link)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(story.title).font(.headline)
                if story.summary != story.title { Text(story.summary).font(.subheadline) }
                Text("\(story.region.rawValue)・\(outletText)・\(story.date.formatted(TodayView.stamp))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .foregroundStyle(.primary)
        .accessibilityHint("開啟原文")
    }
}

enum ClockText {
    static func format(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}
