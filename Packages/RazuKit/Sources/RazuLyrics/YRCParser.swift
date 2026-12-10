import Foundation
import RazuCore

/// Parses NetEase's word-timed "yrc" format:
///
///     [16210,3460](16210,670,0)还(16880,410,0)没
///
/// Line tags are `[start ms, duration ms]`; word tags are `(start ms, duration ms, 0)`.
public enum YRCParser {
    public static func parse(_ text: String) -> Lyrics? {
        var lines: [Lyrics.Line] = []

        for rawLine in text.split(whereSeparator: \.isNewline) where rawLine.hasPrefix("[") {
            guard let close = rawLine.firstIndex(of: "]") else { continue }
            let header = milliseconds(rawLine[rawLine.index(after: rawLine.startIndex) ..< close])
            guard header.count >= 2 else { continue }

            let body = String(rawLine[rawLine.index(after: close)...])
            let words = Self.words(in: body)

            lines.append(Lyrics.Line(
                start: header[0],
                end: header[0] + header[1],
                text: words.map(\.text).joined().trimmingCharacters(in: .whitespaces),
                words: words
            ))
        }

        guard !lines.isEmpty else { return nil }
        return Lyrics(lines: lines.sorted { $0.start < $1.start }, timing: .word)
    }

    /// Word tags are matched exactly, so lyrics that contain "(" keep their text.
    // swiftlint:disable:next force_try
    private nonisolated(unsafe) static let wordTag = try! NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)"#)

    static func words(in body: String) -> [Lyrics.Word] {
        let text = body as NSString
        let matches = wordTag.matches(in: body, range: NSRange(location: 0, length: text.length))
        return matches.enumerated().compactMap { index, match in
            guard let start = Double(text.substring(with: match.range(at: 1))),
                  let length = Double(text.substring(with: match.range(at: 2)))
            else { return nil }
            let textStart = match.range.location + match.range.length
            let textEnd = index + 1 < matches.count ? matches[index + 1].range.location : text.length
            let word = text.substring(with: NSRange(location: textStart, length: textEnd - textStart))
            guard !word.isEmpty else { return nil }
            return Lyrics.Word(start: start / 1000, end: (start + length) / 1000, text: word)
        }
    }

    private static func milliseconds(_ text: Substring) -> [TimeInterval] {
        text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.map { $0 / 1000 }
    }
}
