import Foundation
import ChatModel

/// User toggles for dropping noise from the transcript: command messages
/// (`!so`, `!drops`, …), messages from well-known or custom chat bots, and
/// per-type chat notices (subs, raids, announcements).
///
/// Same shape and lifecycle as `HighlightSettings`: static accessors over
/// `UserDefaults`, read once by `ChatTranscriptModel.attach(...)` and applied to
/// every message that channel session ingests afterwards — live arrivals
/// AND re-primed history. Changes apply the next time a chat attaches
/// (reopen / app relaunch); the Filters screen's footer says so.
public enum ChatFilterSettings {
    static let hideCommandsKey = "chattr.filters.hideCommands"
    static let hideBotsKey = "chattr.filters.hideBots"
    static let customBotLoginsKey = "chattr.filters.customBotLogins"
    static let showSubNoticesKey = "chattr.filters.showSubNotices"
    static let showRaidNoticesKey = "chattr.filters.showRaidNotices"
    static let showAnnouncementNoticesKey = "chattr.filters.showAnnouncementNotices"

    private static func defaultTrueBool(forKey key: String, defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: key) == nil { return true }
        return defaults.bool(forKey: key)
    }

    // MARK: - Toggles

    /// Hide messages that start with "!" (channel-bot commands). Default off.
    public static func hideCommands(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: hideCommandsKey)
    }
    public static func setHideCommands(_ hidden: Bool, defaults: UserDefaults = .standard) {
        defaults.set(hidden, forKey: hideCommandsKey)
    }

    /// Hide messages from well-known and custom chat bots. Default off.
    public static func hideBots(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: hideBotsKey)
    }
    public static func setHideBots(_ hidden: Bool, defaults: UserDefaults = .standard) {
        defaults.set(hidden, forKey: hideBotsKey)
    }

    /// Show subscription / resub / gift-sub notice bubbles. Default on.
    public static func showSubNotices(defaults: UserDefaults = .standard) -> Bool {
        defaultTrueBool(forKey: showSubNoticesKey, defaults: defaults)
    }
    public static func setShowSubNotices(_ show: Bool, defaults: UserDefaults = .standard) {
        defaults.set(show, forKey: showSubNoticesKey)
    }

    /// Show incoming raid notice bubbles. Default on.
    public static func showRaidNotices(defaults: UserDefaults = .standard) -> Bool {
        defaultTrueBool(forKey: showRaidNoticesKey, defaults: defaults)
    }
    public static func setShowRaidNotices(_ show: Bool, defaults: UserDefaults = .standard) {
        defaults.set(show, forKey: showRaidNoticesKey)
    }

    /// Show moderator chat announcement bubbles. Default on.
    public static func showAnnouncementNotices(defaults: UserDefaults = .standard) -> Bool {
        defaultTrueBool(forKey: showAnnouncementNoticesKey, defaults: defaults)
    }
    public static func setShowAnnouncementNotices(_ show: Bool, defaults: UserDefaults = .standard) {
        defaults.set(show, forKey: showAnnouncementNoticesKey)
    }

    // MARK: - Custom bot list

    /// User-added channel-specific bot logins (lowercased, deduplicated).
    public static func customBotLogins(defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: customBotLoginsKey) ?? []
    }

    public static func setCustomBotLogins(_ logins: [String], defaults: UserDefaults = .standard) {
        var seen = Set<String>()
        var normalized: [String] = []
        for raw in logins {
            let cleaned = normalizeBotLogin(raw)
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else { continue }
            normalized.append(cleaned)
        }
        defaults.set(normalized, forKey: customBotLoginsKey)
    }

    @discardableResult
    public static func addCustomBotLogin(_ login: String, defaults: UserDefaults = .standard) -> Bool {
        let cleaned = normalizeBotLogin(login)
        guard !cleaned.isEmpty else { return false }
        var current = customBotLogins(defaults: defaults)
        guard !current.contains(cleaned) else { return false }
        current.append(cleaned)
        setCustomBotLogins(current, defaults: defaults)
        return true
    }

    public static func removeCustomBotLogin(_ login: String, defaults: UserDefaults = .standard) {
        let cleaned = normalizeBotLogin(login)
        let updated = customBotLogins(defaults: defaults).filter { $0 != cleaned }
        setCustomBotLogins(updated, defaults: defaults)
    }

    public static func normalizeBotLogin(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("@") { trimmed.removeFirst() }
        return trimmed
    }

    /// Curated logins of the bots ~every Twitch viewer recognizes.
    public static let knownBotLogins: Set<String> = [
        "nightbot", "fossabot", "streamelements", "streamlabs",
        "moobot", "wizebot", "botisimo", "sery_bot", "soundalerts",
        "pokemoncommunitygame", "creatisbot", "tangiabot",
    ]

    /// Union of built-in known bots and user-configured custom bots.
    public static func effectiveBotLogins(defaults: UserDefaults = .standard) -> Set<String> {
        knownBotLogins.union(customBotLogins(defaults: defaults))
    }

    // MARK: - Matching

    /// The one decision point both ingest paths share for regular chat messages.
    public static func shouldHide(
        authorLogin: String,
        text: String,
        hideCommands: Bool,
        hideBots: Bool,
        customBotLogins: Set<String> = []
    ) -> Bool {
        if hideCommands, text.hasPrefix("!") { return true }
        if hideBots {
            let lowered = authorLogin.lowercased()
            if knownBotLogins.contains(lowered) || customBotLogins.contains(lowered) {
                return true
            }
        }
        return false
    }

    /// Per-type notice filter for non-message bubble rows (#15).
    public static func shouldHideNotice(
        _ kind: ChatLine.Kind,
        showSubs: Bool,
        showRaids: Bool,
        showAnnouncements: Bool
    ) -> Bool {
        switch kind {
        case .subBubble: return !showSubs
        case .raidBubble: return !showRaids
        case .announcementBubble: return !showAnnouncements
        case .message, .deletedPlaceholder, .systemBubble, .newMessagesDivider:
            return false
        }
    }
}
