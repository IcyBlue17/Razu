/// A sort key that always has room for another key between any two keys.
///
/// Keys are base-62 strings compared lexicographically, following David Greenspan's
/// "Implementing Fractional Indexing". Moving or inserting a row writes one key and
/// leaves every other row untouched, which keeps reorders cheap and sync-friendly.
public struct FractionalIndex: RawRepresentable, Hashable, Codable, Sendable, Comparable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension FractionalIndex {
    private static let digits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
    private static let base = digits.count

    /// The key for the first row of an empty list.
    public static let initial = between(nil, nil)

    /// A key strictly between `lower` and `upper`. Pass `nil` for an open end.
    ///
    /// - Precondition: `lower < upper` when both are given.
    public static func between(_ lower: Self?, _ upper: Self?) -> Self {
        if let lower, let upper {
            precondition(lower < upper, "FractionalIndex: \(lower.rawValue) must sort before \(upper.rawValue)")
        }
        let key = midpoint(Array(lower?.rawValue ?? ""), upper.map { Array($0.rawValue) })
        return Self(rawValue: String(key))
    }

    /// The key that goes after `key`.
    public static func after(_ key: Self?) -> Self {
        between(key, nil)
    }

    /// The key that goes before `key`.
    public static func before(_ key: Self?) -> Self {
        between(nil, key)
    }

    /// `count` ascending keys of equal length, spread evenly over the key space.
    ///
    /// Used when importing a whole playlist at once, so a 2 000-song playlist gets
    /// short two-character keys instead of keys that grow with every append.
    public static func evenlySpaced(count: Int) -> [Self] {
        guard count > 0 else { return [] }
        var width = 1
        var capacity = base - 1
        while capacity < count {
            width += 1
            capacity = capacity * base + (base - 1)
        }
        let span = capacity + 1
        return (1 ... count).map { index in
            var value = index * span / (count + 1)
            var characters = [Character](repeating: digits[0], count: width)
            for position in stride(from: width - 1, through: 0, by: -1) {
                characters[position] = digits[value % base]
                value /= base
            }
            while characters.count > 1, characters.last == digits[0] {
                characters.removeLast()
            }
            return Self(rawValue: String(characters))
        }
    }

    private static func digitValue(_ character: Character) -> Int {
        // Keys are only ever produced by this type; treat anything foreign as the lowest digit.
        digits.firstIndex(of: character) ?? 0
    }

    /// Greenspan's midpoint over fractional digit strings with no trailing zero digit.
    private static func midpoint(_ lower: [Character], _ upper: [Character]?) -> [Character] {
        if let upper {
            var shared = 0
            while (shared < lower.count ? lower[shared] : digits[0]) == upper[shared] {
                shared += 1
            }
            if shared > 0 {
                let rest = midpoint(Array(lower.dropFirst(shared)), Array(upper.dropFirst(shared)))
                return Array(upper.prefix(shared)) + rest
            }
        }

        let lowerDigit = lower.first.map(digitValue) ?? 0
        let upperDigit = upper?.first.map(digitValue) ?? base

        if upperDigit - lowerDigit > 1 {
            return [digits[(lowerDigit + upperDigit + 1) / 2]]
        }
        if let upper, upper.count > 1 {
            return [upper[0]]
        }
        return [digits[lowerDigit]] + midpoint(Array(lower.dropFirst()), nil)
    }
}
