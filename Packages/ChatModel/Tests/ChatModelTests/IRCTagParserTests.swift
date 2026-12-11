import Testing
@testable import ChatModel

@Suite("IRCTagParser")
struct IRCTagParserTests {

    @Test("Unescapes IRCv3 tag escapes")
    func unescapesTagValues() {
        #expect(IRCTagParser.unescapeTagValue("hello\\sworld") == "hello world")
        #expect(IRCTagParser.unescapeTagValue("a\\:b\\\\c\\rd\\ne") == "a;b\\c\rd\ne")
        #expect(IRCTagParser.unescapeTagValue("plain") == "plain")
        #expect(IRCTagParser.unescapeTagValue("trailing\\") == "trailing\\")
    }

    @Test("Strips CTCP ACTION wrapper and preserves non-ACTION text")
    func stripsActionWrapper() {
        let action = IRCTagParser.stripActionWrapper("\u{01}ACTION waves Kappa\u{01}")
        #expect(action.isAction == true)
        #expect(action.text == "waves Kappa")

        let normal = IRCTagParser.stripActionWrapper("hello Kappa")
        #expect(normal.isAction == false)
        #expect(normal.text == "hello Kappa")
    }

    @Test("Parses emote spans sorted, deduplicated against overlaps, and bounds-checked")
    func parsesEmoteSpans() {
        // Out of order, overlapping, negative, and out-of-bounds entries.
        let tag = "1902:10-14/25:0-4,3-6,-1-2,50-55"
        let spans = IRCTagParser.parseEmoteSpans(tag, scalarCount: 20)
        #expect(spans == [
            IRCEmoteOccurrence(id: "25", start: 0, end: 4),
            IRCEmoteOccurrence(id: "1902", start: 10, end: 14),
        ])
    }

    @Test("Handles non-BMP emoji scalar offsets before a Twitch emote")
    func handlesNonBMPEmojiOffsets() {
        // "🔥 Kappa" → scalars: [🔥(0), ' '(1), K(2), a(3), p(4), p(5), a(6)]
        let text = "🔥 Kappa"
        let scalars = Array(text.unicodeScalars)
        let spans = IRCTagParser.parseEmoteSpans("25:2-6", scalarCount: scalars.count)
        #expect(spans == [IRCEmoteOccurrence(id: "25", start: 2, end: 6)])
        let sliced = String(String.UnicodeScalarView(scalars[spans[0].start...spans[0].end]))
        #expect(sliced == "Kappa")
    }
}
