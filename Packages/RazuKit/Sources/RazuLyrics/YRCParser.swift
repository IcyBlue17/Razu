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

            var words: [Lyrics.Word] = []
            var rest = rawLine[rawLine.index(after: close)...]
            while let open = rest.firstIndex(of: "("), let end = rest[open...].firstIndex(of: ")") {
                let timing = milliseconds(rest[rest.index(after: open) ..< end])
                rest = rest[rest.index(after: end)...]
                let next = rest.firstIndex(of: "(") ?? rest.endIndex
                let word = String(rest[..<next])
                rest = rest[next...]
                guard timing.count >= 2, !word.isEmpty else { continue }
                words.append(Lyrics.Word(start: timing[0], end: timing[0] + timing[1], text: word))
            }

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

    private static func milliseconds(_ text: Substring) -> [TimeInterval] {
        text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.map { $0 / 1000 }
    }
}
