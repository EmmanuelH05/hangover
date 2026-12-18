import Foundation

/// Decides which display counts as "the display you're using" in the
/// "The screen you're using" mode. Pure value type: the caller hands in the
/// time (`ProcessInfo.processInfo.systemUptime`) and acts on the returned step.
struct IslandActiveDisplay: Equatable, Sendable {
    /// How long the pointer must stay on another display before the island follows.
    static let dwell: TimeInterval = 0.5

    private(set) var activeID: String?
    private(set) var candidateID: String?
    private(set) var candidateSince: TimeInterval?

    enum Step: Equatable, Sendable {
        case stay
        case wait(until: TimeInterval)
        case move(to: String)
    }

    /// A pointer sample. The first one ever sets the active display.
    mutating func pointerMoved(onto screenID: String, at now: TimeInterval, islandIsOpen: Bool) -> Step {
        guard let active = activeID else {
            activeID = screenID
            forgetCandidate()
            return .move(to: screenID)
        }
        if screenID == active {
            forgetCandidate()
            return .stay
        }
        if candidateID == screenID, candidateSince != nil {
            return settleCandidate(at: now, islandIsOpen: islandIsOpen)
        }
        candidateID = screenID
        candidateSince = now
        return .wait(until: now + Self.dwell)
    }

    /// The caller's timer, for a pointer that came to rest and sends no more samples.
    mutating func timerFired(at now: TimeInterval, islandIsOpen: Bool) -> Step {
        settleCandidate(at: now, islandIsOpen: islandIsOpen)
    }

    /// The island finished closing: a pending move may happen now.
    mutating func islandClosed(at now: TimeInterval) -> Step {
        guard let candidate = candidateID, let since = candidateSince else { return .stay }
        if now - since >= Self.dwell {
            activeID = candidate
            forgetCandidate()
            return .move(to: candidate)
        }
        return .wait(until: since + Self.dwell)
    }

    /// A press on a display's pill. Closed, the display becomes active at once.
    /// Open, it becomes the candidate with its wait already served, and the
    /// close that follows makes the move through `islandClosed`.
    mutating func activate(_ screenID: String, at now: TimeInterval, islandIsOpen: Bool) -> Step {
        if islandIsOpen {
            if screenID == activeID {
                forgetCandidate()
            } else {
                candidateID = screenID
                candidateSince = now - Self.dwell
            }
            return .stay
        }
        forgetCandidate()
        if screenID == activeID { return .stay }
        activeID = screenID
        return .move(to: screenID)
    }

    /// The set of connected displays changed.
    mutating func screensChanged(connected: [String], pointerOn: String?) -> Step {
        if let candidate = candidateID, !connected.contains(candidate) {
            forgetCandidate()
        }
        guard let active = activeID, !connected.contains(active) else { return .stay }
        let replacement: String?
        if let pointerOn, connected.contains(pointerOn) {
            replacement = pointerOn
        } else {
            replacement = connected.first
        }
        guard let replacement else {
            activeID = nil
            forgetCandidate()
            return .stay
        }
        activeID = replacement
        if candidateID == replacement { forgetCandidate() }
        return .move(to: replacement)
    }

    mutating func reset() {
        activeID = nil
        forgetCandidate()
    }

    private mutating func settleCandidate(at now: TimeInterval, islandIsOpen: Bool) -> Step {
        guard let candidate = candidateID, let since = candidateSince else { return .stay }
        guard now - since >= Self.dwell, !islandIsOpen else { return .stay }
        activeID = candidate
        forgetCandidate()
        return .move(to: candidate)
    }

    /// Drops the display that was waiting to become active. For a press on
    /// a pill that the island's own click rules answered by staying open.
    mutating func forgetCandidate() {
        candidateID = nil
        candidateSince = nil
    }
}
