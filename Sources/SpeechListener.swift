import AVFoundation
import Observation
import Speech

enum ListenError: LocalizedError {
    case microphoneDenied, languageUnsupported, audioUnavailable
    var errorDescription: String? {
        switch self {
        case .microphoneDenied: "沒有麥克風權限，請到「設定 → App → 賈維斯」開啟。"
        case .languageUnsupported: "這支手機不支援離線中文辨識，請改用打字。"
        case .audioUnavailable: "麥克風目前無法使用，請再試一次或改用打字。"
        }
    }
}

/// 兩種離線引擎：對話用的優先；手機不支援時改用聽寫引擎。
enum SpeechEngine {
    case conversation(SpeechTranscriber)
    case dictation(DictationTranscriber)

    var module: any SpeechModule {
        switch self {
        case .conversation(let transcriber): transcriber
        case .dictation(let transcriber): transcriber
        }
    }

    static func taiwanese() async -> SpeechEngine? {
        let taiwan = Locale(identifier: "zh-TW")
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: taiwan),
           isTaiwan(locale) {
            return .conversation(SpeechTranscriber(locale: locale, preset: .progressiveTranscription))
        }
        if let locale = await DictationTranscriber.supportedLocale(equivalentTo: taiwan), isTaiwan(locale) {
            return .dictation(DictationTranscriber(locale: locale, preset: .progressiveShortDictation))
        }
        return nil
    }

    /// 避免系統用香港或中國的語言代替。
    private static func isTaiwan(_ locale: Locale) -> Bool { locale.region == .taiwan }
}

/// 離線聽寫：說完停頓約 1.5 秒就自動結束。
@MainActor
@Observable
final class SpeechListener {
    enum Phase { case idle, preparing, listening }

    private(set) var phase = Phase.idle
    private(set) var transcript = ""
    @ObservationIgnored private var lastChange = Date()
    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private var settled = ""

    func finish() { stopRequested = true }

    private func heard(_ text: String, isFinal: Bool) {
        if isFinal { settled += text }
        transcript = isFinal ? settled : settled + text
        lastChange = Date()
    }

    func listen() async throws -> String {
        guard phase == .idle else { return "" }
        phase = .preparing
        Butler.shared.isListening = true
        transcript = ""
        settled = ""
        stopRequested = false
        defer {
            phase = .idle
            Butler.shared.isListening = false
        }

        guard await AVAudioApplication.requestRecordPermission() else { throw ListenError.microphoneDenied }
        guard let engine = await SpeechEngine.taiwanese() else { throw ListenError.languageUnsupported }

        if let request = try await AssetInventory.assetInstallationRequest(supporting: [engine.module]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [engine.module])
        else { throw ListenError.audioUnavailable }

        let analyzer = SpeechAnalyzer(modules: [engine.module])
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let microphone = MicrophoneTap(target: format, input: input)
        defer { microphone.stop() }

        let results = Task { @MainActor in
            switch engine {
            case .conversation(let transcriber):
                for try await result in transcriber.results {
                    heard(String(result.text.characters), isFinal: result.isFinal)
                }
            case .dictation(let transcriber):
                for try await result in transcriber.results {
                    heard(String(result.text.characters), isFinal: result.isFinal)
                }
            }
        }
        defer { results.cancel() }

        try await analyzer.start(inputSequence: stream)
        try microphone.start()
        phase = .listening
        let began = Date()
        lastChange = began

        while !stopRequested && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            let quiet = Date().timeIntervalSince(lastChange)
            if quiet > (transcript.isEmpty ? 8 : 1.5) || Date().timeIntervalSince(began) > 45 { break }
        }

        microphone.stop()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try? await results.value
        return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 把麥克風聲音轉成辨識引擎要的格式。回呼在音訊執行緒上，所以不綁主執行緒。
private final class MicrophoneTap: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let target: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private var running = false

    init(target: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation) {
        self.target = target
        self.input = input
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)

        let node = engine.inputNode
        let source = node.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let converter = AVAudioConverter(from: source, to: target) else { throw ListenError.audioUnavailable }
        converter.primeMethod = .none

        node.installTap(onBus: 0, bufferSize: 4096, format: source) { [target, input] buffer, _ in
            let capacity = AVAudioFrameCount(
                (Double(buffer.frameLength) * target.sampleRate / source.sampleRate).rounded(.up)) + 16
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var supplied = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                status.pointee = supplied ? .noDataNow : .haveData
                defer { supplied = true }
                return supplied ? nil : buffer
            }
            if error == nil, output.frameLength > 0 { input.yield(AnalyzerInput(buffer: output)) }
        }
        running = true
        engine.prepare()
        try engine.start()
    }

    func stop() {
        if running {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            running = false
        }
        input.finish()
    }
}
