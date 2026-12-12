import SwiftUI
import Accounts
import TwitchKit
import Core
import os

private let logger = AppLogger.make("Features.ViewerListSheet")

/// Who's in chat — opened from the viewer count on the video. Twitch only
/// returns the chatter list to the broadcaster and their moderators
/// (`GET /chat/chatters`, scope `moderator:read:chatters`), so everyone
/// else gets a clear explanation instead of a blank sheet.
struct ViewerListSheet: View {
    /// Page size requested per `fetchChattersPage` call. TwitchKit 0.3.4's
    /// shared `HelixQuery.appendPagination` validates `1...100` client-side
    /// and throws `HelixError.badRequest` for values above 100, so keep this
    /// within that bound and rely on cursor pagination for larger chats.
    static let pageSize = 100

    let channel: ChannelDescriptor
    let account: Account
    let accountStore: AccountStore

    private enum LoadState {
        case loading
        case loaded(ViewerListPages)
        case notModerator
        case missingScope
        case failed
    }

    @State private var state: LoadState = .loading
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.channelStatus) private var channelStatus
    @Environment(\.followsStore) private var followsStore

    /// The stream's viewer count, shown even when the list isn't available.
    private var viewerCount: Int? {
        ChannelStatusStore.liveStream(for: channel.channelId, status: channelStatus, follows: followsStore)?.viewerCount
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Viewers")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await loadFirstPage() }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let pages):
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matches = needle.isEmpty ? pages.chatters : pages.chatters.filter {
                $0.userLogin.contains(needle) || $0.userName.lowercased().contains(needle)
            }
            List {
                Section {
                    if matches.isEmpty {
                        if !needle.isEmpty {
                            Text(pages.cursor == nil ? "No matching viewers." : "No matches among the viewers loaded so far.")
                                .foregroundStyle(.secondary)
                        } else if pages.cursor == nil {
                            Text("No one is in chat right now.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(matches, id: \.userId) { chatter in
                        HStack {
                            Text(chatter.userName)
                                .font(.body)
                            if chatter.userName.lowercased() != chatter.userLogin {
                                Text(chatter.userLogin)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let nextCursor = pages.cursor {
                        if needle.isEmpty && !pages.needsRetry {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .task(id: nextCursor) { await pages.loadMore { try await fetchPage(after: $0) } }
                        } else {
                            if pages.needsRetry {
                                Text("Couldn’t load more viewers.")
                                    .foregroundStyle(.secondary)
                            }
                            Button {
                                Task { await pages.loadMore { try await fetchPage(after: $0) } }
                            } label: {
                                HStack(spacing: 8) {
                                    if pages.isLoadingMore {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                    Text(pages.needsRetry ? "Try Again" : loadMoreSearchLabel(pages))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .disabled(pages.isLoadingMore)
                        }
                    }
                } header: {
                    Text(headerText(pages))
                }
            }
            .searchable(text: $query, prompt: "Search viewers")
        case .notModerator:
            unavailable(
                "Viewer list is for moderators",
                systemImage: "person.2.slash",
                message: "Twitch only shares who's in chat with the broadcaster and their moderators."
            )
        case .missingScope:
            unavailable(
                "Sign in again to see viewers",
                systemImage: "key",
                message: "chattr needs one more Twitch permission to show the viewer list. Remove and re-add your account in Settings → Accounts & Data to grant it."
            )
        case .failed:
            unavailable(
                "Couldn't load viewers",
                systemImage: "exclamationmark.triangle",
                message: "Try again in a moment."
            ) {
                state = .loading
                Task { await loadFirstPage() }
            }
        }
    }

    private func headerText(_ pages: ViewerListPages) -> String {
        let shown = pages.total ?? pages.chatters.count
        if let viewerCount {
            return "\(shown.formatted()) in chat · \(viewerCount.formatted()) watching"
        }
        return "\(shown.formatted()) in chat"
    }

    private func loadMoreSearchLabel(_ pages: ViewerListPages) -> String {
        if let total = pages.total {
            return "Load more viewers (\(pages.chatters.count.formatted()) of \(total.formatted()) loaded)"
        }
        return "Load more viewers (\(pages.chatters.count.formatted()) loaded)"
    }

    private func unavailable(
        _ title: String,
        systemImage: String,
        message: String,
        retry: (() -> Void)? = nil
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            VStack(spacing: 6) {
                Text(message)
                if let viewerCount {
                    Text("\(viewerCount.formatted()) watching right now.")
                        .foregroundStyle(.secondary)
                }
            }
        } actions: {
            if let retry {
                Button("Try Again", action: retry)
                    .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Loading

    private func fetchPage(after cursor: String?) async throws -> HelixPage<TwitchChatter> {
        let client = accountStore.client(for: account)
        let broadcasterID = channel.channelId
        let moderatorID = account.userId
        return try await accountStore.withTokenRefresh(for: account) {
            try await client.api.fetchChattersPage(
                broadcasterID: broadcasterID,
                moderatorID: moderatorID,
                first: Self.pageSize,
                after: cursor
            )
        }
    }

    private func loadFirstPage() async {
        do {
            let page = try await fetchPage(after: nil)
            state = .loaded(ViewerListPages(firstPage: page))
        } catch let error as HelixError {
            switch error {
            case .forbidden:
                state = .notModerator
            case .unauthorized:
                // Twitch answers 401 for a token without the scope.
                state = .missingScope
            default:
                logger.warning("Viewer list load failed for #\(channel.channelLoginName, privacy: .public): \(String(describing: error), privacy: .public)")
                state = .failed
            }
        } catch {
            logger.warning("Viewer list load failed for #\(channel.channelLoginName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            state = .failed
        }
    }
}
