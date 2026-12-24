import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class HabitStore {
    static let shared = HabitStore()
    static let enabledKey = "learningOn"

    private(set) var habits = Habits()
    private static var url: URL { URL.applicationSupportDirectory.appending(path: "habits.json") }

    static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private init() {
        if let data = try? Data(contentsOf: Self.url), let saved = try? JSONDecoder().decode(Habits.self, from: data) {
            habits = saved
        }
    }

    /// 關閉學習時不再記錄，也不套用。
    var active: Habits { Self.isOn ? habits : Habits() }

    func learn(_ change: (inout Habits) -> Void) {
        guard Self.isOn else { return }
        change(&habits)
        save()
    }

    func forget(_ target: Habits.Line.Target) {
        habits.forget(target)
        save()
    }

    func clear() {
        habits = Habits()
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(habits).write(to: Self.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

struct HabitView: View {
    @AppStorage(HabitStore.enabledKey) private var isOn = true
    @State private var store = HabitStore.shared

    var body: some View {
        List {
            Section {
                Toggle("從使用習慣學習", isOn: $isOn)
            } footer: {
                Text("只記錄你點過的新聞類型、記帳的付款方式，以及常用功能的時段。資料只存在這支手機。")
            }
            Section("學到的事") {
                if store.habits.lines.isEmpty {
                    Text("還在觀察中。同一件事重複幾次後，會出現在這裡。").foregroundStyle(.secondary)
                }
                ForEach(store.habits.lines) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line.text)
                        Text(line.basis).font(.caption).foregroundStyle(.secondary)
                    }
                    .swipeActions { Button("忘記", role: .destructive) { store.forget(line.target) } }
                }
            }
            if store.habits != Habits() {
                Button("全部清除", role: .destructive) { store.clear() }
            }
        }
        .navigationTitle("使用習慣")
    }
}
