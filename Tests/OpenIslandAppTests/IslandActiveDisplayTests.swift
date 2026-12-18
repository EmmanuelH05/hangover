import Foundation
import Testing
@testable import OpenIslandApp

struct IslandActiveDisplayTests {
    private static func seeded(_ id: String = "A") -> IslandActiveDisplay {
        var d = IslandActiveDisplay()
        _ = d.pointerMoved(onto: id, at: 0, islandIsOpen: false)
        return d
    }

    @Test func firstSampleSetsActiveAndMovesAtOnce() {
        var d = IslandActiveDisplay()
        #expect(d.pointerMoved(onto: "A", at: 1, islandIsOpen: false) == .move(to: "A"))
        #expect(d.activeID == "A")
    }

    @Test func pointerOnSameDisplayStaysAndForgetsCandidate() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 1, islandIsOpen: false)
        #expect(d.candidateID == "B")
        #expect(d.pointerMoved(onto: "A", at: 1.1, islandIsOpen: false) == .stay)
        #expect(d.candidateID == nil)
        #expect(d.candidateSince == nil)
    }

    @Test func newDisplayWaitsForDwell() {
        var d = Self.seeded()
        #expect(d.pointerMoved(onto: "B", at: 2, islandIsOpen: false) == .wait(until: 2.5))
        #expect(d.candidateID == "B")
        #expect(d.candidateSince == 2)
    }

    @Test func sameCandidateBeforeDwellStays() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 2, islandIsOpen: false)
        #expect(d.pointerMoved(onto: "B", at: 2.3, islandIsOpen: false) == .stay)
        #expect(d.activeID == "A")
    }

    @Test func sameCandidateAfterDwellMoves() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 2, islandIsOpen: false)
        #expect(d.pointerMoved(onto: "B", at: 2.5, islandIsOpen: false) == .move(to: "B"))
        #expect(d.activeID == "B")
        #expect(d.candidateID == nil)
    }

    @Test func timerFiredAfterDwellMoves() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 2, islandIsOpen: false)
        #expect(d.timerFired(at: 2.6, islandIsOpen: false) == .move(to: "B"))
        #expect(d.activeID == "B")
    }

    @Test func backHomeBeforeDwellCancels() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 2, islandIsOpen: false)
        _ = d.pointerMoved(onto: "A", at: 2.2, islandIsOpen: false)
        #expect(d.timerFired(at: 2.6, islandIsOpen: false) == .stay)
        #expect(d.activeID == "A")
    }

    @Test func openIslandHoldsMoveThroughPointerAndTimer() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 2, islandIsOpen: true)
        #expect(d.pointerMoved(onto: "B", at: 3, islandIsOpen: true) == .stay)
        #expect(d.timerFired(at: 3, islandIsOpen: true) == .stay)
        #expect(d.activeID == "A")
        #expect(d.candidateID == "B")
    }

    @Test func islandClosedMovesAtOnceWhenDwellPassed() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 2, islandIsOpen: true)
        #expect(d.islandClosed(at: 3) == .move(to: "B"))
        #expect(d.activeID == "B")
        #expect(d.candidateID == nil)
    }

    @Test func islandClosedWaitsWhenCandidateIsYoung() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "B", at: 2, islandIsOpen: true)
        #expect(d.islandClosed(at: 2.2) == .wait(until: 2.5))
        #expect(d.activeID == "A")
    }

    @Test func islandClosedWithNoCandidateStays() {
        var d = Self.seeded()
        #expect(d.islandClosed(at: 5) == .stay)
    }

    @Test func activateWhileClosedMovesAtOnceAndForgetsCandidate() {
        var d = Self.seeded()
        _ = d.pointerMoved(onto: "C", at: 1, islandIsOpen: false)
        #expect(d.activate("B", at: 1.1, islandIsOpen: false) == .move(to: "B"))
        #expect(d.activeID == "B")
        #expect(d.candidateID == nil)
        #expect(d.candidateSince == nil)
    }

    @Test func activateWhileClosedOnActiveDisplayStays() {
        var d = Self.seeded()
        #expect(d.activate("A", at: 1, islandIsOpen: false) == .stay)
        #expect(d.activeID == "A")
    }

    @Test func activateWhileOpenWaitsForCloseThenMovesAtOnce() {
        var d = Self.seeded()
        #expect(d.activate("B", at: 4, islandIsOpen: true) == .stay)
        #expect(d.activeID == "A")
        #expect(d.candidateID == "B")
        #expect(d.candidateSince == 4 - IslandActiveDisplay.dwell)
        #expect(d.islandClosed(at: 4.1) == .move(to: "B"))
        #expect(d.activeID == "B")
    }

    @Test func activateWhileOpenThenPointerHomeForgetsIt() {
        var d = Self.seeded()
        _ = d.activate("B", at: 4, islandIsOpen: true)
        #expect(d.pointerMoved(onto: "A", at: 4.05, islandIsOpen: true) == .stay)
        #expect(d.islandClosed(at: 4.1) == .stay)
        #expect(d.activeID == "A")
    }

    @Test func screensChangedMovesToPointerDisplayWhenActiveGone() {
        var d = Self.seeded("A")
        #expect(d.screensChanged(connected: ["B", "C"], pointerOn: "C") == .move(to: "C"))
        #expect(d.activeID == "C")
    }

    @Test func screensChangedFallsBackToFirstConnected() {
        var d = Self.seeded("A")
        #expect(d.screensChanged(connected: ["B", "C"], pointerOn: nil) == .move(to: "B"))
        var e = Self.seeded("A")
        #expect(e.screensChanged(connected: ["B", "C"], pointerOn: "Z") == .move(to: "B"))
    }

    @Test func unpluggedCandidateIsForgotten() {
        var d = Self.seeded("A")
        _ = d.pointerMoved(onto: "B", at: 1, islandIsOpen: false)
        #expect(d.screensChanged(connected: ["A", "C"], pointerOn: "A") == .stay)
        #expect(d.candidateID == nil)
        #expect(d.candidateSince == nil)
        #expect(d.activeID == "A")
    }

    @Test func screensChangedWithNothingGoneStays() {
        var d = Self.seeded("A")
        #expect(d.screensChanged(connected: ["A", "B"], pointerOn: "B") == .stay)
        #expect(d.activeID == "A")
    }

    @Test func aCandidateThatChangesRestartsTheWaitFromItsOwnEntry() {
        var d = Self.seeded("A")
        #expect(d.pointerMoved(onto: "B", at: 2, islandIsOpen: false) == .wait(until: 2.5))
        // The pointer crosses to C before B's half second is up.
        #expect(d.pointerMoved(onto: "C", at: 2.4, islandIsOpen: false) == .wait(until: 2.9))
        #expect(d.candidateID == "C")
        #expect(d.candidateSince == 2.4)
        // B's time is not counted: 2.5 would have moved to B, but C has waited 0.1.
        #expect(d.pointerMoved(onto: "C", at: 2.5, islandIsOpen: false) == .stay)
        #expect(d.timerFired(at: 2.6, islandIsOpen: false) == .stay)
        #expect(d.activeID == "A")
        #expect(d.pointerMoved(onto: "C", at: 2.9, islandIsOpen: false) == .move(to: "C"))
        #expect(d.activeID == "C")
    }

    @Test func resetClearsAllThreeFields() {
        var d = Self.seeded("A")
        _ = d.pointerMoved(onto: "B", at: 1, islandIsOpen: false)
        d.reset()
        #expect(d.activeID == nil)
        #expect(d.candidateID == nil)
        #expect(d.candidateSince == nil)
    }

    @Test func forgettingTheCandidateKeepsTheActiveDisplayAndCancelsTheMove() {
        var d = Self.seeded("A")
        _ = d.activate("B", at: 1, islandIsOpen: true)
        #expect(d.candidateID == "B")
        d.forgetCandidate()
        #expect(d.activeID == "A")
        #expect(d.candidateID == nil)
        #expect(d.candidateSince == nil)
        #expect(d.islandClosed(at: 2) == .stay)
    }
}
