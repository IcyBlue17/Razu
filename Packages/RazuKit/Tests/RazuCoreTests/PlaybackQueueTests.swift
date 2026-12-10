@testable import RazuCore
import Testing

struct PlaybackQueueTests {
    func items(_ titles: String...) -> [QueueItem] {
        titles.map { QueueItem(track: Track(title: $0, artist: "A"), candidates: []) }
    }

    @Test func advancesAndStopsAtTheEnd() {
        var queue = PlaybackQueue()
        queue.replace(with: items("1", "2"))
        #expect(queue.advance()?.track.title == "2")
        #expect(queue.advance() == nil)
    }

    @Test func repeatAllWraps() {
        var queue = PlaybackQueue()
        queue.replace(with: items("1", "2"), startingAt: 1)
        queue.repeatMode = .all
        #expect(queue.advance()?.track.title == "1")
    }

    @Test func repeatOneRepeatsUnlessSkipped() {
        var queue = PlaybackQueue()
        queue.replace(with: items("1", "2"))
        queue.repeatMode = .one
        #expect(queue.advance()?.track.title == "1")
        #expect(queue.advance(userInitiated: true)?.track.title == "2")
    }

    @Test func shuffleKeepsCurrentFirstAndRestores() {
        var queue = PlaybackQueue()
        let original = items("1", "2", "3", "4", "5")
        queue.replace(with: original, startingAt: 2)
        queue.setShuffled(true)
        #expect(queue.current?.track.title == "3")
        #expect(queue.currentIndex == 0)
        #expect(Set(queue.items.map(\.id)) == Set(original.map(\.id)))

        queue.setShuffled(false)
        #expect(queue.items.map(\.id) == original.map(\.id))
        #expect(queue.currentIndex == 2)
    }

    @Test func playNextInsertsAfterCurrent() {
        var queue = PlaybackQueue()
        queue.replace(with: items("1", "2"))
        queue.playNext(items("x"))
        #expect(queue.items.map(\.track.title) == ["1", "x", "2"])
    }

    @Test func movingUpcomingKeepsCurrentAndHistory() {
        var queue = PlaybackQueue()
        queue.replace(with: items("1", "2", "3", "4", "5"), startingAt: 1)
        let last = queue.items[4].id
        queue.moveUpcoming(last, to: 0)
        #expect(queue.items.map(\.track.title) == ["1", "2", "5", "3", "4"])
        #expect(queue.current?.track.title == "2")

        queue.moveUpcoming(queue.items[0].id, to: 0)
        #expect(queue.items.map(\.track.title) == ["1", "2", "5", "3", "4"])

        queue.moveUpcoming(last, to: 99)
        #expect(queue.items.map(\.track.title) == ["1", "2", "3", "4", "5"])
    }

    @Test func removingEarlierItemKeepsCurrent() {
        var queue = PlaybackQueue()
        let list = items("1", "2", "3")
        queue.replace(with: list, startingAt: 2)
        queue.remove(list[0].id)
        #expect(queue.current?.track.title == "3")
    }
}
