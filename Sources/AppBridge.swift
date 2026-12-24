import EventKit
import Foundation
import SwiftUI

/// 行事曆與提醒事項。iPhone 已同步的 Google、Outlook 行事曆也會包含在內。
@MainActor
enum PersonalData {
    private static let store = EKEventStore()

    static var canReadCalendar: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var canUseReminders: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    static func requestCalendar() async -> Bool { (try? await store.requestFullAccessToEvents()) ?? false }
    static func requestReminders() async -> Bool { (try? await store.requestFullAccessToReminders()) ?? false }

    /// 沒有權限時回傳 nil，和「沒有行程」分開。
    static func schedule(daysAhead: Int, now: Date = Date()) -> String? {
        guard canReadCalendar else { return nil }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: daysAhead, to: now)!)
        let start = daysAhead == 0 ? now : day
        let end = calendar.date(byAdding: .day, value: 1, to: day)!
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        let word = ["今天", "明天", "後天"][min(daysAhead, 2)]
        guard !events.isEmpty else { return daysAhead == 0 ? "今天接下來沒有行程。" : "\(word)沒有行程。" }
        let list = events.prefix(5).map { event in
            let title = event.title ?? "未命名行程"
            return event.isAllDay ? "全天，\(title)" : "\(event.startDate.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()))，\(title)"
        }
        return "\(word)有 \(events.count) 個行程：\(list.joined(separator: "；"))。"
    }

    static func add(_ draft: ReminderDraft) throws {
        let reminder = EKReminder(eventStore: store)
        reminder.title = draft.title
        reminder.calendar = store.defaultCalendarForNewReminders()
        reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: draft.date)
        reminder.addAlarm(EKAlarm(absoluteDate: draft.date))
        try store.save(reminder, commit: true)
    }
}

/// 其他 app 透過「捷徑」交過來的文字。這是外部資料，只給主人看和擬回覆，不會當成指令。
struct SharedNote: Codable, Identifiable, Equatable {
    var id = UUID()
    let source: String
    let text: String
    var date = Date()
}

@MainActor
@Observable
final class Inbox {
    static let shared = Inbox()

    private(set) var notes: [SharedNote] = []
    private static var url: URL { URL.applicationSupportDirectory.appending(path: "inbox.json") }

    private init() {
        if let data = try? Data(contentsOf: Self.url) { notes = (try? JSONDecoder().decode([SharedNote].self, from: data)) ?? [] }
    }

    func add(source: String, text: String) {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))
        guard !text.isEmpty else { return }
        notes.insert(SharedNote(source: source.isEmpty ? "其他 app" : String(source.prefix(20)), text: text), at: 0)
        notes = Array(notes.prefix(30))
        save()
    }

    func remove(_ offsets: IndexSet) {
        notes.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(notes).write(to: Self.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

struct InboxView: View {
    @State private var inbox = Inbox.shared
    @State private var drafts: [UUID: String] = [:]
    @State private var working: UUID?

    var body: some View {
        List {
            ForEach(inbox.notes) { note in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(note.source)・\(note.date.formatted(TodayView.stamp))").font(.caption).foregroundStyle(.secondary)
                    Text(note.text).lineLimit(6)
                    if let draft = drafts[note.id] {
                        Text(draft).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.accentColor.opacity(0.14), in: .rect(cornerRadius: 10))
                        Button("複製回覆", systemImage: "doc.on.doc") { UIPasteboard.general.string = draft }
                    } else {
                        Button(working == note.id ? "正在擬稿…" : "擬回覆", systemImage: "arrowshape.turn.up.left") {
                            working = note.id
                            Task {
                                drafts[note.id] = await LocalModel.draftReply(to: note.text)
                                working = nil
                            }
                        }
                        .disabled(working != nil)
                    }
                }
                .buttonStyle(.borderless)
            }
            .onDelete(perform: inbox.remove)
        }
        .overlay {
            if inbox.notes.isEmpty {
                ContentUnavailableView("還沒有資料", systemImage: "tray", description: Text(
                    "在「捷徑」建立自動化（例如收到訊息或郵件時），動作選賈維斯的「交給賈維斯」，內容就會出現在這裡。"))
            }
        }
        .navigationTitle("收件匣")
    }
}
