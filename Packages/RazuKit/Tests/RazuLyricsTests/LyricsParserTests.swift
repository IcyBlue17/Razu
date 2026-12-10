import Foundation
import RazuCore
@testable import RazuLyrics
import Testing

struct LRCParserTests {
    @Test func parsesRepeatedTimestampsAndSorts() {
        let lyrics = LRCParser.parse("""
        [ti:Song]
        [00:12.00][01:30.50]副歌
        [00:05.10]第一句
        """)
        #expect(lyrics.timing == .line)
        #expect(lyrics.lines.map(\.text) == ["第一句", "副歌", "副歌"])
        #expect(lyrics.lines.map(\.start) == [5.1, 12, 90.5])
        #expect(lyrics.lines[0].end == 12)
    }

    @Test func appliesOffset() {
        let lyrics = LRCParser.parse("[offset:500]\n[00:10.00]line")
        #expect(lyrics.lines[0].start == 9.5)
    }

    @Test func parsesEnhancedWordTiming() {
        let lyrics = LRCParser.parse("[00:01.00]<00:01.00>Hel<00:01.50>lo <00:02.00>world")
        #expect(lyrics.timing == .word)
        #expect(lyrics.lines[0].text == "Hello world")
        #expect(lyrics.lines[0].words.map(\.text) == ["Hel", "lo ", "world"])
        #expect(lyrics.lines[0].words[1].end == 2)
    }

    @Test func mergesTranslation() {
        let original = LRCParser.parse("[00:01.00]Hello\n[00:03.00]World")
        let merged = LRCParser.merging(translation: "[00:01.00]你好\n[00:03.01]世界", into: original)
        #expect(merged.lines.map(\.translation) == ["你好", "世界"])
    }

    @Test func plainTextBecomesUnsynced() {
        let lyrics = LRCParser.parse("just\nwords")
        #expect(lyrics.timing == .unsynced)
        #expect(lyrics.lineIndex(at: 10) == nil)
    }
}

struct YRCParserTests {
    @Test func parsesNetEaseWordTiming() throws {
        let yrc = """
        {"t":0,"c":[{"tx":"作词: "}]}
        [16210,3460](16210,670,0)还(16880,410,0)没(17290,2380,0)好
        """
        let lyrics = try #require(YRCParser.parse(yrc))
        #expect(lyrics.timing == .word)
        #expect(lyrics.lines.count == 1)
        #expect(lyrics.lines[0].text == "还没好")
        #expect(lyrics.lines[0].start == 16.21)
        #expect(lyrics.lines[0].words.count == 3)
    }
}

extension YRCParserTests {
    @Test func keepsParenthesesInsideWords() throws {
        let lyrics = try #require(YRCParser.parse("[0,2000](0,1000,0)(Oh) (1000,1000,0)yeah"))
        #expect(lyrics.lines[0].text == "(Oh) yeah")
    }
}

struct TTMLParserTests {
    func fixture() throws -> String {
        let url = try #require(Bundle.module.url(forResource: "syllable", withExtension: "ttml", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func parsesSyllablesSpacingAndTranslations() throws {
        let lyrics = try TTMLParser.parse(fixture())
        #expect(lyrics.timing == .word)

        let main = lyrics.lines.filter { !$0.isSecondaryVoice }
        #expect(main.map(\.text) == ["Hello world", "Goodbye"])
        #expect(main[0].words.map(\.text) == ["Hel", "lo ", "world"])
        #expect(main[0].translation == "你好世界")
        #expect(main[1].start == 61.5)
    }

    @Test func separatesBackgroundVocals() throws {
        let lyrics = try TTMLParser.parse(fixture())
        let background = lyrics.lines.filter(\.isSecondaryVoice)
        #expect(background.map(\.text) == ["(hey hey)"])
        #expect(background[0].start == 3)
    }
}
