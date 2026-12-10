import Foundation

/// A normalised "title — artist" key used to recognise the same song across sources.
///
/// Normalisation folds case, diacritics and full-width characters, drops "feat." credits
/// and punctuation, and keeps only the first credited artist, so that
/// `"Ｌｅｍｏｎ (feat. X)" / "米津玄師, Y"` and `"lemon" / "米津玄師"` produce the same key.
/// Version markers such as "Live" or "Remix" are kept: those are different recordings.
public struct MatchKey: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(title: String, artist: String) {
        let title = Self.normalise(Self.removingFeaturing(from: title))
        let artist = Self.normalise(Self.primaryArtist(of: artist))
        self.rawValue = "\(title)|\(artist)"
    }
}

extension MatchKey {
    private static let artistSeparators = [",", "，", "、", "/", "&", " x ", " X ", ";", " feat. ", " ft. ", " featuring "]
    private static let featuringPattern = #"[\(\[（【]\s*(feat\.?|ft\.?|featuring)\s[^\)\]）】]*[\)\]）】]"#

    static func primaryArtist(of artist: String) -> String {
        var primary = artist
        for separator in artistSeparators {
            if let range = primary.range(of: separator, options: .caseInsensitive) {
                primary = String(primary[..<range.lowerBound])
            }
        }
        return primary
    }

    static func removingFeaturing(from title: String) -> String {
        title.replacingOccurrences(of: featuringPattern, with: "", options: [.regularExpression, .caseInsensitive])
    }

    static func normalise(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let scalars = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(scalars)
    }
}
