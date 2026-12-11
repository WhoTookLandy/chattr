import Foundation
import TwitchKit
import Core
import os

private let logger = AppLogger.make("Channels.LiveEvents")

/// Dedicated actor owning live-event (polls, predictions, Hype Train) state,
/// banner subscriber mailboxes, periodic Helix verification, poll-deadline
/// fetching, and foreground/background reconcile lifecycle for one channel.
///
/// Extracted out of `ChannelSession` (#112) because live events never touch
/// the chat ring buffer and have their own independent Helix reconciliation
/// and foreground-gating lifecycle.
actor LiveEventsCoordinator {

    /// How often the coordinator re-checks Helix while a poll, prediction or
    /// train is unfinished. EventSub sends nothing between a prediction's
    /// lock and its resolve, so this confirms a locked prediction is still
    /// locked (or catches a resolve EventSub dropped).
    static let verifyInterval: Duration = .seconds(5 * 60)

    private var hub: LiveEventsHub
    private var client: TwitchClient
    private let channelId: String
    private let channelLoginName: String
    private let authRetry: HelixAuthRetry
    private var isStopped = false

    init(
        client: TwitchClient,
        channelId: String,
        channelLoginName: String,
        isOwnChannel: Bool,
        appForeground: AppForegroundSignal,
        authRetry: HelixAuthRetry
    ) {
        self.hub = LiveEventsHub(
            isOwnChannel: isOwnChannel,
            appForeground: appForeground
        )
        self.client = client
        self.channelId = channelId
        self.channelLoginName = channelLoginName
        self.authRetry = authRetry
    }

    // MARK: - Inspection (tests)

    var subscribers: [UUID: LiveEventsSubscription] { hub.subscribers }
    var isVerifying: Bool { hub.isVerifying }
    var isReconcilePending: Bool { hub.isReconcilePending }
    var canFetch: Bool { hub.canFetch }

    // MARK: - Subscriber API

    func subscribe() -> LiveEventsSubscription {
        let (subscription, pruned) = hub.subscribe(now: Date())
        if pruned {
            updateVerification()
        }
        return subscription
    }

    func unsubscribe(_ token: UUID) {
        hub.unsubscribe(token)
    }

    // MARK: - Lifecycle

    func startupStarted(_ task: Task<Void, Never>) {
        hub.startupStarted(task)
    }

    func cancelStartup() {
        hub.cancelStartup()
    }

    func rebind(to newClient: TwitchClient) {
        client = newClient
        hub.cancelStartup()
    }

    func stop() {
        isStopped = true
        hub.stop()
    }

    // MARK: - Reduce + publish

    func apply(_ update: LiveEventUpdate) {
        if hub.apply(update, now: Date()) {
            updateVerification()
        }
        requestPollDeadlineIfNeeded()
    }

    // MARK: - Verification + foreground

    func verify() async {
        guard hub.state.hasUnconcludedEvent else { return }
        await reconcile()
    }

    func updateVerification() {
        guard hub.wantsVerification else {
            hub.cancelVerification()
            return
        }
        guard !hub.isVerifying else { return }
        let task: Task<Void, Never> = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.verifyInterval)
                guard !Task.isCancelled, let self else { return }
                await self.verify()
            }
        }
        hub.verificationStarted(task)
    }

    func appForegroundDidChange() async {
        guard let transition = hub.takeForegroundTransition() else { return }
        updateVerification()
        switch transition {
        case .foregrounded:
            await reconcile()
        case .backgrounded:
            hub.cancelReconcilePass()
        }
    }

    // MARK: - Helix reconcile

    func reconcile() async {
        switch hub.requestReconcile() {
        case .refused:
            return
        case .startPass:
            startReconcilePass()
        case .queued:
            break
        }
        await waitForReconcile()
    }

    func waitForReconcile() async {
        while let running = hub.reconcileTask {
            await running.value
        }
    }

    private func startReconcilePass() {
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.runReconcilePass()
        }
        hub.reconcilePassStarted(task)
    }

    private func runReconcilePass() async {
        do {
            try await reconcileOnce()
        } catch {
            logger.debug("Live-event reconcile for #\(self.channelLoginName, privacy: .public) stopped early")
        }
        if hub.reconcilePassFinished() {
            startReconcilePass()
        }
        updateVerification()
    }

    private func reconcileOnce() async throws {
        try checkCanFetch()
        let pollFetchedAt = Date()
        do {
            let page = try await authRetry.run("fetchPollsPage") {
                try checkCanFetch()
                try await requireScope(.channelReadPolls)
                return try await client.api.fetchPollsPage(broadcasterID: channelId, first: 1)
            }
            reconcileEvent(.poll, snapshot: page.data.first.map(LiveEventUpdate.init(helixPoll:)), fetchedAt: pollFetchedAt)
        } catch {
            try rethrowIfCancelled(error)
            logger.info("Poll fetch failed for #\(self.channelLoginName, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }

        try checkCanFetch()
        let predictionFetchedAt = Date()
        do {
            let page = try await authRetry.run("fetchPredictionsPage") {
                try checkCanFetch()
                try await requireScope(.channelReadPredictions)
                return try await client.api.fetchPredictionsPage(broadcasterID: channelId, first: 1)
            }
            reconcileEvent(.prediction, snapshot: page.data.first.flatMap(LiveEventUpdate.init(helixPrediction:)), fetchedAt: predictionFetchedAt)
        } catch {
            try rethrowIfCancelled(error)
            logger.info("Prediction fetch failed for #\(self.channelLoginName, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }

        try checkCanFetch()
        let trainFetchedAt = Date()
        do {
            let status = try await authRetry.run("fetchHypeTrainStatus") {
                try checkCanFetch()
                try await requireScope(.channelReadHypeTrain)
                return try await client.api.fetchHypeTrainStatus(forBroadcasterID: channelId)
            }
            reconcileEvent(.hypeTrain, snapshot: status?.current.map(LiveEventUpdate.init(helixHypeTrain:)), fetchedAt: trainFetchedAt)
        } catch {
            try rethrowIfCancelled(error)
            logger.info("Hype Train status fetch failed for #\(self.channelLoginName, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func checkCanFetch() throws {
        try Task.checkCancellation()
        guard canFetch else { throw CancellationError() }
    }

    private func requireScope(_ scope: TwitchScope) async throws {
        let token: OAuthToken
        do {
            token = try await client.auth.tokenProvider.token()
        } catch {
            try checkCanFetch()
            throw error
        }
        try checkCanFetch()
        guard HelixChatActions.grants(token, anyOf: [scope]) else {
            throw LiveEventScopeNotGranted(scope: scope.rawValue)
        }
    }

    private func rethrowIfCancelled(_ error: any Error) throws {
        if error is CancellationError || Task.isCancelled {
            throw CancellationError()
        }
    }

    private func reconcileEvent(_ kind: LiveEventKind, snapshot: LiveEventUpdate?, fetchedAt: Date) {
        hub.reconcile(kind, snapshot: snapshot, fetchedAt: fetchedAt, now: Date())
        requestPollDeadlineIfNeeded()
    }

    private func requestPollDeadlineIfNeeded() {
        guard let pollId = hub.takePollDeadlineRequest() else { return }
        Task { [weak self] in
            await self?.fetchPollDeadline(pollId: pollId)
        }
    }

    func fetchPollDeadline(pollId: String) async {
        guard canFetch, !Task.isCancelled else {
            hub.pollDeadlineFetchSkipped(pollId: pollId)
            return
        }
        do {
            let page = try await authRetry.run("fetchPollsPage(deadline)") {
                try checkCanFetch()
                try await requireScope(.channelReadPolls)
                return try await client.api.fetchPollsPage(broadcasterID: channelId, ids: [pollId])
            }
            guard let poll = page.data.first, !isStopped else { return }
            apply(.pollDeadline(
                pollId: pollId,
                endsAt: poll.startedAt.addingTimeInterval(TimeInterval(poll.duration))
            ))
        } catch {
            logger.info("Poll deadline fetch failed for #\(self.channelLoginName, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// A live-event read skipped before any request: the stored token isn't
/// confirmed to carry the kind's scope (the account signed in before chattr
/// asked for it). Not auth-refreshable — refreshing never adds a scope — so
/// `HelixAuthRetry` passes it straight through.
struct LiveEventScopeNotGranted: Error, LocalizedError, Equatable {
    let scope: String

    var errorDescription: String? {
        "\(scope) isn't confirmed for this sign-in; skipped"
    }
}
