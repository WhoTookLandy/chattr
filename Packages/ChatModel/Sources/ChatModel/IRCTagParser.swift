import Foundation

/// One Twitch emote occurrence parsed from an IRC `emotes=` tag.
///
/// Offsets count Unicode scalar (code point) indices into the message body
/// (with any CTCP `/me` `ACTION` wrapper stripped first); `end` is inclusive.
public struct IRCEmoteOccurrence: Equatable, Sendable {
    public let id: String
    public let start: Int
    public let end: Int

    public init(id: String, start: Int, end: Int) {
        self.id = id
        self.start = start
        self.end = end
    }
}

/// Shared IRCv3 parsing helpers used by both signed-in history backfill
/// (`BackfillProvider`) and anonymous guest chat (`GuestIRC`), so tag
/// unescaping, `/me` unwrapping, and Twitch emote offsets stay identical.
public enum IRCTagParser {

    /// Strips CTCP `/me` ACTION framing (`\u{01}ACTION <text>\u{01}`).
    ///
    /// Twitch computes `emotes=` scalar offsets against the inner `<text>`,
    /// so stripping the wrapper first both prevents control bytes from
    /// rendering and keeps emote positions aligned.
    public static func stripActionWrapper(_ text: String) -> (text: String, isAction: Bool) {
        guard text.hasPrefix("\u{01}ACTION "), text.hasSuffix("\u{01}") else {
            return (text, false)
        }
        return (String(text.dropFirst(8).dropLast()), true)
    }

    /// Reverses IRCv3 tag-value escaping:
    /// `\:` → `;`, `\s` → ` `, `\\` → `\`, `\r` → CR, `\n` → LF; any other
    /// escaped character stands for itself.
    public static func unescapeTagValue(_ value: Substring) -> String {
        guard value.contains("\\") else { return String(value) }
        var result = ""
        result.reserveCapacity(value.count)
        var index = value.startIndex
        while index < value.endIndex {
            let character = value[index]
            index = value.index(after: index)
            guard character == "\\", index < value.endIndex else {
                result.append(character)
                continue
            }
            switch value[index] {
            case ":": result.append(";")
            case "s": result.append(" ")
            case "\\": result.append("\\")
            case "r": result.append("\r")
            case "n": result.append("\n")
            default: result.append(value[index])
            }
            index = value.index(after: index)
        }
        return result
    }

    /// Convenience overload accepting a `String`.
    public static func unescapeTagValue(_ value: String) -> String {
        unescapeTagValue(value[...])
    }

    /// Parses the IRC `emotes=` tag (`emoteId:start-end,start-end/emoteId:...`)
    /// into non-overlapping occurrences sorted by `start`.
    ///
    /// - Parameters:
    ///   - tag: Raw `emotes` tag value (nil/empty yields `[]`).
    ///   - scalarCount: Optional upper bound (`end < scalarCount`). Pass when
    ///     the message text is available to drop malformed/out-of-bounds spans.
    public static func parseEmoteSpans(
        _ tag: String?,
        scalarCount: Int? = nil
    ) -> [IRCEmoteOccurrence] {
        guard let tag, !tag.isEmpty else { return [] }

        var occurrences: [IRCEmoteOccurrence] = []
        for entry in tag.split(separator: "/") {
            let parts = entry.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, !parts[0].isEmpty else { continue }
            let emoteId = String(parts[0])
            for range in parts[1].split(separator: ",") {
                let bounds = range.split(separator: "-")
                guard bounds.count == 2,
                      let start = Int(bounds[0]),
                      let end = Int(bounds[1]),
                      start >= 0, start <= end
                else { continue }
                if let scalarCount, end >= scalarCount { continue }
                occurrences.append(IRCEmoteOccurrence(id: emoteId, start: start, end: end))
            }
        }

        occurrences.sort { $0.start < $1.start }
        var nonOverlapping: [IRCEmoteOccurrence] = []
        nonOverlapping.reserveCapacity(occurrences.count)
        for occurrence in occurrences {
            if let last = nonOverlapping.last, occurrence.start <= last.end { continue }
            nonOverlapping.append(occurrence)
        }
        return nonOverlapping
    }
}
