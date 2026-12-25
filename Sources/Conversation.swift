import Foundation
import FoundationModels
import Observation
import SwiftData
import UIKit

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
    /// 主人提到自己的事時，等他決定要不要記住。
    private(set) var suggestedFact: String?
    @ObservationIgnored private var session: LanguageModelSession?
    @ObservationIgnored private var sessionName = ""

    func clear() {
        messages = []
        suggestedFact = nil
        session = nil
    }

    func send(_ raw: String, name: String, store: ModelContext) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        messages.append(ChatMessage(fromUser: true, text: text))
        suggestedFact = nil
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
            HabitStore.shared.learn { $0.used("weather", at: Date()) }
            reply(await NewsClient.weather(await WeatherPlace.resolve()) ?? "現在抓不到天氣，請檢查網路。")
        case .expense(let spoken):
            var spoken = spoken
            let usual = spoken.saidPay ? nil : HabitStore.shared.active.usualPay(for: spoken.item).flatMap(SpokenExpense.Pay.init)
            if let usual { spoken.pay = usual }
            if spoken.saidPay { HabitStore.shared.learn { $0.paid(spoken.item, with: spoken.pay.rawValue) } }
            let entry = ExpenseEntry(spoken)
            store.insert(entry)
            do {
                try store.save()
                reply("記好了，\(LedgerText.spokenDay(entry.date))\(entry.item) \(entry.amount) 元，\(entry.payLabel)\(usual == nil ? "" : "，依你平常的習慣")。")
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
            HabitStore.shared.learn { $0.used("spending", at: Date()) }
            let waiting = ((try? store.fetch(FetchDescriptor<ExpenseEntry>())) ?? []).filter { !$0.isSynced }
            reply(ledger.spendingSentence(now: Date(), waiting: waiting.map { Double($0.amount) }))
        case .incident(let text):
            messages.append(ChatMessage(fromUser: false, text: "我馬上查消防出勤、警廣路況和新聞。有立即危險請先打 119 或 110。"))
            Router.shared.incident = IncidentRequest(text: text)
        case .place(.nearby(let words, let app)):
            if let app {
                if await !UIApplication.shared.open(app.search(words + " 附近")) { reply("打不開\(app.rawValue)，請再試一次。") }
            } else {
                messages.append(ChatMessage(fromUser: false, text: "我來找附近的\(words)。"))
                Router.shared.nearby = NearbyRequest(words: words)
            }
        case .place(.navigate(let target, let app)):
            let app = app ?? MapApp.preferred
            messages.append(ChatMessage(fromUser: false, text: "用\(app.rawValue)規劃到\(target)的路線。"))
            if await !UIApplication.shared.open(app.directions(to: target)) { reply("打不開\(app.rawValue)，請再試一次。") }
        case .threads(let topic):
            messages.append(ChatMessage(fromUser: false, text: "幫你在 Threads 搜尋「\(topic)」。上面是網友消息，看到重要的可以截圖，再回來按「查證貼文」。"))
            if await !UIApplication.shared.open(ThreadsSearch.url(topic)) { reply("打不開 Threads，請再試一次。") }
        case .verify(let post):
            messages.append(ChatMessage(fromUser: false, text: post.isEmpty ? "請選擇貼文截圖，或貼上文字。" : "我來比對新聞和官方資料。"))
            Router.shared.postCheck = PostCheckRequest(text: post)
        case .schedule(let days):
            HabitStore.shared.learn { $0.used("schedule", at: Date()) }
            if !PersonalData.canReadCalendar { _ = await PersonalData.requestCalendar() }
            reply(PersonalData.schedule(daysAhead: days) ?? "我還不能看行事曆，請到「設定 → 授權與連接」開啟。")
        case .reminder(let text):
            guard let draft = ReminderDraft.parse(text, now: Date()) else {
                reply("我沒聽到時間。可以說：提醒我明天下午三點打給媽媽。")
                return
            }
            if !PersonalData.canUseReminders { _ = await PersonalData.requestReminders() }
            guard PersonalData.canUseReminders else {
                reply("我還不能新增提醒，請到「設定 → 授權與連接」開啟。")
                return
            }
            do {
                try PersonalData.add(draft)
                let style = Date.FormatStyle(locale: Locale(identifier: "zh_TW")).month().day().weekday().hour().minute()
                reply("好，\(draft.date.formatted(style))提醒你：\(draft.title)。")
            } catch {
                reply("抱歉，提醒沒有存成功，請再試一次。")
            }
        case .openApp(let name):
            guard let app = LinkedApp.find(name) else {
                reply("我不知道怎麼打開\(name)。可以在「捷徑」建立流程，再說：執行捷徑，加上名稱。")
                return
            }
            if await !UIApplication.shared.open(app.url) { reply("打不開\(app.names[0])，請確認有沒有安裝。") }
        case .shortcut(let name):
            var parts = URLComponents(string: "shortcuts://run-shortcut")!
            parts.queryItems = [.init(name: "name", value: name)]
            if await !UIApplication.shared.open(parts.url!) { reply("捷徑沒有打開，請再試一次。") }
        case .reply(let message):
            let draft = await LocalModel.draftReply(to: message)
            UIPasteboard.general.string = draft
            messages.append(ChatMessage(fromUser: false, text: draft))
            Butler.shared.say("草稿寫好了，也幫你複製了，請確認後再送出。")
        case .chat(let question):
            suggestedFact = FactSpotter.fact(in: question)
            reply(await think(question, memories: memories, name: name))
        }
    }

    func acceptFact(store: ModelContext) {
        guard let fact = suggestedFact else { return }
        suggestedFact = nil
        store.insert(MemoryItem(text: fact))
        do { try store.save(); reply("好，我記住了。") } catch { store.rollback(); reply("抱歉，沒有存成功。") }
    }

    func declineFact() { suggestedFact = nil }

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
            你在這個對話裡不能上網、查帳、設鬧鐘、傳訊息或操作其他 app；被要求時直說做不到，不可假裝已完成。
            """)
    }
}
