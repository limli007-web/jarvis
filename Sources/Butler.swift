import AVFoundation
import Foundation
import Observation

/// 管家的聲音：文字排隊 → 逐句合成 → 接續播放。自然語音失敗時自動改用系統聲音。
@MainActor
@Observable
final class Butler {
    static let shared = Butler()

    private(set) var isSpeaking = false
    /// 正在聽主人說話時，不要插嘴，也不要動到麥克風的音訊設定。
    @ObservationIgnored var isListening = false

    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    /// 每次停止就加一，用來忽略停止前還在合成或播放的舊內容。
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var playing = 0
    /// 這段話裡上一句播完的時間，用來量句與句之間等合成的空白。
    @ObservationIgnored private var lastEnded: Double?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let format = AVAudioFormat(
        standardFormatWithSampleRate: NaturalVoice.sampleRate, channels: 1)!
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let observer = SpeechObserver()

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        synthesizer.delegate = observer
        observer.onEnd = { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        // 來電、其他鬧鐘打斷時停下來，不要之後突然又開口。
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.stop() }
        }
        // 插拔耳機會讓音訊引擎停住，重新啟動才能接著播。
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.resumeAfterRouteChange() }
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
        stop()
        enqueue(text)
    }

    /// 排在目前的話後面。
    func enqueue(_ text: String) {
        queue += SpokenText.chunks(text)
        guard !queue.isEmpty else { return }
        isSpeaking = true
        if worker == nil { startWorker() }
    }

    /// 給背景的捷徑用：等話說完才結束，否則系統會提早收走 app。
    func waitUntilQuiet(limit: TimeInterval = 25) async {
        let deadline = Date().addingTimeInterval(limit)
        while isSpeaking, Date() < deadline { try? await Task.sleep(for: .milliseconds(200)) }
    }

    func stop() {
        generation += 1
        queue = []
        worker?.cancel()
        worker = nil
        playing = 0
        lastEnded = nil
        player.stop()
        engine.pause()
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    private func startWorker() {
        let current = generation
        worker = Task {
            while current == generation, !queue.isEmpty {
                let sentence = queue.removeFirst()
                let voice = VoiceChoice.current
                var speech: SynthesizedSpeech?
                let started = ProcessInfo.processInfo.systemUptime
                if voice != .system {
                    speech = await NaturalVoice.shared.synthesize(
                        sentence, speaker: voice.rawValue, speed: VoiceSpeed.current.factor)
                }
                guard current == generation else { return }
                if let speech {
                    let silence = SynthesisReport.silence(
                        started: started, finished: ProcessInfo.processInfo.systemUptime,
                        isPlaying: playing > 0, lastEnded: lastEnded)
                    if play(speech.samples, generation: current) {
                        SynthesisLog.shared.add(SynthesisRecord(
                            date: Date(), characters: sentence.count, synthesis: speech.synthesis,
                            audio: speech.duration, silence: silence))
                        continue
                    }
                }
                // 等自然語音播完，兩種聲音才不會疊在一起。
                while playing > 0, current == generation { try? await Task.sleep(for: .milliseconds(50)) }
                guard current == generation else { return }
                speakWithSystemVoice(sentence)
            }
            guard current == generation else { return }
            worker = nil
            refresh()
        }
    }

    private func activateSession() {
        // .playback：手機靜音時也要出聲。
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)
    }

    private func play(_ samples: [Float], generation current: Int) -> Bool {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return false }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)

        if !engine.isRunning {
            activateSession()
            do { try engine.start() } catch { return false }
        }
        playing += 1
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finishedPlaying(generation: current) }
        }
        player.play()
        return true
    }

    private func finishedPlaying(generation finished: Int) {
        guard finished == generation else { return }
        playing = max(0, playing - 1)
        lastEnded = ProcessInfo.processInfo.systemUptime
        refresh()
    }

    private func speakWithSystemVoice(_ text: String) {
        activateSession()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-TW")
        utterance.pitchMultiplier = 1.1
        synthesizer.speak(utterance)
    }

    private func resumeAfterRouteChange() {
        guard playing > 0 else { return }
        try? engine.start()
        if engine.isRunning { player.play() } else { stop() }
    }

    private func refresh() {
        isSpeaking = worker != nil || playing > 0 || synthesizer.isSpeaking
        if !isSpeaking {
            lastEnded = nil
            engine.pause()
        }
    }
}

private final class SpeechObserver: NSObject, AVSpeechSynthesizerDelegate {
    var onEnd: (() -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { onEnd?() }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { onEnd?() }
}
