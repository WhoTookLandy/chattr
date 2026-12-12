import Foundation
import Testing
import TwitchKit
@testable import Features

@MainActor
struct ViewerListPagesTests {
    private func chatter(_ login: String) throws -> TwitchChatter {
        let json = #"{"userId":"\#(login)","userLogin":"\#(login)","userName":"\#(login)"}"#
        return try JSONDecoder().decode(TwitchChatter.self, from: Data(json.utf8))
    }

    @Test("Retry keeps the failed cursor and merges overlapping viewer pages once")
    func retryPage() async throws {
        let alice = try chatter("alice")
        let bob = try chatter("bob")
        let pages = ViewerListPages(firstPage: .init(data: [bob], pagination: .init(cursor: "next")))
        await pages.loadMore { _ in throw URLError(.notConnectedToInternet) }
        #expect(pages.needsRetry)
        #expect(pages.chatters == [bob])
        #expect(!pages.isLoadingMore)

        await pages.loadMore { cursor in
            #expect(cursor == "next")
            return .init(data: [bob, alice])
        }
        #expect(pages.chatters == [alice, bob])
        #expect(!pages.needsRetry)
        #expect(pages.cursor == nil)
    }

    @Test("Cancelling a page is not an error or the end of the list")
    func cancelledPage() async {
        let pages = ViewerListPages(firstPage: .init(data: [], pagination: .init(cursor: "next")))
        await pages.loadMore { _ in throw URLError(.cancelled) }
        #expect(pages.cursor == "next")
        #expect(!pages.needsRetry)
        #expect(!pages.isLoadingMore)
    }
}
