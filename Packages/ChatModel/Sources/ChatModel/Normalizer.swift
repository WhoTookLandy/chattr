import Foundation
import EmoteSources

/// Pure (sync, stateless) normalization of `TwitchKit.ChatMessage` →
/// `ChatLine`. Caller passes in the EmoteIndex snapshot, current user
/// login, and any highlight keywords; the function returns a fully
/// display-ready `ChatLine` value.
///
/// ## Why this is not an instance / not an actor
///
/// The function has no per-instance state — every call is determined
/// entirely by its inputs. Making it a static free function:
///
///   - Removes the temptation to thread an instance through every view
///     layer that needs to renormalize.
///   - Keeps the test surface tiny: each test is a one-liner with
///     fixture-in / expectation-out.
///   - Sidesteps the actor-isolation question. The caller (usually a
///     `@MainActor @Observable` view model) reads `EmoteIndex.snapshot()`
///     *once* before calling, then passes the resulting `[String: Emote]`
///     dictionary in. No actor hop on the chat hot path.
///
/// ## Why it takes a `snapshot: [String: Emote]` not the EmoteIndex actor
///
/// Two reasons:
///
///   1. Decoupling. `Normalizer` shouldn't know about actors. By taking
///      a plain dictionary, this function compiles even in contexts that
///      can't `await` an actor read (e.g., a synchronous SwiftUI
///      `.onChange` handler). The caller is responsible for fetching a
///      fresh snapshot when they want one.
///
///   2. Snapshot stability. Even if the underlying EmoteIndex updates
///      mid-message, all tokens in one `normalize(...)` call see the
///      same snapshot. No "first half of message saw old emotes, second
///      half saw new emotes" inconsistency.
public enum Normalizer {

    /// Normalize one `ChatMessage` into a `ChatLine`.
    ///
    /// - Parameters:
    ///   - message: The TwitchKit chat message as received from EventSub.
    ///   - emoteSnapshot: The current emote name → Emote map. Typically
    ///     `await EmoteIndex.snapshot()` (or its nonisolated `snapshot()`
    ///     for hot paths). An empty map disables third-party rendering
    ///     gracefully — all tokens stay as plain text runs.
    ///   - currentUserLogin: The signed-in user's lowercase login.
    ///     Used to flag `.mention(isMe: true)` on self-mentions.
    ///   - timestamp: When the message was sent — `tmi-sent-ts` for IRC
    ///     history, the receipt time captured once for live events. Required
    ///     (no `.now` default): normalizing the same message twice must yield
    ///     equal lines, so the caller owns the clock.
    ///   - highlightKeywords: Case-insensitive substrings that highlight
    ///     a message. Empty array disables keyword highlighting. Hot paths
    ///     that apply keywords separately use a prebuilt `HighlightMatcher`.
    ///   - badges: Pre-resolved `AuthorBadge`s — caller does the lookup
    ///     via `ChatBadgeStore.entries(for:)` and hands them in.
    /// - Returns: A fully tokenized, display-ready `ChatLine`.
    public static func normalize(
        message: IncomingChatMessage,
        emoteSnapshot: [String: Emote],
        currentUserLogin: String,
        timestamp: Date,
        highlightKeywords: [String] = [],
        badges: [ChatLine.AuthorBadge] = []
    ) -> ChatLine {
        // Walk the pre-tokenized fragments, expanding each one into
        // zero-or-more LineRuns.
        let tokenized = tokenizeFragments(
            message.fragments,
            emoteSnapshot: emoteSnapshot,
            currentUserLogin: currentUserLogin
        )
        var runs = tokenized.runs
        let sawSelfMention = tokenized.sawSelfMention

        // Twitch's IRC convention prefixes reply bodies with
        // "@parentLogin " so legacy chat clients see who's being replied
        // to even without UI support. We render the quoted-parent block
        // separately above the message body now, so that leading
        // mention is redundant + visually noisy. Strip it here so the
        // body reads as just the user's actual reply text.
        //
        // We only strip when the runs START with the matching mention —
        // keeps the strip surgical instead of removing every leading @
        // in any reply.
        if message.reply != nil {
            runs = Self.stripLeadingReplyMention(
                runs: runs,
                parentLogin: message.reply?.parentUserLogin ?? ""
            )
        }

        // Highlight detection — message is highlighted if it mentions me
        // OR if any contiguous span of text words contains a configured
        // keyword (case-insensitive substring match; phrases match across
        // word runs). The keyword check is bypassed when the keyword
        // list is empty, which is the common case.
        let isHighlighted = sawSelfMention
            || (!highlightKeywords.isEmpty && HighlightMatcher(keywords: highlightKeywords).matches(runs))

        // Extract reply metadata if Twitch tagged this message as a reply.
        // Stored on the ChatLine so the renderer can show a quoted-preview
        // block above the message body AND so the thread-view sheet
        // (`viewThread`) can filter lines by `threadRootMessageId`.
        let replyParent = message.reply.map { reply in
            ChatLine.ReplyParent(
                parentMessageId: reply.parentMessageId,
                parentAuthorDisplayName: reply.parentUserName,
                parentBody: reply.parentMessageBody,
                threadRootMessageId: reply.threadMessageId
            )
        }

        return ChatLine(
            id: message.messageId,
            kind: .message,
            authorBadges: badges,
            originalBadges: message.badges,
            authorUserId: message.chatterUserId,
            authorDisplayName: message.chatterUserName,
            authorUserLogin: message.chatterUserLogin,
            authorColor: message.color,
            runs: runs,
            isHighlighted: isHighlighted,
            timestamp: timestamp,
            replyParent: replyParent
        )
    }

    // MARK: - System notifications → ChatLine bubbles

    /// Convert a `channel.chat.notification` EventSub payload into a
    /// `ChatLine` with one of the bubble `Kind` cases. Returns nil for
    /// notification types we don't yet render (kept narrow on purpose —
    /// it's better to skip an unknown notice than render a half-formed
    /// row).
    ///
    /// ## Notice-type dispatch
    ///
    /// `EventSubChatNotification.noticeType` is a string like "sub",
    /// "resub", "sub_gift", "raid", "announcement", "charity_donation",
    /// etc. Different optional fields are populated depending on the
    /// type — we read whichever is present.
    ///
    /// `timestamp` is the receipt time the caller captured for the event
    /// (the payload carries no send time).
    public static func line(
        from notice: IncomingChatNotice,
        emoteSnapshot: [String: Emote] = [:],
        currentUserLogin: String = "",
        timestamp: Date
    ) -> ChatLine? {
        let kind: ChatLine.Kind
        var runs: [LineRun] = []
        var isHighlighted = false

        switch notice.payload {
        case .sub(let tier, let monthsCount, let isResub, let isGift, let isPrime):
            let userMsg = (isResub && !notice.messageText.isEmpty) ? notice.messageText : nil
            kind = .subBubble(.init(
                chatterDisplayName: notice.chatterUserName,
                tier: tier,
                monthsCount: monthsCount,
                isResub: isResub,
                isGift: isGift,
                isPrime: isPrime,
                systemMessage: notice.systemMessage,
                userMessage: userMsg
            ))

        case .raid(let fromDisplayName, let viewers):
            kind = .raidBubble(.init(
                fromBroadcasterDisplayName: fromDisplayName,
                viewers: viewers
            ))

        case .announcement(let colorName):
            if !notice.fragments.isEmpty {
                let tokenized = tokenizeFragments(
                    notice.fragments,
                    emoteSnapshot: emoteSnapshot,
                    currentUserLogin: currentUserLogin
                )
                runs = tokenized.runs
                isHighlighted = tokenized.sawSelfMention
            } else {
                let fallbackText = notice.messageText.isEmpty
                    ? notice.systemMessage
                    : notice.messageText
                runs = wordRuns(text: fallbackText, emoteSnapshot: emoteSnapshot)
            }
            guard !runs.isEmpty else { return nil }
            kind = .announcementBubble(.init(
                color: .init(twitchColor: colorName)
            ))

        case .system:
            kind = .systemBubble(text: notice.systemMessage)
        }

        return ChatLine(
            id: notice.messageId,
            kind: kind,
            originalBadges: notice.badges,
            authorUserId: notice.chatterUserId,
            authorDisplayName: notice.chatterUserName,
            authorUserLogin: notice.chatterUserLogin,
            authorColor: notice.color,
            runs: runs,
            isHighlighted: isHighlighted,
            timestamp: timestamp
        )
    }

    /// Convert a platform-neutral raid event into a `.raidBubble` `ChatLine`.
    public static func line(from raid: IncomingChatRaid, id: String, timestamp: Date) -> ChatLine {
        ChatLine(
            id: id,
            kind: .raidBubble(.init(
                fromBroadcasterDisplayName: raid.fromBroadcasterUserName,
                viewers: raid.viewers
            )),
            authorUserId: raid.fromBroadcasterUserId,
            authorDisplayName: raid.fromBroadcasterUserName,
            runs: [],
            timestamp: timestamp
        )
    }

    /// Row id for a raid event received at `receivedAt`: the
    /// raider plus the arrival millisecond. Call once per event.
    public static func raidLineID(fromBroadcasterUserId: String, receivedAt: Date) -> String {
        "raid-\(fromBroadcasterUserId)-\(Int(receivedAt.timeIntervalSince1970 * 1000))"
    }

    // MARK: - Tokenization

    /// Expand pre-tokenized fragments into word-level `LineRun`s, upgrading
    /// matching words against `emoteSnapshot` and flagging any self-mention
    /// against `currentUserLogin`.
    private static func tokenizeFragments(
        _ fragments: [IncomingChatFragment],
        emoteSnapshot: [String: Emote],
        currentUserLogin: String
    ) -> (runs: [LineRun], sawSelfMention: Bool) {
        var runs: [LineRun] = []
        var sawSelfMention = false
        var pendingText = ""

        func flushPendingText() {
            guard !pendingText.isEmpty else { return }
            tokenizeWords(text: pendingText, emoteSnapshot: emoteSnapshot, into: &runs)
            pendingText = ""
        }

        for fragment in fragments {
            switch fragment {
            case .text(let text):
                pendingText += text

            case .emote(let reference, let text):
                flushPendingText()
                runs.append(.twitchEmote(reference: reference, displayName: text))

            case .mention(let userLogin):
                let isMe = !currentUserLogin.isEmpty
                    && userLogin.caseInsensitiveCompare(currentUserLogin) == .orderedSame
                if isMe { sawSelfMention = true }
                flushPendingText()
                runs.append(.mention(login: userLogin, isMe: isMe))

            case .cheermote(let prefix, let bits, let tier):
                flushPendingText()
                runs.append(.cheermote(prefix: prefix, bits: bits, tier: tier))
            }
        }
        flushPendingText()
        return (runs, sawSelfMention)
    }

    /// Tokenize a plain string into word-level runs. Public entry point
    /// for callers that have raw text rather than a `ChatMessage` —
    /// e.g. `ChatTranscriptModel`'s optimistic-send row.
    public static func wordRuns(
        text: String,
        emoteSnapshot: [String: Emote] = [:]
    ) -> [LineRun] {
        var runs: [LineRun] = []
        tokenizeWords(text: text, emoteSnapshot: emoteSnapshot, into: &runs)
        return runs
    }

    /// Split a string into whitespace-delimited words: one `.emote` run
    /// per word that resolves in the snapshot, one `.text` run per word
    /// that doesn't. Whitespace is DROPPED — runs never contain spaces.
    ///
    /// Word-level runs are what make chat wrapping work: the renderer's
    /// `FlowLayout` can only wrap *between* runs, so a multi-word run
    /// would wrap as one atomic block (orphaned usernames, giant gaps).
    /// One run per word lets lines break exactly like Twitch web. The
    /// inter-word gap is reconstructed by the layout's `spacing`, which
    /// means consecutive whitespace collapses — same tradeoff Twitch's
    /// own renderer makes.
    ///
    /// Two paths with identical output:
    ///   - **ASCII** (nearly all chat): one pass over UTF-8 bytes, slicing
    ///     each word out of the original string. Every ASCII byte is its own
    ///     grapheme (CR LF is the one multi-scalar ASCII cluster, and both
    ///     halves are whitespace), so byte boundaries ARE Character
    ///     boundaries and the split matches the Character walk exactly.
    ///   - **Anything else**: the Character walk, which is what decides how
    ///     whitespace combines with neighbouring scalars (a space followed by
    ///     a combining mark is one non-splittable grapheme, etc.).
    private static func tokenizeWords(
        text: String,
        emoteSnapshot: [String: Emote],
        into runs: inout [LineRun]
    ) {
        func emit(_ word: String) {
            if let emote = emoteSnapshot[word] {
                runs.append(.emote(emote))
            } else {
                runs.append(.text(word))
            }
        }

        let utf8 = text.utf8
        if !utf8.contains(where: { $0 >= 0x80 }) {
            var wordStart: String.Index?
            var index = utf8.startIndex
            while index != utf8.endIndex {
                if isASCIIWhitespace(utf8[index]) {
                    if let start = wordStart {
                        emit(String(text[start..<index]))
                        wordStart = nil
                    }
                } else if wordStart == nil {
                    wordStart = index
                }
                index = utf8.index(after: index)
            }
            if let start = wordStart {
                emit(String(text[start..<utf8.endIndex]))
            }
            return
        }

        var currentWord = ""
        for ch in text {
            if ch.isWhitespace {
                if !currentWord.isEmpty {
                    emit(currentWord)
                    currentWord = ""
                }
            } else {
                currentWord.append(ch)
            }
        }
        if !currentWord.isEmpty { emit(currentWord) }
    }

    /// The ASCII members of Unicode's White_Space property — exactly the
    /// ASCII scalars `Character.isWhitespace` accepts: TAB, LF, VT, FF, CR,
    /// and SPACE.
    @inline(__always)
    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || (byte >= 0x09 && byte <= 0x0D)
    }

    // MARK: - Post-processing

    /// If `runs` starts with a `.mention` of the parent's login (Twitch's
    /// legacy "@parentLogin " prefix that backs up the reply metadata for
    /// clients without UI support), strip it so the user-facing body
    /// starts at the actual response text. Word-level runs never carry
    /// whitespace, so dropping the mention run is the whole job.
    ///
    /// Examples (parentLogin = "xqc"):
    ///   [.mention("xqc"), .text("hello"), .text("there")] → [.text("hello"), .text("there")]
    ///   [.text("hey"), .mention("xqc"), ...]              → unchanged (mention isn't leading)
    ///   [.mention("ninja"), .text("hi")]                  → unchanged (mention isn't the parent)
    ///
    /// Conservative: only strips when the mention is THE first run
    /// and matches the parent. Avoids accidentally stripping a
    /// deliberate "@someoneElse" the user wrote on purpose.
    private static func stripLeadingReplyMention(runs: [LineRun], parentLogin: String) -> [LineRun] {
        guard !parentLogin.isEmpty,
              let first = runs.first,
              case .mention(let login, _) = first,
              login.caseInsensitiveCompare(parentLogin) == .orderedSame else {
            return runs
        }
        return Array(runs.dropFirst())
    }
}
