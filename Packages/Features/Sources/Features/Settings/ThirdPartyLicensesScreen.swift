import SwiftUI

/// Settings → About → Third-Party Licenses (`ROADMAP.md` cleanup).
struct ThirdPartyLicensesScreen: View {
    var body: some View {
        Form {
            Section("Nuke") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Copyright © Alexander Grebenyuk. Licensed under the MIT License.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Link("github.com/kean/Nuke", destination: URL(string: "https://github.com/kean/Nuke")!)
                        .font(.footnote)
                }
                .padding(.vertical, 2)
            }

            Section("TwitchKit") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Copyright © Andrew Beshay. Twitch Auth, Helix, and EventSub protocol layer.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Link("github.com/AndrewBeshay/TwitchKit", destination: URL(string: "https://github.com/AndrewBeshay/TwitchKit")!)
                        .font(.footnote)
                }
                .padding(.vertical, 2)
            }
        }
        .navigationTitle("Third-Party Licenses")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
