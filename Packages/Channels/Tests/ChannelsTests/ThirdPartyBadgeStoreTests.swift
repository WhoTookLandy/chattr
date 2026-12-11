import Testing
import Foundation
@testable import Channels

@Suite("ThirdPartyBadgeStore")
@MainActor
struct ThirdPartyBadgeStoreTests {

    @Test("Parses BetterTTV global badge assignments by Twitch user ID")
    func parsesBTTV() throws {
        let json = """
        [
          {
            "providerId": "12345",
            "badge": {
              "description": "BetterTTV Pro",
              "png": "https://cdn.betterttv.net/badges/pro.png"
            }
          }
        ]
        """
        let map = try ThirdPartyBadgeStore.parseBTTVBadges(from: Data(json.utf8))
        #expect(map["12345"]?.count == 1)
        #expect(map["12345"]?.first?.title == "BetterTTV: BetterTTV Pro")
        #expect(map["12345"]?.first?.url.absoluteString == "https://cdn.betterttv.net/badges/pro.png")
    }

    @Test("Parses FrankerFaceZ global badges and normalizes protocol-relative URLs")
    func parsesFFZ() throws {
        let json = """
        {
          "badges": [
            {
              "id": 3,
              "title": "FFZ Supporter",
              "urls": {
                "1": "//cdn.frankerfacez.com/badge/3/1",
                "2": "//cdn.frankerfacez.com/badge/3/2"
              }
            }
          ],
          "users": {
            "3": [999, 1000]
          }
        }
        """
        let map = try ThirdPartyBadgeStore.parseFFZBadges(from: Data(json.utf8))
        #expect(map["999"]?.first?.title == "FFZ: FFZ Supporter")
        #expect(map["999"]?.first?.url.absoluteString == "https://cdn.frankerfacez.com/badge/3/2")
        #expect(map["1000"]?.count == 1)
    }

    @Test("Per-provider toggles filter returned badges cleanly")
    func perProviderToggles() {
        let store = ThirdPartyBadgeStore()
        let stv = ChatBadgeEntry(url: URL(string: "https://cdn.7tv.app/badge/1/2x")!, title: "7TV")
        let bttv = ChatBadgeEntry(url: URL(string: "https://cdn.betterttv.net/badges/1.png")!, title: "BTTV")
        let ffz = ChatBadgeEntry(url: URL(string: "https://cdn.frankerfacez.com/badge/1/2")!, title: "FFZ")
        store.seed(sevenTV: ["42": [stv]], bttv: ["42": [bttv]], ffz: ["42": [ffz]])

        #expect(store.entries(forUserId: "42").map(\.title) == ["7TV", "BTTV", "FFZ"])
        #expect(store.entries(forUserId: "42", includeSevenTV: false).map(\.title) == ["BTTV", "FFZ"])
        #expect(store.entries(forUserId: "42", includeBTTV: false, includeFFZ: false).map(\.title) == ["7TV"])
        #expect(store.entries(forUserId: "unknown").isEmpty)
    }
}
