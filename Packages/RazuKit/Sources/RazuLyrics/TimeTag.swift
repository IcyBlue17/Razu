import Foundation

/// Parses the time formats used by LRC and TTML into seconds.
enum TimeTag {
    /// `mm:ss.xx`, `h:mm:ss.xxx`, `ss.xxx` or `ss.xxxs`. With `lrc`, `mm:ss:xx` is also
    /// read as minutes, seconds and hundredths, as some LRC files write it.
    static func seconds(from text: Substring, lrc: Bool = false) -> TimeInterval? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("s") {
            text.removeLast()
        }

        // Some LRC files write the fraction after a colon: [01:02:50] means 1m 2.50s.
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if lrc, parts.count == 3, parts[2].count == 2, !text.contains(".") {
            guard let minutes = Double(parts[0]), let seconds = Double(parts[1]), let hundredths = Double(parts[2])
            else { return nil }
            return minutes * 60 + seconds + hundredths / 100
        }

        var total: TimeInterval = 0
        for part in parts {
            guard let value = Double(part) else { return nil }
            total = total * 60 + value
        }
        return total
    }

    static func seconds(from text: String) -> TimeInterval? {
        seconds(from: Substring(text))
    }
}
