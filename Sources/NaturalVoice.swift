import Foundation
import SherpaOnnx

struct SynthesizedSpeech: Sendable {
    let samples: [Float]
    /// 純合成花的秒數，不含載入模型和排隊等待。
    let synthesis: Double
    var duration: Double { Double(samples.count) / NaturalVoice.sampleRate }
}

/// 裝在 app 裡的 Kokoro 語音模型（Apache-2.0），完全離線。
/// 用 actor 確保一次只合成一句，也不會卡住畫面。
actor NaturalVoice {
    static let shared = NaturalVoice()
    static let sampleRate = 24000.0

    private var engine: SherpaOnnxOfflineTtsWrapper?
    private var failed = false

    static var isInstalled: Bool { folder != nil }

    private static var folder: URL? {
        guard let folder = Bundle.main.url(forResource: "VoiceModel", withExtension: nil),
              ["model.onnx", "voices.bin", "tokens.txt", "lexicon-zh.txt", "lexicon-us-en.txt"].allSatisfy({
                  FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
              }) else { return nil }
        return folder
    }

    /// 先載入模型並暖機，之後第一句才不用等。
    func prepare() {
        _ = load()
    }

    /// 失敗時回傳 nil，由呼叫端改用系統聲音。
    func synthesize(_ text: String, speaker: Int, speed: Float) -> SynthesizedSpeech? {
        guard let engine = load() else { return nil }
        let start = ProcessInfo.processInfo.systemUptime
        let samples = autoreleasepool { engine.generate(text: text, sid: speaker, speed: speed).samples }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        return samples.isEmpty ? nil : SynthesizedSpeech(samples: samples, synthesis: elapsed)
    }

    private func load() -> SherpaOnnxOfflineTtsWrapper? {
        if let engine { return engine }
        guard !failed, let folder = Self.folder else { return nil }
        func path(_ name: String) -> String { folder.appending(path: name).path }

        let created: SherpaOnnxOfflineTtsWrapper = autoreleasepool {
            let kokoro = sherpaOnnxOfflineTtsKokoroModelConfig(
                model: path("model.onnx"), voices: path("voices.bin"), tokens: path("tokens.txt"),
                lexicon: path("lexicon-us-en.txt") + "," + path("lexicon-zh.txt"))
            var config = sherpaOnnxOfflineTtsConfig(
                model: sherpaOnnxOfflineTtsModelConfig(kokoro: kokoro, numThreads: 4),
                ruleFsts: ["phone-zh.fst", "date-zh.fst", "number-zh.fst"].map(path).joined(separator: ","))
            return SherpaOnnxOfflineTtsWrapper(config: &config)
        }
        guard created.tts != nil else {
            failed = true
            return nil
        }
        engine = created
        return created
    }
}
