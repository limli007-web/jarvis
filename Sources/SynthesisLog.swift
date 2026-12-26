import Foundation
import Observation
import SwiftUI

/// 最近幾句的合成速度。放在 Caches：不上傳，也不會進 iCloud 或電腦備份。
@MainActor
@Observable
final class SynthesisLog {
    static let shared = SynthesisLog(url: .cachesDirectory.appending(path: "synthesis-speed.json"))
    static let limit = 100

    private(set) var records: [SynthesisRecord] = []
    @ObservationIgnored private let url: URL

    init(url: URL) {
        self.url = url
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([SynthesisRecord].self, from: data) {
            records = saved
        }
    }

    func add(_ record: SynthesisRecord) {
        records = (records + [record]).suffix(Self.limit)
        try? JSONEncoder().encode(records).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func clear() {
        records = []
        try? FileManager.default.removeItem(at: url)
    }
}

struct SynthesisSpeedView: View {
    /// 仿照晨報短句接長句的節奏，每次內容相同，結果才能互相比較。
    private static let script = """
        主人，現在開始測試語音合成速度。
        第一則，國內。
        氣象署表示，明天清晨各地氣溫偏低，中部以北和東北部有局部短暫雨，外出請記得多加一件衣服並攜帶雨具。
        第二則，國際。
        多國代表今天在會議上討論能源與糧食供應的問題，預計週末前公布共同聲明，後續還會再安排一次會談。
        第三則，生活。
        連續假期即將開始，高速公路局提醒用路人提早出門，盡量避開上午的車潮，長途開車時也要記得適時休息。
        以上是測試內容，謝謝主人。
        """

    @AppStorage(VoiceChoice.key) private var voice = VoiceChoice.fallback
    @State private var log = SynthesisLog.shared
    @State private var butler = Butler.shared

    private var canMeasure: Bool { NaturalVoice.isInstalled && voice != .system }

    var body: some View {
        List {
            Section {
                if butler.isSpeaking {
                    Button("停止", role: .destructive) { butler.stop() }
                } else {
                    Button("開始實測") {
                        log.clear()
                        butler.say(Self.script)
                    }
                    .disabled(!canMeasure)
                }
            } footer: {
                Text(canMeasure ? "會清除舊紀錄，再唸一段固定的內容。平常的晨報和對話也會自動記錄。" : "系統聲音無法量測，請先在設定選一號到六號的聲音。")
            }

            Section {
                if let ratio = SynthesisReport.ratio(log.records) {
                    LabeledContent("整體比值", value: Self.number(ratio))
                }
                Text(verdict)
            } header: {
                Text("結果")
            } footer: {
                Text("比值＝合成時間÷語音長度。大於 1 表示做得比唸得慢，講久了一定會停頓。小於 1 時，短句後面接長句仍可能停一下，所以另外量「空白」，也就是上一句唸完後等待合成的時間。")
            }

            if !log.records.isEmpty {
                Section("每一句（新的在上面）") {
                    ForEach(Array(log.records.enumerated().reversed()), id: \.offset) { _, record in row(record) }
                }
                Section {
                    Button("清除紀錄", role: .destructive) { log.clear() }
                } footer: {
                    Text("只保留最近 \(SynthesisLog.limit) 句的數字，不記內容，也不會離開這支手機。")
                }
            }
        }
        .navigationTitle("合成速度")
    }

    private var verdict: String {
        switch SynthesisReport.verdict(log.records) {
        case .noData: "還沒有足夠的資料。"
        case .tooSlow: "合成跟不上播放，講久了會停頓。"
        case .paused(let count, let longest): "整體跟得上，但有 \(count) 次停頓，最長 \(Self.number(longest)) 秒。"
        case .smooth: "跟得上播放，沒有量到停頓。"
        }
    }

    private func row(_ record: SynthesisRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent("\(record.characters) 字", value: "比值 \(Self.number(record.ratio))")
            Text("合成 \(Self.number(record.synthesis)) 秒 · 語音 \(Self.number(record.audio)) 秒 · "
                 + (record.silence.map { "空白 \(Self.number($0)) 秒" } ?? "第一句"))
                .font(.footnote).foregroundStyle(.secondary)
            Text(record.date.formatted(TodayView.stamp)).font(.caption2).foregroundStyle(.secondary)
        }
        .monospacedDigit()
    }

    private static func number(_ value: Double) -> String { String(format: "%.2f", value) }
}
