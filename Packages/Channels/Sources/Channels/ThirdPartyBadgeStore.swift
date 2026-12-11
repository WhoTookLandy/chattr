import Foundation
import Observation
import Core
import os

private let logger = AppLogger.make("Channels.ThirdPartyBadgeStore")

/// App-wide store of third-party supporter/contributor chat badges from
/// BetterTTV, FrankerFaceZ, and 7TV (#12).
///
/// BTTV (`/3/cached/badges/twitch`) and FFZ (`/v1/badges/ids`) each publish a
/// single global user-id → badge table fetched once per launch. 7TV badges can
/// be populated on demand via `registerSevenTVBadges` / `loadSevenTVUser`.
/// Failures are logged and swallowed so third-party badge outages never impact
/// chat rendering.
@MainActor
@Observable
public final class ThirdPartyBadgeStore {
    public static let shared = ThirdPartyBadgeStore()

    private let session: URLSession
    private var hasLoadedGlobal = false
    private var inFlightGlobalLoad: Task<Void, Never>?

    /// Monotonic revision bumped when badge tables load so SwiftUI views
    /// calling `entries(forUserId:...)` re-render once global badges land.
    public private(set) var revision: Int = 0

    @ObservationIgnored private var bttvByUserId: [String: [ChatBadgeEntry]] = [:]
    @ObservationIgnored private var ffzByUserId: [String: [ChatBadgeEntry]] = [:]
    @ObservationIgnored private var sevenTVByUserId: [String: [ChatBadgeEntry]] = [:]

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Loads BTTV and FFZ global user-badge catalogs once per launch.
    /// Safe to call repeatedly — concurrent calls coalesce on one Task.
    public func loadGlobalBadgesIfNeeded() async {
        guard !hasLoadedGlobal else { return }
        if let existing = inFlightGlobalLoad {
            await existing.value
            return
        }
        let session = self.session
        let task = Task { [weak self] in
            async let bttv = Self.fetchBTTVBadges(session: session)
            async let ffz = Self.fetchFFZBadges(session: session)
            let (bttvMap, ffzMap) = await (bttv, ffz)
            guard let self else { return }
            self.bttvByUserId = bttvMap
            self.ffzByUserId = ffzMap
            self.hasLoadedGlobal = !bttvMap.isEmpty || !ffzMap.isEmpty
            self.revision &+= 1
            logger.info("Loaded third-party badges: BTTV=\(bttvMap.count) users, FFZ=\(ffzMap.count) users")
        }
        inFlightGlobalLoad = task
        await task.value
        inFlightGlobalLoad = nil
    }

    /// Registers resolved 7TV supporter badges for a Twitch user ID.
    public func registerSevenTVBadges(_ badges: [ChatBadgeEntry], forUserId userId: String) {
        guard !userId.isEmpty else { return }
        if badges.isEmpty {
            sevenTVByUserId.removeValue(forKey: userId)
        } else {
            sevenTVByUserId[userId] = badges
        }
        revision &+= 1
    }

    /// Seed helper for tests and previews.
    public func seed(
        sevenTV: [String: [ChatBadgeEntry]] = [:],
        bttv: [String: [ChatBadgeEntry]] = [:],
        ffz: [String: [ChatBadgeEntry]] = [:]
    ) {
        sevenTVByUserId = sevenTV
        bttvByUserId = bttv
        ffzByUserId = ffz
        hasLoadedGlobal = true
        revision &+= 1
    }

    /// Returns enabled third-party supporter badges for `userId`.
    /// O(1) dictionary lookups; allocates nothing when the user has none.
    public func entries(
        forUserId userId: String,
        includeSevenTV: Bool = true,
        includeBTTV: Bool = true,
        includeFFZ: Bool = true
    ) -> [ChatBadgeEntry] {
        _ = revision
        guard !userId.isEmpty else { return [] }
        let stv = includeSevenTV ? (sevenTVByUserId[userId] ?? []) : []
        let bttv = includeBTTV ? (bttvByUserId[userId] ?? []) : []
        let ffz = includeFFZ ? (ffzByUserId[userId] ?? []) : []
        if stv.isEmpty && bttv.isEmpty && ffz.isEmpty { return [] }
        return stv + bttv + ffz
    }

    // MARK: - Wire parsers (nonisolated, pure)

    private struct BTTVBadgeAssignment: Decodable {
        let providerId: String
        let badge: BadgePayload

        struct BadgePayload: Decodable {
            let description: String
            let svg: String?
            let png: String?
        }
    }

    private struct FFZBadgesResponse: Decodable {
        let badges: [FFZBadge]
        let users: [String: [Int]]

        struct FFZBadge: Decodable {
            let id: Int
            let title: String
            let urls: [String: String]
        }
    }

    nonisolated static func parseBTTVBadges(from data: Data) throws -> [String: [ChatBadgeEntry]] {
        let assignments = try JSONDecoder().decode([BTTVBadgeAssignment].self, from: data)
        var map: [String: [ChatBadgeEntry]] = [:]
        map.reserveCapacity(assignments.count)
        for item in assignments {
            guard !item.providerId.isEmpty,
                  let urlString = item.badge.png ?? item.badge.svg,
                  let url = URL(string: urlString)
            else { continue }
            let entry = ChatBadgeEntry(url: url, title: "BetterTTV: \(item.badge.description)")
            map[item.providerId, default: []].append(entry)
        }
        return map
    }

    nonisolated static func parseFFZBadges(from data: Data) throws -> [String: [ChatBadgeEntry]] {
        let decoded = try JSONDecoder().decode(FFZBadgesResponse.self, from: data)
        var badgeById: [Int: ChatBadgeEntry] = [:]
        for badge in decoded.badges {
            guard let raw = badge.urls["2"] ?? badge.urls["4"] ?? badge.urls["1"] else { continue }
            let normalized = raw.hasPrefix("//") ? "https:\(raw)" : raw
            guard let url = URL(string: normalized) else { continue }
            badgeById[badge.id] = ChatBadgeEntry(url: url, title: "FFZ: \(badge.title)")
        }

        var map: [String: [ChatBadgeEntry]] = [:]
        for (badgeIdStr, userIds) in decoded.users {
            guard let badgeId = Int(badgeIdStr), let entry = badgeById[badgeId] else { continue }
            for uid in userIds {
                map[String(uid), default: []].append(entry)
            }
        }
        return map
    }

    private nonisolated static func fetchBTTVBadges(session: URLSession) async -> [String: [ChatBadgeEntry]] {
        do {
            let (data, response) = try await session.data(from: Endpoints.BTTV.globalBadges)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return [:]
            }
            return try parseBTTVBadges(from: data)
        } catch {
            logger.info("BTTV badges fetch skipped: \(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }

    private nonisolated static func fetchFFZBadges(session: URLSession) async -> [String: [ChatBadgeEntry]] {
        do {
            let (data, response) = try await session.data(from: Endpoints.FFZ.globalBadges)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return [:]
            }
            return try parseFFZBadges(from: data)
        } catch {
            logger.info("FFZ badges fetch skipped: \(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }
}
