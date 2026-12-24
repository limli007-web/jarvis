import AVFoundation

/// 同一個系統聲音，用音高和語速調出不同個性。
enum VoiceStyle: String, CaseIterable, Identifiable {
    case sweet = "溫柔可愛", natural = "自然", calm = "沉穩"

    static let styleKey = "voiceStyle"
    static let voiceKey = "voiceID"

    var id: String { rawValue }

    var pitch: Float {
        switch self {
        case .sweet: 1.18
        case .natural: 1.0
        case .calm: 0.92
        }
    }

    var rate: Float {
        switch self {
        case .sweet: 0.47
        case .natural: 0.5
        case .calm: 0.46
        }
    }

    static var current: VoiceStyle {
        UserDefaults.standard.string(forKey: styleKey).flatMap(VoiceStyle.init) ?? .sweet
    }

    /// 手機上已安裝的台灣中文聲音，音質好的排前面。
    static func voices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "zh-TW" }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    }

    /// 沒有指定，或指定的聲音已被刪除時，自動用音質最好的。
    static func selectedVoice() -> AVSpeechSynthesisVoice? {
        let id = UserDefaults.standard.string(forKey: voiceKey) ?? ""
        return AVSpeechSynthesisVoice(identifier: id) ?? voices().first ?? AVSpeechSynthesisVoice(language: "zh-TW")
    }

    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: "\(voice.name)（高級）"
        case .enhanced: "\(voice.name)（增強）"
        default: voice.name
        }
    }
}
