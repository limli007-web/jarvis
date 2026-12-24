import Foundation

/// 把畫面上的文字改成適合唸出來的樣子，並切成短句，第一句才能快點出聲。
enum SpokenText {
    static func normalize(_ text: String) -> String {
        var result = text
        for (pattern, template) in [
            ("https?://\\S+", ""),
            ("(?<=[0-9]),(?=[0-9]{3})", ""),
            ("([0-9]{1,2}):00(?![0-9])", "$1點整"),
            ("([0-9]{1,2}):0([0-9])(?![0-9])", "$1點零$2分"),
            ("([0-9]{1,2}):([0-9]{2})(?![0-9])", "$1點$2分"),
            ("([0-9]+(?:\\.[0-9]+)?)[%％]", "百分之$1"),
        ] {
            result = result.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func chunks(_ text: String, limit: Int = 45) -> [String] {
        var chunks: [String] = []
        var current = ""
        func flush() {
            let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if piece.contains(where: { $0.isLetter || $0.isNumber }) { chunks.append(piece) }
            current = ""
        }
        for char in normalize(text) {
            current.append(char)
            if "。！？；!?\n".contains(char) || ("，、,".contains(char) && current.count >= limit) { flush() }
        }
        flush()
        return chunks
    }
}
