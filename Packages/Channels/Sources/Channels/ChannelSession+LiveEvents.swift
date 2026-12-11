import Foundation
import TwitchKit

/// Thin forwarding surface on `ChannelSession` delegating live-event state,
/// Helix reconciliation, and verification to `LiveEventsCoordinator`.
///
/// Only EventSub topic subscription (`subscribeToLiveEventTopic`) remains on
/// `ChannelSession` so all `activeSubscriptionIds` bookkeeping stays owned by
/// a single actor.
extension ChannelSession {

    // MARK: - Subscriber API

    /// The banner consumers currently subscribed. Read by tests.
    var liveEventSubscribers: [UUID: LiveEventsSubscription] {
        get async { await liveEventsCoordinator.subscribers }
    }

    /// Registers a banner consumer, primed with the current state.
    public func subscribeLiveEvents() async -> LiveEventsSubscription {
        await liveEventsCoordinator.subscribe()
    }

    /// Removes and closes a banner consumer. Idempotent.
    public func unsubscribeLiveEvents(_ token: UUID) async {
        await liveEventsCoordinator.unsubscribe(token)
    }

    // MARK: - Reduce + publish

    func applyLiveEvent(_ update: LiveEventUpdate) async {
        await liveEventsCoordinator.apply(update)
    }

    // MARK: - Startup (own channel only)

    static var liveEventsVerifyInterval: Duration { LiveEventsCoordinator.verifyInterval }

    func startLiveEvents() async {
        await withTaskGroup(of: Void.self) { group in
            for topic in EventSubTopics.liveEventSubscriptions(broadcasterID: channelId) {
                let subscription = topic.subscription
                let label = topic.label
                group.addTask { await self.subscribeToLiveEventTopic(subscription, label: label) }
            }
            group.addTask { await self.reconcileLiveEvents() }
        }
    }

    func beginLiveEvents() async {
        let task: Task<Void, Never> = Task { [weak self] in
            await self?.startLiveEvents()
        }
        await liveEventsCoordinator.startupStarted(task)
    }

    func verifyLiveEvents() async {
        await liveEventsCoordinator.verify()
    }

    var isVerifyingLiveEvents: Bool {
        get async { await liveEventsCoordinator.isVerifying }
    }

    public func appForegroundDidChange() async {
        await liveEventsCoordinator.appForegroundDidChange()
    }

    private func subscribeToLiveEventTopic(_ subscription: EventSubSubscription, label: String) async {
        guard !Task.isCancelled, !isStopped else { return }
        guard let id = await topics.subscribeToLiveEventTopic(subscription, label: label) else { return }
        if isStopped {
            await topics.unsubscribe([id])
        } else {
            activeSubscriptionIds.append(id)
        }
    }

    // MARK: - Helix reconcile

    public func reconcileLiveEvents() async {
        await liveEventsCoordinator.reconcile()
    }

    func waitForLiveEventsReconcile() async {
        await liveEventsCoordinator.waitForReconcile()
    }

    var isLiveEventsReconcilePending: Bool {
        get async { await liveEventsCoordinator.isReconcilePending }
    }

    var canFetchLiveEvents: Bool {
        get async { await liveEventsCoordinator.canFetch }
    }

    func fetchPollDeadline(pollId: String) async {
        await liveEventsCoordinator.fetchPollDeadline(pollId: pollId)
    }
}
