import PhotosUI
import SwiftUI

struct PostCheckRequest: Identifiable {
    let id = UUID()
    var text = ""
    var image: Data?
}

struct PostCheckView: View {
    let request: PostCheckRequest

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var words = ""
    @State private var age: TimeInterval?
    @State private var photo: PhotosPickerItem?
    @State private var result: PostCheck?
    @State private var isWorking = false
    @State private var problem = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PhotosPicker(selection: $photo, matching: .screenshots) {
                        Label("選擇貼文截圖", systemImage: "photo.on.rectangle")
                    }
                    LabeledContent("或貼上貼文文字") {
                        PasteButton(payloadType: String.self) { items in
                            let pasted = items.first ?? ""
                            Task { @MainActor in start(Post(pasted)) }
                        }
                    }
                } footer: {
                    Text("Threads、Instagram、LINE 的內容都可以。截圖只在手機上辨識，查新聞時只送出關鍵字。")
                }
                .disabled(isWorking)

                if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary) }
                if isWorking { ProgressView("正在比對其他來源").frame(maxWidth: .infinity) }
                if let result { results(result) }
            }
            .navigationTitle("查證貼文")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { Butler.shared.stop(); dismiss() } }
        }
        .task {
            if let image = request.image { await read(image) } else if !request.text.isEmpty { start(Post(request.text)) }
        }
        .onChange(of: photo) {
            guard let photo else { return }
            self.photo = nil
            Task {
                if let data = try? await photo.loadTransferable(type: Data.self) { await read(data) } else { problem = "這張圖片讀不到，請換一張。" }
            }
        }
    }

    @ViewBuilder
    private func results(_ check: PostCheck) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("網友消息，未證實").font(.caption.bold()).foregroundStyle(.orange)
                Text(check.headline).font(.headline)
                if check.post.isOld { Text("這看起來是舊貼文，不是現在發生的事。").font(.subheadline) }
            }
            if !check.summary.isEmpty { Text(check.summary).foregroundStyle(.secondary) }
        }

        Section {
            TextField("關鍵字", text: $words).onSubmit(searchAgain)
            Button("用這些關鍵字重查", systemImage: "arrow.clockwise", action: searchAgain).disabled(isWorking)
            Link(destination: ThreadsSearch.url(words)) { Label("在 Threads 搜尋", systemImage: "magnifyingglass") }
        } header: {
            Text("關鍵字")
        }

        if !check.factChecks.isEmpty { articles("查核文章", check.factChecks) }
        if !check.news.isEmpty { articles("可能相關的新聞", check.news) }

        if let status = check.fire, let county = check.county {
            Section("\(county)消防出勤") {
                ForEach(check.dispatches) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(item.type)\(item.detail.isEmpty ? "" : "・\(item.detail)")").font(.headline)
                        Text(item.place)
                        Text(item.time.formatted(TodayView.stamp)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if check.dispatches.isEmpty {
                    Text(status == .ok ? "近三小時沒有地點相近的公開出勤。" : status == .failed ? "暫時連不上出勤資料。" : "這個縣市要開官方網頁查看。")
                        .foregroundStyle(.secondary)
                }
                if let source = FireSource.named(county) { Link("開啟消防局即時案件", destination: source.url) }
            }
        }
        if !check.alerts.isEmpty {
            Section("官方示警") { ForEach(check.alerts) { Text("\($0.agency)：\($0.title)") } }
        }
        Section {
            DisclosureGroup("貼文內容") { Text(check.post.text).textSelection(.enabled) }
        } footer: {
            Text("比對的是標題和地點，不保證是同一件事，請點開原文確認。找不到來源不代表是假的。")
        }
    }

    private func articles(_ title: String, _ items: [NewsItem]) -> some View {
        Section(title) {
            ForEach(items, id: \.link) { item in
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

    private func read(_ image: Data) async {
        isWorking = true
        problem = ""
        let lines = (try? await PostChecker.read(image)) ?? []
        isWorking = false
        start(Post(lines: lines))
    }

    private func start(_ post: Post) {
        guard !isWorking else { return }
        problem = ""
        result = nil
        guard !post.isOnlyLink else {
            problem = "只有連結讀不到內容：Meta 不允許程式擷取貼文。請改用截圖或複製文字。"
            return
        }
        guard post.text.count >= 6 else {
            problem = "沒有讀到足夠的文字，請換一張清楚的截圖。"
            return
        }
        text = post.text
        age = post.age
        run(post, keywords: [])
    }

    private func searchAgain() {
        let list = words.split(whereSeparator: { " ,，、".contains($0) }).map(String.init)
        guard !isWorking, !text.isEmpty, !list.isEmpty else { return }
        var post = Post(text)
        post.age = age
        run(post, keywords: Array(list.prefix(5)))
    }

    private func run(_ post: Post, keywords: [String]) {
        isWorking = true
        Task {
            let check = await PostChecker.check(post, keywords: keywords)
            result = check
            words = check.keywords.joined(separator: " ")
            isWorking = false
            Butler.shared.say(check.sentence())
        }
    }
}
