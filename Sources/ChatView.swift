import SwiftData
import SwiftUI

struct ChatView: View {
    @Binding var startListening: Bool
    @Environment(\.modelContext) private var store
    @AppStorage("butlerName") private var name = "賈維斯"
    @State private var chat = Conversation.shared
    @State private var listener = SpeechListener()
    @State private var draft = ""
    @State private var problem = ""

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if chat.messages.isEmpty { hints }
                        ForEach(chat.messages) { Bubble(message: $0) }
                        if chat.isThinking { ProgressView().frame(maxWidth: .infinity, alignment: .leading) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding()
                }
                .onChange(of: chat.messages.count) { withAnimation { proxy.scrollTo("end") } }
            }
            .safeAreaInset(edge: .bottom) { controls }
            .navigationTitle(ButlerName.clean(name))
            .toolbar {
                if !chat.messages.isEmpty { Button("清除") { Butler.shared.stop(); chat.clear() } }
            }
        }
        .onChange(of: startListening, initial: true) {
            if startListening { startListening = false; talk() }
        }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("按麥克風說話，停頓後會自動送出。").font(.headline)
            Text("「記住，我對花生過敏」\n「你記得什麼？」\n「今天天氣如何？」\n「播報今天的新聞」\n「記帳，午餐 120 元」\n「這個月花了多少？」\n「提醒我明天下午三點打給媽媽」\n「附近冒濃煙，發生什麼事？」\n「Threads 上桃園火災」\n「查證貼文」\n「附近的停車場」\n「導航到台中車站」")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if listener.phase != .idle {
                Text(listener.phase == .preparing ? "準備中，第一次會下載語言資料…"
                     : listener.transcript.isEmpty ? "請說…" : listener.transcript)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let fact = chat.suggestedFact {
                HStack {
                    Text("要記住「\(fact)」嗎？").font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    Button("記住") { chat.acceptFact(store: store) }
                    Button("不用") { chat.declineFact() }.tint(.secondary)
                }
                .controlSize(.small)
            }
            if !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(.red) }
            HStack(spacing: 10) {
                TextField("或輸入文字", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(sendDraft)
                if draft.isEmpty {
                    Button(action: talk) {
                        Image(systemName: listener.phase == .idle ? "mic.fill" : "stop.fill")
                            .font(.title2).frame(width: 48, height: 48)
                    }
                    .accessibilityLabel(listener.phase == .idle ? "說話" : "說完了")
                } else {
                    Button(action: sendDraft) {
                        Image(systemName: "arrow.up").font(.title2).frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("送出")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(chat.isThinking)
        }
        .padding()
        .background(.bar)
    }

    private func sendDraft() {
        let text = draft
        draft = ""
        send(text)
    }

    private func send(_ text: String) {
        Task { await chat.send(text, name: ButlerName.clean(name), store: store) }
    }

    private func talk() {
        guard listener.phase == .idle else { listener.finish(); return }
        BriefingService.shared.stop()
        problem = ""
        Task {
            do {
                let text = try await listener.listen()
                if text.isEmpty { problem = "沒聽清楚，請再說一次。" } else { send(text) }
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

private struct Bubble: View {
    let message: ChatMessage

    var body: some View {
        Text(message.text)
            .textSelection(.enabled)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(message.fromUser ? Color.accentColor.opacity(0.22) : Color(.secondarySystemBackground),
                        in: .rect(cornerRadius: 16))
            .frame(maxWidth: .infinity, alignment: message.fromUser ? .trailing : .leading)
    }
}
