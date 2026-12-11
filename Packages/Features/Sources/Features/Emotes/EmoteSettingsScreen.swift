import SwiftUI
import Core

/// Settings → Chat → Emotes. Per-source toggles for third-party emote
/// providers, per-provider third-party supporter badges (#12), and emote
/// playback preferences.
struct EmoteSettingsScreen: View {

    @State private var sevenTV: Bool = EmoteSourceSettings.sevenTVEnabled()
    @State private var bttv: Bool = EmoteSourceSettings.bttvEnabled()
    @State private var ffz: Bool = EmoteSourceSettings.ffzEnabled()

    @State private var sevenTVBadges: Bool = EmoteSourceSettings.sevenTVBadgesEnabled()
    @State private var bttvBadges: Bool = EmoteSourceSettings.bttvBadgesEnabled()
    @State private var ffzBadges: Bool = EmoteSourceSettings.ffzBadgesEnabled()

    @AppStorage(ChatAppearance.animatedEmotesKey) private var animatedEmotes: Bool = true

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { sevenTV },
                    set: { sevenTV = $0; EmoteSourceSettings.setSevenTVEnabled($0) }
                )) {
                    Text("7TV")
                }
                Toggle(isOn: Binding(
                    get: { bttv },
                    set: { bttv = $0; EmoteSourceSettings.setBTTVEnabled($0) }
                )) {
                    Text("BetterTTV")
                }
                Toggle(isOn: Binding(
                    get: { ffz },
                    set: { ffz = $0; EmoteSourceSettings.setFFZEnabled($0) }
                )) {
                    Text("FrankerFaceZ")
                }
            } header: {
                Text("Third-Party Sources")
            } footer: {
                Text("Emotes from these services appear in chat and the emote picker. Twitch's own emotes are always on. Changes apply the next time you open a channel.")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { sevenTVBadges },
                    set: { sevenTVBadges = $0; EmoteSourceSettings.setSevenTVBadgesEnabled($0) }
                )) {
                    Text("7TV Badges")
                }
                Toggle(isOn: Binding(
                    get: { bttvBadges },
                    set: { bttvBadges = $0; EmoteSourceSettings.setBTTVBadgesEnabled($0) }
                )) {
                    Text("BetterTTV Badges")
                }
                Toggle(isOn: Binding(
                    get: { ffzBadges },
                    set: { ffzBadges = $0; EmoteSourceSettings.setFFZBadgesEnabled($0) }
                )) {
                    Text("FrankerFaceZ Badges")
                }
            } header: {
                Text("Third-Party Badges")
            } footer: {
                Text("Supporter and contributor badges shown alongside Twitch badges next to usernames. Applies on the next channel open.")
            }

            Section {
                Toggle(isOn: $animatedEmotes) {
                    Label("Animated Emotes", systemImage: "sparkles")
                }
            } header: {
                Text("Playback")
            } footer: {
                Text("When off, animated emotes show their first frame. Saves battery in busy chats. Animation also pauses in Low Power Mode and while the device is running hot.")
            }
        }
        .navigationTitle("Emotes")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
