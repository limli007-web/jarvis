import Foundation

/// 一句話的合成速度。只記字數，不記內容。時間單位都是秒。
struct SynthesisRecord: Codable, Equatable, Sendable {
    let date: Date
    let characters: Int
    let synthesis: Double
    let audio: Double
    /// 上一句播完後，為了等這句合成而多出的空白；整段話的第一句沒有上一句，所以是 nil。
    let silence: Double?

    /// 合成時間 ÷ 語音長度。
    var ratio: Double { synthesis / audio }
}

enum SynthesisReport {
    enum Verdict: Equatable {
        case noData, tooSlow, smooth
        case paused(count: Int, longest: Double)
    }

    /// 播完通知本身會晚一點點到，短於這個長度的空白不算停頓。
    static let noticeable = 0.2

    /// 總合成時間 ÷ 總語音長度。不用各句比值的平均，因為那會讓短句的影響過大。
    static func ratio(_ records: [SynthesisRecord]) -> Double? {
        let audio = records.reduce(0) { $0 + $1.audio }
        guard audio > 0 else { return nil }
        return records.reduce(0) { $0 + $1.synthesis } / audio
    }

    /// 比值到 1 就必然追不上；低於 1 仍可能在短句接長句時停頓，所以要看實際量到的空白。
    static func verdict(_ records: [SynthesisRecord]) -> Verdict {
        guard let ratio = ratio(records) else { return .noData }
        if ratio >= 1 { return .tooSlow }
        let silences = records.compactMap(\.silence)
        guard let longest = silences.max() else { return .noData }
        let count = silences.filter { $0 >= noticeable }.count
        return count > 0 ? .paused(count: count, longest: longest) : .smooth
    }

    /// 只算「等合成」的空白：上一句播完之後、這句開始合成之前的時間（例如等新聞摘要）不算。
    static func silence(started: Double, finished: Double, isPlaying: Bool, lastEnded: Double?) -> Double? {
        if isPlaying { return 0 }
        return lastEnded.map { finished - max(started, $0) }
    }
}
