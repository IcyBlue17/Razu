@testable import RazuCore
import Testing

struct FractionalIndexTests {
    @Test func keysStaySortedUnderRandomInserts() {
        var generator = SystemRandomNumberGenerator()
        var keys: [FractionalIndex] = []
        for _ in 0 ..< 2000 {
            let slot = Int.random(in: 0 ... keys.count, using: &generator)
            let lower = slot > 0 ? keys[slot - 1] : nil
            let upper = slot < keys.count ? keys[slot] : nil
            let key = FractionalIndex.between(lower, upper)
            if let lower {
                #expect(lower < key)
            }
            if let upper {
                #expect(key < upper)
            }
            #expect(!key.rawValue.hasSuffix("0"))
            keys.insert(key, at: slot)
        }
        #expect(keys == keys.sorted())
    }

    @Test(arguments: [1, 2, 61, 62, 63, 2000, 10000])
    func evenlySpacedKeysAreSortedAndUnique(count: Int) {
        let keys = FractionalIndex.evenlySpaced(count: count)
        #expect(keys.count == count)
        #expect(keys == keys.sorted())
        #expect(Set(keys).count == count)
    }

    @Test func evenlySpacedKeysAreShort() {
        let keys = FractionalIndex.evenlySpaced(count: 2000)
        #expect(keys.allSatisfy { $0.rawValue.count <= 2 })
    }

    @Test func canInsertBeforeTheFirstEvenlySpacedKey() {
        let first = FractionalIndex.evenlySpaced(count: 2000)[0]
        #expect(FractionalIndex.before(first) < first)
    }
}
