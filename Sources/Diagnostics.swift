import Foundation
import FoundationModels
import Speech

struct CheckResult: Identifiable {
    let id = UUID()
    let title: String
    let passed: Bool
    let detail: String
}

/// 檢查這支手機能不能支撐後面的功能。全部在本機執行，不連網。
enum Diagnostics {
    static let taiwan = Locale(identifier: "zh-TW")

    static func run() async -> [CheckResult] {
        [model(), await speech()]
    }

    private static func model() -> CheckResult {
        let model = SystemLanguageModel.default
        let title = "本地 AI 模型"
        switch model.availability {
        case .available:
            let chinese = model.supportsLocale(Locale(identifier: "zh-Hant-TW"))
            return CheckResult(title: title, passed: chinese,
                               detail: chinese ? "可用，支援繁體中文" : "可用，但不支援繁體中文")
        case .unavailable(.appleIntelligenceNotEnabled):
            return CheckResult(title: title, passed: false,
                               detail: "請到設定開啟 Apple Intelligence 與 Siri")
        case .unavailable(.modelNotReady):
            return CheckResult(title: title, passed: false, detail: "模型還在下載，請連 Wi-Fi 並稍後再試")
        case .unavailable(.deviceNotEligible):
            return CheckResult(title: title, passed: false, detail: "系統回報這支手機不符合資格")
        case .unavailable(let reason):
            return CheckResult(title: title, passed: false, detail: "無法使用：\(String(describing: reason))")
        }
    }

    private static func speech() async -> CheckResult {
        let title = "離線中文語音辨識"
        if SpeechTranscriber.isAvailable,
           let locale = await SpeechTranscriber.supportedLocale(equivalentTo: taiwan) {
            return CheckResult(title: title, passed: true, detail: "新版引擎可用（\(locale.identifier)）")
        }
        if SFSpeechRecognizer(locale: taiwan)?.supportsOnDeviceRecognition == true {
            return CheckResult(title: title, passed: true, detail: "舊版引擎可用")
        }
        return CheckResult(title: title, passed: false, detail: "目前不支援台灣中文離線辨識")
    }

    static func askModel(name: String) async throws -> String {
        let session = LanguageModelSession(
            instructions: "你是名叫\(name)的私人管家。一律用台灣繁體中文回答，簡潔，不超過兩句。")
        return try await session.respond(to: "跟主人打招呼，並說一句鼓勵他起床的話。").content
    }
}
