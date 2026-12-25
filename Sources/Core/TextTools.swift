import Foundation

enum TextTools {
    /// 中文沒有空格分詞，用相鄰兩字當比對單位。
    static func bigrams(_ text: String) -> Set<String> {
        let chars = text.lowercased().filter { $0.isLetter || $0.isNumber }.map(String.init)
        guard chars.count > 1 else { return Set(chars) }
        return Set(zip(chars, chars.dropFirst()).map { $0 + $1 })
    }

    /// a 有多少比例出現在 b 裡。
    static func containment(_ a: Set<String>, in b: Set<String>) -> Double {
        a.isEmpty ? 0 : Double(a.intersection(b).count) / Double(a.count)
    }

    /// 每個子句至少一半用字（相鄰兩字）要出現在原文，避免整句被憑空加進來。
    /// 只比對用字，看不出語意被改寫，例如把「否認」寫成「承認」。
    static func isGrounded(_ summary: String, in source: String) -> Bool {
        let known = bigrams(source)
        return summary.components(separatedBy: CharacterSet(charactersIn: "，。！？；：、,!?;\n"))
            .map(bigrams)
            .allSatisfy { $0.count < 4 || containment($0, in: known) >= 0.5 }
    }

    /// 每個符合處回傳 [整段, 群組1, 群組2…]。
    static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }

    static func stripHTML(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, char) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
                               ("&#39;", "'"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: char)
        }
        return text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func numbers(in text: String) -> Set<String> {
        let plain = text.replacingOccurrences(of: ",", with: "")
        let regex = try! NSRegularExpression(pattern: "[0-9]+(?:\\.[0-9]+)?")
        return Set(regex.matches(in: plain, range: NSRange(plain.startIndex..., in: plain))
            .compactMap { Range($0.range, in: plain).map { String(plain[$0]) } })
    }

    /// 取前幾個完整句子；結尾被媒體截斷的半句會丟掉。
    static func leadingSentences(_ text: String, count: Int = 2) -> String {
        var sentences: [String] = []
        var current = ""
        for char in text {
            current.append(char)
            if "。！？".contains(char) {
                sentences.append(current)
                current = ""
                if sentences.count == count { break }
            }
        }
        if !sentences.isEmpty { return sentences.joined() }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: ".… "))
    }
}
