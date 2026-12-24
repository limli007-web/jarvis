import Foundation
import FoundationModels
import Observation
import SwiftData

@Model
final class MemoryItem {
    var text: String
    var createdAt: Date

    init(text: String, createdAt: Date = Date()) {
        self.text = text
        self.createdAt = createdAt
    }
}

struct ChatMessage: Identifiable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

/// 對話只留在記憶體，關掉 app 就清空；只有「記住」的內容會存下來。
@MainActor
@Observable
final class Conversation {
    static let shared = Conversation()

    private(set) var messages: [ChatMessage] = []
    private(set) var isThinking = false
    @ObservationIgnored private var session: LanguageModelSession?
    @ObservationIgnored private var sessionName = ""

    func clear() {
        messages = []
        session = nil
    }

    func send(_ raw: String, name: String, store: ModelContext) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        messages.append(ChatMessage(fromUser: true, text: text))
        isThinking = true
        defer { isThinking = false }

        let memories = ((try? store.fetch(FetchDescriptor<MemoryItem>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []).map(\.text)

        switch Command.parse(text) {
        case .remember(let fact):
            store.insert(MemoryItem(text: fact))
            do {
                try store.save()
                reply("好，我記住了：\(fact)")
            } catch {
                store.rollback()
                reply("抱歉，這件事沒有存成功，請再說一次。")
            }
        case .listMemories:
            reply(memories.isEmpty ? "你還沒有要我記住任何事。"
                  : "我記得 \(memories.count) 件事：\(memories.prefix(10).joined(separator: "；"))。")
        case .briefing:
            messages.append(ChatMessage(fromUser: false, text: "好，這就為你播報。內容在「今日」頁。"))
            BriefingService.shared.start()
        case .weather:
            reply(await NewsClient.weather(await WeatherPlace.resolve()) ?? "現在抓不到天氣，請檢查網路。")
        case .expense(let spoken):
            let entry = ExpenseEntry(spoken)
            store.insert(entry)
            do {
                try store.save()
                reply("記好了，\(LedgerText.spokenDay(entry.date))\(entry.item) \(entry.amount) 元，\(entry.payLabel)。")
            } catch {
                store.rollback()
                reply("抱歉，這筆沒有存成功，請再說一次。")
            }
        case .expenseUnclear:
            reply("我沒聽到金額。可以說：記帳，午餐 120 元。")
        case .spending, .bills:
            guard let ledger = LedgerStore.shared.snapshot else {
                reply("還沒有記帳資料。請先在記帳 app 按「複製給賈維斯」，再到「記帳」頁貼上。")
                return
            }
            if case .bills = Command.parse(text) { reply(ledger.billSentence()); return }
            let waiting = ((try? store.fetch(FetchDescriptor<ExpenseEntry>())) ?? []).filter { !$0.isSynced }
            reply(ledger.spendingSentence(now: Date(), waiting: waiting.map { Double($0.amount) }))
        case .chat(let question):
            reply(await think(question, memories: memories, name: name))
        }
    }

    private func reply(_ text: String) {
        messages.append(ChatMessage(fromUser: false, text: text))
        Butler.shared.say(text)
    }

    private func think(_ question: String, memories: [String], name: String) async -> String {
        guard LocalModel.isAvailable else {
            return "本地 AI 目前無法使用。請確認 Apple Intelligence 與 Siri 已開啟。"
        }
        let style = Date.FormatStyle(date: .complete, time: .shortened, locale: Locale(identifier: "zh_TW"))
        var prompt = "現在時間：\(Date().formatted(style))\n"
        let relevant = MemorySearch.relevant(to: question, in: memories)
        if !relevant.isEmpty {
            prompt += "主人要你記住的事（相關時才用）：\n" + relevant.map { "- \($0)" }.joined(separator: "\n") + "\n"
        }
        prompt += "主人說：\(question)"

        if session == nil || sessionName != name { startSession(name: name) }
        do {
            return try await session!.respond(to: prompt).content
        } catch {
            // 對話太長會超過模型能讀的長度：換新的對話再試一次。
            startSession(name: name)
            do {
                return try await session!.respond(to: prompt).content
            } catch {
                session = nil
                return "這個問題我答不出來，換個說法試試。"
            }
        }
    }

    private func startSession(name: String) {
        sessionName = name
        session = LanguageModelSession(instructions: """
            你是名叫\(name)的私人管家，稱呼使用者為「主人」，每次最多一次。語氣溫柔親切，一律用台灣繁體中文。
            先講結論，簡潔，通常不超過三句，因為回答會被唸出來；不要用條列符號或表情符號。
            語氣可愛，但回答要有依據。不確定，或需要最新資訊才能回答時，直接說不確定，不要編造。
            使用者說法有誤時，禮貌指出，不要附和。
            你不能上網、查帳、設鬧鐘、傳訊息或操作其他 app；被要求時直說做不到，不可假裝已完成。
            """)
    }
}
