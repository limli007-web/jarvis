import AVFoundation

/// 六種內建的自然聲音，加上系統聲音。說明依實測的音高與起伏標示。
enum VoiceChoice: Int, CaseIterable, Identifiable {
    case one = 41, two = 11, three = 54, four = 3, five = 14, six = 31, system = -1

    static let key = "voiceChoice"
    static let speedKey = "voiceSpeed"
    static let fallback = VoiceChoice.two

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .one: "一號（高音、活潑）"
        case .two: "二號（高音、平穩）"
        case .three: "三號（偏高、柔和）"
        case .four: "四號（中高、平穩）"
        case .five: "五號（中音、自然）"
        case .six: "六號（低柔、中性）"
        case .system: "iPhone 系統聲音"
        }
    }

    static var current: VoiceChoice {
        guard let stored = UserDefaults.standard.object(forKey: key) as? Int else { return fallback }
        return VoiceChoice(rawValue: stored) ?? fallback
    }
}

/// 百分比；存成整數是因為 AppStorage 不支援小數。
enum VoiceSpeed: Int, CaseIterable, Identifiable {
    case slow = 88, normal = 96, fast = 110

    var id: Int { rawValue }
    var factor: Float { Float(rawValue) / 100 }
    var label: String {
        switch self {
        case .slow: "慢"
        case .normal: "正常"
        case .fast: "快"
        }
    }

    static var current: VoiceSpeed {
        VoiceSpeed(rawValue: UserDefaults.standard.integer(forKey: VoiceChoice.speedKey)) ?? .normal
    }
}
