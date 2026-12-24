import AVFoundation
import Foundation
import Observation

/// 管家的聲音。
@MainActor
@Observable
final class Butler {
    static let shared = Butler()

    private(set) var isSpeaking = false
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let observer = SpeechObserver()

    private init() {
        synthesizer.delegate = observer
        observer.onQueueEvent = { [weak self] in
            Task { @MainActor in self?.queueChanged() }
        }
    }

    static func greeting(name: String, now: Date = Date()) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "zh_TW"))
        return "\(hello(now))，我是\(name)。現在是\(now.formatted(style))，該起床了。"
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
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-TW")
        utterance.postUtteranceDelay = 0.25
        isSpeaking = true
        synthesizer.speak(utterance)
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
