import AVFoundation
import Foundation
import Observation

/// 管家的說話功能，以及「鬧鐘按鈕 → app」之間的交接。
@MainActor
@Observable
final class Butler {
    static let shared = Butler()

    /// 鬧鐘按下「聽晨報」的時間。app 進入前景後才開口，逾時就作廢。
    private(set) var greetingRequestedAt: Date?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()

    func requestGreeting() {
        greetingRequestedAt = Date()
    }

    func greetIfRequested(name: String) {
        guard let requested = greetingRequestedAt else { return }
        greetingRequestedAt = nil
        guard Date().timeIntervalSince(requested) < 600 else { return }
        speak(Self.greeting(name: name))
    }

    static func greeting(name: String, now: Date = Date()) -> String {
        let hour = Calendar.current.component(.hour, from: now)
        let hello = switch hour {
        case 4..<11: "早安"
        case 11..<18: "午安"
        default: "晚安"
        }
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "zh_TW"))
        return "\(hello)，我是\(name)。現在是\(now.formatted(style))，該起床了。"
    }

    func speak(_ text: String) {
        // .playback：手機靜音時也要出聲。
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)

        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-TW")
        synthesizer.speak(utterance)
    }
}
