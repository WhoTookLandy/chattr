import SwiftUI

/// Settings → Chat → Filters. Toggles for dropping transcript noise
/// (command messages, well-known + custom bots, per-type chat notices),
/// choosing how deleted messages appear (#14), and live-event banners.
struct ChatFiltersScreen: View {

    @AppStorage(ChatFilterSettings.hideCommandsKey) private var hideCommands = false
    @AppStorage(ChatFilterSettings.hideBotsKey) private var hideBots = false
    @AppStorage(ChatAppearance.compactBotsKey) private var compactBots = false
    @AppStorage(ChatAppearance.deletedMessageStyleKey) private var deletedMessageStyle: ChatAppearance.DeletedMessageStyle = .strikethrough
    @AppStorage(ChatFilterSettings.showSubNoticesKey) private var showSubNotices = true
    @AppStorage(ChatFilterSettings.showRaidNoticesKey) private var showRaidNotices = true
    @AppStorage(ChatFilterSettings.showAnnouncementNoticesKey) private var showAnnouncementNotices = true
    // Default true — matches `LiveEventsSettings.isEnabled(_:)`.
    @AppStorage(LiveEventsSettings.pollsKey) private var showPolls = true
    @AppStorage(LiveEventsSettings.predictionsKey) private var showPredictions = true
    @AppStorage(LiveEventsSettings.hypeTrainKey) private var showHypeTrain = true

    @State private var customBots: [String] = ChatFilterSettings.customBotLogins()
    @State private var newBotInput = ""

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $hideCommands) {
                    Label("Hide Commands", systemImage: "exclamationmark.circle")
                }
            } footer: {
                Text("Hides messages that start with \"!\" — like !drops or !so. Your own messages always show.")
            }

            Section {
                Toggle(isOn: $hideBots) {
                    Label("Hide Known Bots", systemImage: "cpu")
                }
                Toggle(isOn: $compactBots) {
                    SettingLabel(
                        "Compact Bot Messages",
                        systemImage: "text.badge.minus",
                        disabledReason: hideBots ? "Not needed while Hide Known Bots is on" : nil
                    )
                }
                .disabled(hideBots)
            } header: {
                Text("Bots")
            } footer: {
                Text("Covers common chat bots (Nightbot, Fossabot, StreamElements, etc.) plus any custom bots you add below. Hide changes apply the next time you open a channel.")
            }

            Section {
                HStack(spacing: 8) {
                    TextField("Add bot username", text: $newBotInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { addCustomBot() }
                    Button("Add") { addCustomBot() }
                        .disabled(ChatFilterSettings.normalizeBotLogin(newBotInput).isEmpty)
                }
                ForEach(customBots, id: \.self) { login in
                    Text(login)
                }
                .onDelete(perform: deleteCustomBots)
            } header: {
                Text("Custom Bot List")
            } footer: {
                Text("Channel-specific bots to hide when Hide Known Bots is on.")
            }

            Section {
                Picker(selection: $deletedMessageStyle) {
                    ForEach(ChatAppearance.DeletedMessageStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                } label: {
                    Label("Deleted Messages", systemImage: "trash")
                }
            } footer: {
                Text("Dim & Strikethrough keeps deleted messages readable for moderation; Placeholder collapses them; Hide Completely removes them on next channel open.")
            }

            Section {
                Toggle(isOn: $showSubNotices) {
                    Label("Subscriptions", systemImage: "star")
                }
                Toggle(isOn: $showRaidNotices) {
                    Label("Raids", systemImage: "person.3")
                }
                Toggle(isOn: $showAnnouncementNotices) {
                    Label("Announcements", systemImage: "megaphone")
                }
            } header: {
                Text("Chat Notices")
            } footer: {
                Text("Choose which notice bubbles appear in the transcript. Changes apply the next time you open a channel.")
            }

            // Live-event banners — registered in `SettingsRegistry`
            // (livePolls / livePredictions / liveHypeTrain).
            Section {
                Toggle(isOn: $showPolls) {
                    SettingLabel("Polls", systemImage: "chart.bar.fill", subtitle: "Live votes and their results")
                }
                Toggle(isOn: $showPredictions) {
                    SettingLabel("Predictions", systemImage: "sparkles", subtitle: "Channel Points bets and outcomes")
                }
                Toggle(isOn: $showHypeTrain) {
                    SettingLabel("Hype Train", systemImage: "train.side.front.car", subtitle: "Level and progress while it runs")
                }
            } header: {
                Text("Live Event Banners")
            } footer: {
                Text("Banners at the top of chat. Twitch only shares polls, predictions and Hype Trains with the broadcaster, so these only appear on your own channel. Applies instantly.")
            }
        }
        .navigationTitle("Filters")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func addCustomBot() {
        if ChatFilterSettings.addCustomBotLogin(newBotInput) {
            customBots = ChatFilterSettings.customBotLogins()
        }
        newBotInput = ""
    }

    private func deleteCustomBots(at offsets: IndexSet) {
        for index in offsets {
            ChatFilterSettings.removeCustomBotLogin(customBots[index])
        }
        customBots = ChatFilterSettings.customBotLogins()
    }
}
