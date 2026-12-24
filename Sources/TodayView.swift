import SwiftUI

struct TodayView: View {
    @Environment(AlarmService.self) private var alarms
    @AppStorage("city") private var cityName = "台北"
    @AppStorage("wakeMinutes") private var wakeMinutes = 7 * 60
    @State private var service = BriefingService.shared
    @State private var butler = Butler.shared

    private var isPlaying: Bool { service.isWorking || butler.isSpeaking }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        isPlaying ? service.stop() : service.start(city: .named(cityName))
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

                Section {
                    Button { Router.shared.tab = .settings } label: {
                        LabeledContent {
                            Text(alarms.dailyIsRegistered ? ClockText.format(wakeMinutes) : "未開啟")
                        } label: {
                            Label("起床鬧鐘", systemImage: "alarm.fill")
                        }
                    }
                    .foregroundStyle(.primary)
                    if let weather = service.briefing?.weather {
                        Label(weather, systemImage: "cloud.sun.fill")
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

    static let stamp = Date.FormatStyle(locale: Locale(identifier: "zh_TW")).month().day().hour().minute()
}

private struct StoryRow: View {
    let story: Story

    private var outletText: String {
        let shown = story.outlets.prefix(2).joined(separator: "、")
        return story.outlets.count > 2 ? "\(shown)等 \(story.outlets.count) 家" : shown
    }

    var body: some View {
        Link(destination: story.link) {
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
