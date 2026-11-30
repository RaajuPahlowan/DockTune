import Foundation

struct LyricLine: Equatable, Identifiable {
    let id: Int
    let time: Double
    let text: String
}

struct LyricsRecord: Decodable {
    let syncedLyrics: String?
    let plainLyrics: String?
    let instrumental: Bool?
}

func parseLRC(_ source: String) -> [LyricLine] {
    let pattern = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)
    let offsetPattern = try! NSRegularExpression(pattern: #"(?i)\[offset:([+-]?\d+)\]"#)
    let whole = source as NSString
    let offset = offsetPattern.firstMatch(in: source, range: NSRange(location: 0, length: whole.length)).flatMap { Double(whole.substring(with: $0.range(at: 1))) } ?? 0
    var entries: [(Double, String)] = []
    for line in source.components(separatedBy: .newlines) {
        let ns = line as NSString
        let matches = pattern.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { continue }
        let text = ns.substring(from: NSMaxRange(last.range)).trimmingCharacters(in: .whitespaces)
        for match in matches {
            guard let m = Double(ns.substring(with: match.range(at: 1))), let s = Double(ns.substring(with: match.range(at: 2))) else { continue }
            entries.append((max(0, m * 60 + s + offset / 1000), text))
        }
    }
    return entries.sorted { $0.0 < $1.0 }.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
}
