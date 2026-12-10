import Foundation
import RazuCore
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Parses Apple Music's TTML lyrics (line- or syllable-timed, with translations and
/// background vocals).
public enum TTMLParser {
    public enum Failure: Error {
        case malformed(String?)
    }

    public static func parse(_ ttml: String) throws -> Lyrics {
        let parser = XMLParser(data: Data(ttml.utf8))
        let builder = Builder()
        parser.delegate = builder
        guard parser.parse() else {
            throw Failure.malformed(parser.parserError?.localizedDescription)
        }
        return builder.lyrics
    }
}

private final class Builder: NSObject, XMLParserDelegate {
    private struct Span {
        var begin: TimeInterval?
        var end: TimeInterval?
        var isBackground: Bool
        var text = ""
        var hasChildren = false
    }

    private struct PendingLine {
        var begin: TimeInterval
        var end: TimeInterval?
        var key: String?
        var plainText = ""
        var words: [Lyrics.Word] = []
        var backgroundWords: [Lyrics.Word] = []
    }

    private var timing: Lyrics.Timing = .line
    private var lines: [(key: String?, line: Lyrics.Line)] = []
    private var translations: [String: String] = [:]

    private var line: PendingLine?
    private var spans: [Span] = []
    private var translationKey: String?
    /// Only `<translation>` texts are translations; `<transliteration>` uses the same shape.
    private var isInsideTranslation = false
    private var translationText = ""

    var lyrics: Lyrics {
        var result = lines
            .map { entry -> Lyrics.Line in
                var line = entry.line
                if let key = entry.key, !line.isSecondaryVoice {
                    line.translation = translations[key]
                }
                return line
            }
            .sorted { $0.start < $1.start }
        if timing == .unsynced {
            for index in result.indices {
                result[index].start = 0
            }
        }
        return Lyrics(lines: result, timing: timing)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement element: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        switch element {
        case "tt":
            switch attributes["itunes:timing"]?.lowercased() {
            case "word": timing = .word
            case "none": timing = .unsynced
            default: timing = .line
            }
        case "translation":
            isInsideTranslation = true
        case "text" where attributes["for"] != nil && isInsideTranslation:
            translationKey = attributes["for"]
            translationText = ""
        case "p":
            line = PendingLine(
                begin: attributes["begin"].flatMap(TimeTag.seconds(from:)) ?? 0,
                end: attributes["end"].flatMap(TimeTag.seconds(from:)),
                key: attributes["itunes:key"]
            )
        case "span" where line != nil:
            if !spans.isEmpty {
                spans[spans.count - 1].hasChildren = true
            }
            spans.append(Span(
                begin: attributes["begin"].flatMap(TimeTag.seconds(from:)),
                end: attributes["end"].flatMap(TimeTag.seconds(from:)),
                isBackground: attributes["ttm:role"] == "x-bg" || (spans.last?.isBackground ?? false)
            ))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if translationKey != nil {
            translationText += string
            return
        }
        guard line != nil else { return }

        let isWhitespace = string.allSatisfy(\.isWhitespace)
        if isWhitespace, spans.last?.hasChildren ?? true {
            appendSpaceToLastWord(background: spans.last?.isBackground ?? false)
        } else if !spans.isEmpty {
            spans[spans.count - 1].text += string
        } else {
            line?.plainText += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        switch element {
        case "translation":
            isInsideTranslation = false
        case "text" where translationKey != nil:
            if let key = translationKey, translations[key] == nil {
                translations[key] = translationText.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            translationKey = nil
        case "span" where line != nil:
            let span = spans.removeLast()
            guard !span.hasChildren, !span.text.isEmpty, let begin = span.begin, let end = span.end else { return }
            let word = Lyrics.Word(start: begin, end: end, text: span.text)
            if span.isBackground {
                line?.backgroundWords.append(word)
            } else {
                line?.words.append(word)
            }
        case "p":
            if let line {
                finish(line)
            }
            line = nil
            spans = []
        default:
            break
        }
    }

    private func appendSpaceToLastWord(background: Bool) {
        if background {
            if let last = line?.backgroundWords.indices.last {
                line?.backgroundWords[last].text += " "
            }
        } else if let last = line?.words.indices.last {
            line?.words[last].text += " "
        } else {
            line?.plainText += " "
        }
    }

    private func finish(_ pending: PendingLine) {
        let text = pending.words.isEmpty
            ? pending.plainText
            : pending.words.map(\.text).joined()
        lines.append((pending.key, Lyrics.Line(
            start: pending.begin,
            end: pending.end,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            words: pending.words
        )))

        if let first = pending.backgroundWords.first {
            lines.append((pending.key, Lyrics.Line(
                start: first.start,
                end: pending.backgroundWords.last?.end,
                text: pending.backgroundWords.map(\.text).joined().trimmingCharacters(in: .whitespaces),
                words: pending.backgroundWords,
                isSecondaryVoice: true
            )))
        }
    }
}
