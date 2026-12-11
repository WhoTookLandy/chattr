#if os(iOS)
import Foundation

/// A per-slot hold record owned inside a `PlaybackSlot`.
public struct SlotHold: Equatable, Sendable {
    public let id: UUID
    public let reason: PlaybackHoldReason
    public let generation: Int
    /// Decided when the hold began (`PlaybackCenter.resumesOnRelease`).
    public let resumeOnRelease: Bool
}

/// A pause token returned by `PlaybackCenter.holdPlayback(_:)`.
///
/// Carries the generation of every slot (`primary` + `pinnedAudio`) that the
/// hold targeted when acquired, so releasing the token resumes each surviving
/// slot independently and ignores any slot that was stopped or changed channel.
public struct PlaybackHold: Equatable, Sendable {
    public let id: UUID
    public let reason: PlaybackHoldReason
    /// `slot.id` → `slot.generation` captured when the hold was acquired.
    public var slotGenerations: [UUID: Int]
}
#endif
