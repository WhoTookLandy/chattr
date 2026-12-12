import Core
import Foundation
import Observation
import TwitchKit
import os

private let logger = AppLogger.make("Features.ViewerListPages")

@MainActor
@Observable
final class ViewerListPages {
    private(set) var chatters: [TwitchChatter]
    private(set) var cursor: String?
    private(set) var isLoadingMore = false
    private(set) var needsRetry = false
    let total: Int?

    init(firstPage: HelixPage<TwitchChatter>) {
        chatters = firstPage.data.sorted { $0.userLogin < $1.userLogin }
        cursor = firstPage.pagination?.cursor
        total = firstPage.total
    }

    func loadMore(fetch: (String) async throws -> HelixPage<TwitchChatter>) async {
        guard let after = cursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await fetch(after)
            try Task.checkCancellation()
            var seen = Set(chatters.map(\.userId))
            chatters.append(contentsOf: page.data.filter { seen.insert($0.userId).inserted })
            chatters.sort { $0.userLogin < $1.userLogin }
            cursor = page.pagination?.cursor
            needsRetry = false
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            guard !Task.isCancelled else { return }
            logger.warning("Viewer list pagination failed: \(error.localizedDescription, privacy: .public)")
            needsRetry = true
        }
    }
}
