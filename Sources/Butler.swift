import AVFoundation
import Foundation
import Observation

/// 管家的聲音。
@MainActor
@Observable
final class Butler {
    static let shared = Butler()

    private(set) var isSpeaking = false
    /// 正在聽主人說話時，不要插嘴，也不要動到麥克風的音訊設定。
    @ObservationIgnored var isListening = false
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let observer = SpeechObserver()

    private init() {
        synthesizer.delegate = observer
        observer.onQueueEvent = { [weak self] in
            Task { @MainActor in self?.queueChanged() }
        }
    }

    static func greeting(now: Date = Date()) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "zh_TW"))
        return "主人，\(hello(now))。現在是\(now.formatted(style))，該起床囉。"
    }

    static func hello(_ now: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: now) {
        case 4..<11: "早安"
        case 11..<18: "午安"
        default: "晚安"
        }
    }

    /// 打斷目前的話，立刻說這句。
    func say(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        enqueue(text)
    }

    /// 排在目前的話後面。
    func enqueue(_ text: String) {
        // .playback：手機靜音時也要出聲。
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        let style = VoiceStyle.current
        utterance.voice = VoiceStyle.selectedVoice()
        utterance.pitchMultiplier = style.pitch
        utterance.rate = style.rate
        utterance.postUtteranceDelay = 0.3
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    /// 給背景的捷徑用：等話說完才結束，否則系統會提早收走 app。
    func waitUntilQuiet(limit: TimeInterval = 20) async {
        let deadline = Date().addingTimeInterval(limit)
        while isSpeaking, Date() < deadline { try? await Task.sleep(for: .milliseconds(200)) }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    private func queueChanged() {
        isSpeaking = synthesizer.isSpeaking
    }
}

private final class SpeechObserver: NSObject, AVSpeechSynthesizerDelegate {
    var onQueueEvent: (() -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onQueueEvent?()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onQueueEvent?()
    }
}
