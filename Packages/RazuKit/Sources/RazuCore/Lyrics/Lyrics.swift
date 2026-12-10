import Foundation

/// Lyrics in a source-independent shape.
public struct Lyrics: Hashable, Sendable {
    public var lines: [Line]
    public var timing: Timing

    public init(lines: [Line], timing: Timing) {
        self.lines = lines
        self.timing = timing
    }

    public enum Timing: String, Hashable, Sendable {
        /// No timestamps; show as static text.
        case unsynced
        /// One timestamp per line.
        case line
        /// Timestamps per word or syllable.
        case word
    }

    public struct Line: Hashable, Sendable {
        public var start: TimeInterval
        public var end: TimeInterval?
        public var text: String
        public var translation: String?
        /// Empty unless `timing == .word`.
        public var words: [Word]
        /// Background vocals or a second singer, when the source marks them.
        public var isSecondaryVoice: Bool

        public init(
            start: TimeInterval,
            end: TimeInterval? = nil,
            text: String,
            translation: String? = nil,
            words: [Word] = [],
            isSecondaryVoice: Bool = false
        ) {
            self.start = start
            self.end = end
            self.text = text
            self.translation = translation
            self.words = words
            self.isSecondaryVoice = isSecondaryVoice
        }
    }

    public struct Word: Hashable, Sendable {
        public var start: TimeInterval
        public var end: TimeInterval
        public var text: String

        public init(start: TimeInterval, end: TimeInterval, text: String) {
            self.start = start
            self.end = end
            self.text = text
        }
    }
}

extension Lyrics {
    /// Index of the line being sung at `time`, if any.
    public func lineIndex(at time: TimeInterval) -> Int? {
        guard timing != .unsynced else { return nil }
        return lines.lastIndex { $0.start <= time }
    }
}
