import Foundation

struct ChannelQuery {
    let text: String
    var login: String? { NavigationIntent.normalizedLogin(text) }

    init(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = trimmed.first == "#" || trimmed.first == "@"
            ? String(trimmed.dropFirst())
            : trimmed
    }
}
