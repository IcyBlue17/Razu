import Foundation
import RazuCore

/// Parses LRC, including multiple timestamps per line, `[offset:]` and enhanced
/// `<mm:ss.xx>` word timing.
public enum LRCParser {
    public static func parse(_ text: String) -> Lyrics {
        var offset: TimeInterval = 0
        var lines: [Lyrics.Line] = []
        var plain: [String] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine)
            var stamps: [TimeInterval] = []

            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex) ..< close]
                rest = rest[rest.index(after: close)...]
                if let time = TimeTag.seconds(from: tag, lrc: true) {
                    stamps.append(time)
                } else if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    // Positive offsets make lyrics appear sooner.
                    offset = -ms / 1000
                }
            }

            if stamps.isEmpty {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if !line.isEmpty, !line.hasPrefix("[") {
                    plain.append(line)
                }
                continue
            }

            let (body, words) = parseWords(rest)
            for stamp in stamps {
                lines.append(Lyrics.Line(start: max(0, stamp + offset), text: body, words: words))
            }
        }

        guard !lines.isEmpty else {
            return Lyrics(lines: plain.map { Lyrics.Line(start: 0, text: $0) }, timing: .unsynced)
        }

        lines.sort { $0.start < $1.start }
        for index in lines.indices.dropLast() {
            lines[index].end = lines[index + 1].start
        }
        // The last word of a line has no closing tag; let it run until the line ends.
        for index in lines.indices {
            guard let end = lines[index].end, let last = lines[index].words.indices.last,
                  lines[index].words[last].end <= lines[index].words[last].start
            else { continue }
            lines[index].words[last].end = end
        }
        let hasWords = lines.contains { !$0.words.isEmpty }
        return Lyrics(lines: lines, timing: hasWords ? .word : .line)
    }

    /// Attaches a translation LRC to `lyrics` by matching timestamps.
    public static func merging(translation: String, into lyrics: Lyrics, tolerance: TimeInterval = 0.1) -> Lyrics {
        let translated = parse(translation).lines.filter { !$0.text.isEmpty }
        guard !translated.isEmpty else { return lyrics }

        var result = lyrics
        for index in result.lines.indices {
            let start = result.lines[index].start
            if let match = translated.first(where: { abs($0.start - start) <= tolerance }) {
                result.lines[index].translation = match.text
            }
        }
        return result
    }

    /// Splits `<00:01.00>Hel<00:01.20>lo` into words; returns the plain text too.
    private static func parseWords(_ body: Substring) -> (String, [Lyrics.Word]) {
        guard body.contains("<") else {
            return (body.trimmingCharacters(in: .whitespaces), [])
        }

        var words: [(start: TimeInterval, text: String)] = []
        var rest = body
        var plain = ""
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let leading = rest[..<open]
            if !leading.isEmpty {
                plain += leading
                if !words.isEmpty {
                    words[words.count - 1].text += leading
                }
            }
            let tag = rest[rest.index(after: open) ..< close]
            rest = rest[rest.index(after: close)...]
            if let time = TimeTag.seconds(from: tag, lrc: true) {
                words.append((time, ""))
            }
        }
        plain += rest
        if !words.isEmpty {
            words[words.count - 1].text += rest
        }

        let timed = words.enumerated().compactMap { index, word -> Lyrics.Word? in
            guard !word.text.isEmpty else { return nil }
            let end = index + 1 < words.count ? words[index + 1].start : word.start
            return Lyrics.Word(start: word.start, end: end, text: word.text)
        }
        return (plain.trimmingCharacters(in: .whitespaces), timed)
    }
}
