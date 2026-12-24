import SwiftData
import SwiftUI

struct LedgerView: View {
    @Environment(\.modelContext) private var store
    @Environment(\.openURL) private var openURL
    @Query(sort: \ExpenseEntry.date, order: .reverse) private var entries: [ExpenseEntry]
    @State private var ledger = LedgerStore.shared
    @State private var message = ""

    private static let app = URL(string: "https://claude.ai/artifact/BATW7e1m29DEScy79NFFcH")!
    private var waiting: [ExpenseEntry] { entries.filter { !$0.isSynced } }

    var body: some View {
        NavigationStack {
            List {
                if let snapshot = ledger.snapshot { summary(snapshot) }

                Section {
                    PasteButton(payloadType: String.self) { texts in
                        Task { @MainActor in receive(texts.first ?? "") }
                    }
                    .buttonBorderShape(.capsule)
                } header: {
                    Text("從記帳帶進來")
                } footer: {
                    Text("在「載具自動記帳」按「複製給賈維斯」，回到這裡按「貼上」。")
                }

                Section {
                    if waiting.isEmpty {
                        Text("對賈維斯說「記帳，午餐 120 元」，就會出現在這裡。").foregroundStyle(.secondary)
                    }
                    ForEach(waiting) { ExpenseRow(entry: $0) }
                        .onDelete { offsets in
                            let rows = waiting
                            offsets.map { rows[$0] }.forEach(store.delete)
                            try? store.save()
                        }
                    if !waiting.isEmpty {
                        Button("複製 \(waiting.count) 筆，並開啟記帳", systemImage: "doc.on.doc") { copyAndOpen() }
                    }
                } header: {
                    Text("等待同步")
                } footer: {
                    if !waiting.isEmpty { Text("在記帳的「和賈維斯同步」欄位貼上即可。重複貼上只會算一次。") }
                }

                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }
            .navigationTitle("記帳")
        }
    }

    private func summary(_ data: LedgerSnapshot) -> some View {
        Section {
            LabeledContent("支出") { Text("$\(LedgerText.money(data.out))").font(.title2.bold()).monospacedDigit() }
            LabeledContent("收入", value: "$\(LedgerText.money(data.inc))")
            LabeledContent("信用卡", value: "$\(LedgerText.money(data.card))")
            LabeledContent("銀行扣款", value: "$\(LedgerText.money(data.bank))")
            LabeledContent("現金", value: "$\(LedgerText.money(data.cash))")
            if data.pend > 0 { LabeledContent("待確認", value: "$\(LedgerText.money(data.pend))") }
            ForEach(data.bills.filter { $0.left != 0 }, id: \.bank) { bill in
                LabeledContent("\(bill.bank)卡費\(bill.due.flatMap(LedgerText.date).map { "（\(LedgerText.spokenDay($0))截止）" } ?? "")",
                               value: bill.left.map { "$\(LedgerText.money($0))" } ?? "待填")
            }
        } header: {
            Text("\(data.month.suffix(2)) 月摘要")
        } footer: {
            Text("更新於 \(data.updatedAt.formatted(TodayView.stamp))。")
        }
    }

    private func receive(_ text: String) {
        do {
            try ledger.receive(text, store: store)
            message = "已更新記帳摘要"
        } catch {
            message = error.localizedDescription
        }
    }

    private func copyAndOpen() {
        guard let text = ExpensePayload(items: waiting.map(\.payload)).text() else { return }
        UIPasteboard.general.string = text
        openURL(Self.app)
    }
}

private struct ExpenseRow: View {
    let entry: ExpenseEntry

    var body: some View {
        LabeledContent {
            Text("$\(entry.amount)").monospacedDigit()
        } label: {
            Text(entry.item)
            Text("\(LedgerText.spokenDay(entry.date))・\(entry.payLabel)")
        }
    }
}
