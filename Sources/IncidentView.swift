import SwiftUI

struct IncidentRequest: Identifiable {
    let id = UUID()
    let text: String
}

struct IncidentView: View {
    let request: IncidentRequest

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var searched = ""
    @State private var report: IncidentReport?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("看到什麼？在哪裡？", text: $text, axis: .vertical)
                        .onSubmit { search(speak: true) }
                    Button("查詢", systemImage: "magnifyingglass") { search(speak: true) }.disabled(isLoading)
                } footer: {
                    Text("例如「桃園中正路冒濃煙」。沒寫縣市時，會用你目前的位置。")
                }

                Section {
                    Link(destination: URL(string: "tel:119")!) { Label("撥 119（火災、救護）", systemImage: "flame.fill") }
                    Link(destination: URL(string: "tel:110")!) { Label("撥 110（警察）", systemImage: "shield.fill") }
                } footer: {
                    Text("有立即危險時請先打電話，不要等查詢結果。")
                }

                if isLoading && report == nil { ProgressView("正在查詢公開資料").frame(maxWidth: .infinity) }
                if let report { results(report) }
            }
            .navigationTitle("突發狀況")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }
        .task {
            text = request.text
            search(speak: true)
            // 開著時每分鐘更新一次，不重複唸。
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { search(speak: false) }
            }
        }
    }

    @ViewBuilder
    private func results(_ report: IncidentReport) -> some View {
        Section {
            ForEach(report.dispatches) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(item.type)\(item.detail.isEmpty ? "" : "・\(item.detail)")").font(.headline)
                    Text(item.place)
                    Text([item.time.formatted(TodayView.stamp), item.units.joined(separator: "、"), item.state]
                        .filter { !$0.isEmpty }.joined(separator: "・"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if report.dispatches.isEmpty {
                Text(report.fire == .ok ? "近三小時沒有對應的公開出勤。這不代表沒事，可能還沒登錄。"
                     : report.fire == .failed ? "暫時連不上，請開官方網頁查看。" : "這個縣市要開官方網頁查看。")
                    .foregroundStyle(.secondary)
            }
            if let source = FireSource.named(report.county) {
                Link("開啟\(report.county)消防局即時案件", destination: source.url)
            }
        } header: {
            Text("\(report.county)消防出勤")
        }

        Section {
            ForEach(report.roads) { event in
                VStack(alignment: .leading, spacing: 4) {
                    Text([event.roadtype, event.areaNm].compactMap { $0 }.joined(separator: "・")).font(.headline)
                    Text(event.comment ?? "").font(.subheadline)
                    if let time = event.time {
                        Text(time.formatted(TodayView.stamp)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if report.roads.isEmpty {
                Text(report.road == .ok ? "附近沒有事故通報。" : "暫時連不上警廣路況。").foregroundStyle(.secondary)
            }
        } header: {
            Text("警廣即時路況")
        } footer: {
            Text("警察局的出勤紀錄沒有對外公開，這裡用警察廣播電臺的路況代替。")
        }

        if !report.news.isEmpty {
            Section("相關新聞") {
                ForEach(report.news, id: \.link) { item in
                    Link(destination: item.link) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                            Text("\(item.outlet)・\(item.date.formatted(TodayView.stamp))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        if !report.alerts.isEmpty {
            Section("官方示警") {
                ForEach(report.alerts) { alert in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(alert.agency)：\(alert.title)").font(.headline)
                        Text(alert.summary).font(.subheadline)
                    }
                }
            }
        }
        Section {} footer: {
            Text("查詢時間 \(report.checkedAt.formatted(TodayView.stamp))，每分鐘更新。各項資料可能不是同一件事，請以官方說明為準。")
        }
    }

    private func search(speak: Bool) {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isLoading, speak || wanted == searched else { return }
        isLoading = true
        searched = wanted
        Task {
            let result = await IncidentClient.report(IncidentQuery(wanted.isEmpty ? "附近發生什麼事" : wanted))
            report = result
            isLoading = false
            if speak { Butler.shared.say(result.sentence()) }
        }
    }
}
