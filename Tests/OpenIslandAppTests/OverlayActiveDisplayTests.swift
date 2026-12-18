import AppKit
import Testing
@testable import OpenIslandApp

/// The coordinator's side of "Every screen" and "The screen you're using":
/// everything goes through the test seams, with made-up ids and frames.
@MainActor
struct OverlayActiveDisplayTests {
    private typealias Rig = OverlayTestDisplays

    private func makeModel(
        _ rig: Rig,
        selection: String? = nil
    ) -> (model: AppModel, overlay: OverlayUICoordinator) {
        let model = rig.makeModel()
        if let selection {
            model.overlay.overlayDisplaySelectionID = selection
        }
        return (model, model.overlay)
    }

    // MARK: Modes that do not follow the pointer

    @Test
    func automaticAndAPinnedDisplayIgnoreThePointer() {
        for selection in [OverlayDisplayOption.automaticID, "A"] {
            let rig = Rig()
            let (model, overlay) = makeModel(rig, selection: selection)
            withExtendedLifetime(model) {}
            if selection == OverlayDisplayOption.automaticID {
                // Automatic is the default, so the didSet returns early and the
                // table would still hold the Mac's real screens. Load the
                // made-up table first by visiting a pinned display.
                overlay.overlayDisplaySelectionID = "A"
                overlay.overlayDisplaySelectionID = OverlayDisplayOption.automaticID
            }
            overlay.notePointer(at: Rig.inside("B"))
            rig.now += 1
            overlay.dwellTimerFired()
            overlay.notePointer(at: Rig.onPill("B"))
            overlay.notePress(at: Rig.onPill("B"))
            #expect(overlay.islandScreenID == nil)
            #expect(overlay.mirrorPanels.screenIDs.isEmpty)
        }
    }

    @Test
    func withOneDisplayThePointerModesChangeNothing() {
        for selection in [OverlayDisplayOption.everyScreenID, OverlayDisplayOption.activeScreenID] {
            let rig = Rig()
            rig.ids = ["A"]
            let (_, overlay) = makeModel(rig, selection: selection)
            overlay.notePointer(at: Rig.inside("A"))
            overlay.notePointer(at: Rig.onPill("A"))
            rig.now += 1
            overlay.dwellTimerFired()
            #expect(overlay.islandScreenID == nil)
            #expect(overlay.mirrorPanels.screenIDs.isEmpty)
        }
    }

    // MARK: The screen you're using

    @Test
    func theIslandStartsOnThePointersDisplay() {
        let rig = Rig()
        rig.pointer = Rig.inside("B")
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        #expect(overlay.islandScreenID == "B")
    }

    @Test
    func aPointerOnAnotherDisplayMovesTheIslandAfterHalfASecond() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        #expect(overlay.islandScreenID == "A")

        overlay.notePointer(at: Rig.inside("B"))
        #expect(overlay.islandScreenID == "A")
        rig.now += 0.4
        overlay.dwellTimerFired()
        #expect(overlay.islandScreenID == "A")
        rig.now += 0.1
        overlay.dwellTimerFired()
        #expect(overlay.islandScreenID == "B")
    }

    @Test
    func goingBackHomeCancelsTheMove() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        overlay.notePointer(at: Rig.inside("B"))
        rig.now += 0.3
        overlay.notePointer(at: Rig.inside("A"))
        rig.now += 0.5
        overlay.dwellTimerFired()
        #expect(overlay.islandScreenID == "A")
    }

    @Test
    func anOpenIslandHoldsTheMoveAndTheEndOfItsFadeMakesIt() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        overlay.notchStatus = .opened

        overlay.notePointer(at: Rig.inside("B"))
        rig.now += 0.6
        overlay.dwellTimerFired()
        overlay.notePointer(at: Rig.inside("B"))
        #expect(overlay.islandScreenID == "A")

        overlay.notchStatus = .closed
        overlay.closingPresentationDidClear()
        #expect(overlay.islandScreenID == "B")
    }

    @Test
    func aFadingIslandStillCountsAsOpen() throws {
        let rig = Rig()
        let (model, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        // The coordinator holds the model weakly, and the fade needs it.
        withExtendedLifetime(model) {}
        overlay.notchOpen(reason: .click)
        overlay.notchClose()
        overlay.notePointer(at: Rig.inside("B"))
        rig.now += 0.6
        overlay.notePointer(at: Rig.inside("B"))
        try #require(overlay.closingPresentation != nil)
        #expect(overlay.islandScreenID == "A")
        overlay.closingPresentationDidClear()
        #expect(overlay.islandScreenID == "B")
    }

    // MARK: Every screen

    @Test
    func everyScreenDrawsAPillOnEveryDisplayButTheIslands() {
        let rig = Rig()
        rig.ids = ["A", "B", "C"]
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        #expect(overlay.islandScreenID == "A")
        #expect(overlay.mirrorPanels.screenIDs == ["B", "C"])
    }

    @Test
    func aPointerOnAPillMovesTheIslandAtOnce() {
        let rig = Rig()
        rig.ids = ["A", "B", "C"]
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)

        overlay.notePointer(at: Rig.onPill("B"))
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.mirrorPanels.screenIDs == ["A", "C"])
    }

    @Test
    func aPointerBesideAPillWaitsHalfASecondAndFollowsTheMove() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        overlay.notePointer(at: Rig.inside("B"))
        #expect(overlay.islandScreenID == "A")
        rig.now += 0.5
        overlay.dwellTimerFired()
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.mirrorPanels.screenIDs == ["A"])
    }

    @Test
    func aPressOnAPillWhileClosedMovesTheIslandThere() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        overlay.notePress(at: Rig.onPill("B"))
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.notchStatus == .closed)
    }

    @Test
    func aPressOnAPillWhileOpenClosesMovesAndOpensThere() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        overlay.notchOpen(reason: .click)
        #expect(overlay.notchStatus == .opened)

        // The press itself closes nothing: the island's own click rules do,
        // right after it. Here they dismiss, as a click outside does.
        overlay.notePress(at: Rig.onPill("B"))
        #expect(overlay.notchStatus == .opened)
        overlay.notchClose()
        overlay.pressSettled()
        #expect(overlay.notchStatus == .closed)
        #expect(overlay.islandScreenID == "A")

        overlay.closingPresentationDidClear()
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.notchStatus == .opened)
        #expect(overlay.notchOpenReason == .click)
        #expect(overlay.mirrorPanels.screenIDs == ["A"])
    }

    @Test
    func aPressTheClickRulesRefuseIsForgotten() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        overlay.notchOpen(reason: .click)

        // The rules keep the island open (the tour's hold, an open picker,
        // a decision that is pending): nothing closes it after the press.
        overlay.notePress(at: Rig.onPill("B"))
        overlay.pressSettled()
        #expect(overlay.notchStatus == .opened)

        // A close much later must not jump to B, and must not reopen there.
        rig.now += 60
        overlay.notchClose()
        overlay.closingPresentationDidClear()
        #expect(overlay.islandScreenID == "A")
        #expect(overlay.notchStatus == .closed)
        #expect(overlay.mirrorPanels.screenIDs == ["B"])
    }

    @Test
    func aPressOnAPillOpensThereOnlyAtTheFadeThatFollowsIt() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        overlay.notchOpen(reason: .click)
        overlay.notePress(at: Rig.onPill("B"))
        overlay.notchClose()
        overlay.pressSettled()
        overlay.closingPresentationDidClear()
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.notchStatus == .opened)

        // Closed again and moved back to A by the pointer, a later move to B
        // is a plain move: the old press is gone.
        overlay.notchClose()
        overlay.closingPresentationDidClear()
        overlay.notePointer(at: Rig.inside("A"))
        rig.now += 0.5
        overlay.dwellTimerFired()
        #expect(overlay.islandScreenID == "A")
        overlay.notePointer(at: Rig.inside("B"))
        rig.now += 0.5
        overlay.dwellTimerFired()
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.notchStatus == .closed)
    }

    @Test
    func aPressedPillIsForgottenWhenTheIslandOpensForAnotherReason() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        overlay.notchOpen(reason: .click)
        overlay.notePress(at: Rig.onPill("B"))
        overlay.notchOpen(reason: .click)
        overlay.notchClose()
        overlay.closingPresentationDidClear()
        // The move to B was already served by the first press, and the second
        // open cleared the pending open there.
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.notchStatus == .closed)
    }

    // MARK: Displays coming and going

    @Test
    func aThirdDisplayGetsAPillAndOneUnpluggedLosesIt() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        #expect(overlay.mirrorPanels.screenIDs == ["B"])

        rig.ids = ["A", "B", "C"]
        overlay.refreshOverlayDisplayConfiguration()
        #expect(overlay.mirrorPanels.screenIDs == ["B", "C"])

        rig.ids = ["A", "B"]
        overlay.refreshOverlayDisplayConfiguration()
        #expect(overlay.mirrorPanels.screenIDs == ["B"])
    }

    @Test
    func theIslandsOwnDisplayUnpluggedMovesItToThePointersDisplay() {
        let rig = Rig()
        rig.ids = ["A", "B", "C"]
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        #expect(overlay.islandScreenID == "A")

        rig.ids = ["B", "C"]
        rig.pointer = Rig.inside("C")
        overlay.refreshOverlayDisplayConfiguration()
        #expect(overlay.islandScreenID == "C")
        #expect(overlay.mirrorPanels.screenIDs == ["B"])
    }

    @Test
    func backToOneDisplayBehavesLikeAutomatic() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        rig.ids = ["B"]
        overlay.refreshOverlayDisplayConfiguration()
        #expect(overlay.islandScreenID == nil)
        #expect(overlay.mirrorPanels.screenIDs.isEmpty)
    }

    // MARK: The pills and the choice

    @Test
    func theOtherDisplaysCarryPillsOnlyInEveryScreen() {
        let rig = Rig()
        rig.ids = ["A", "B", "C"]
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        #expect(overlay.mirrorPanels.screenIDs == ["B", "C"])

        overlay.overlayDisplaySelectionID = OverlayDisplayOption.activeScreenID
        #expect(overlay.mirrorPanels.screenIDs.isEmpty)

        overlay.overlayDisplaySelectionID = "B"
        #expect(overlay.mirrorPanels.screenIDs.isEmpty)

        overlay.overlayDisplaySelectionID = OverlayDisplayOption.automaticID
        #expect(overlay.mirrorPanels.screenIDs.isEmpty)
    }

    @Test
    func choosingAutomaticAgainRemovesThePills() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        #expect(overlay.mirrorPanels.screenIDs == ["B"])

        overlay.overlayDisplaySelectionID = OverlayDisplayOption.automaticID
        #expect(overlay.mirrorPanels.screenIDs.isEmpty)
        #expect(overlay.islandScreenID == nil)
        overlay.notePointer(at: Rig.onPill("B"))
        #expect(overlay.islandScreenID == nil)
    }

    @Test
    func theIslandsPlacementFollowsTheModeThroughIslandScreenID() {
        let rig = Rig()
        rig.pointer = Rig.inside("B")
        let (_, overlay) = makeModel(rig)

        overlay.overlayDisplaySelectionID = OverlayDisplayOption.automaticID
        #expect(overlay.islandScreenID == nil)
        overlay.overlayDisplaySelectionID = "A"
        #expect(overlay.islandScreenID == nil)
        overlay.overlayDisplaySelectionID = OverlayDisplayOption.activeScreenID
        #expect(overlay.islandScreenID == "B")
        overlay.overlayDisplaySelectionID = OverlayDisplayOption.everyScreenID
        #expect(overlay.islandScreenID == "B")
    }

    @Test
    func theDefaultPointLookupReadsTheCachedTable() {
        let rig = Rig()
        let (_, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        #expect(overlay.screenIDAtPoint(Rig.inside("B")) == "B")
        #expect(overlay.screenIDAtPoint(NSPoint(x: -500, y: -500)) == nil)
    }

    // MARK: The window follows the tracker

    @Test
    func theWindowFollowsTheTrackerInEveryMode() {
        let rig = Rig()
        let (model, overlay) = makeModel(rig, selection: "A")
        withExtendedLifetime(model) {}
        #expect(overlay.preferredOverlayScreenID == "A")
        overlay.overlayDisplaySelectionID = OverlayDisplayOption.automaticID
        #expect(overlay.preferredOverlayScreenID == nil)

        for selection in [OverlayDisplayOption.activeScreenID, OverlayDisplayOption.everyScreenID] {
            overlay.overlayDisplaySelectionID = selection
            #expect(overlay.preferredOverlayScreenID == "A")
            #expect(overlay.preferredOverlayScreenID == overlay.islandScreenID)

            let before = overlay.performedLayoutRefreshCount
            overlay.notePointer(at: Rig.inside("B"))
            rig.now += 0.5
            overlay.dwellTimerFired()
            #expect(overlay.islandScreenID == "B")
            #expect(overlay.preferredOverlayScreenID == "B")
            #expect(overlay.performedLayoutRefreshCount > before)

            // Leaving the mode forgets B; the next mode seeds from the pointer on A.
            overlay.overlayDisplaySelectionID = OverlayDisplayOption.automaticID
        }
    }

    // MARK: Every screen with the island open

    @Test
    func anOpenIslandIgnoresAPointerOnAnotherPill() {
        let rig = Rig()
        let (model, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        withExtendedLifetime(model) {}
        overlay.notchOpen(reason: .click)

        overlay.notePointer(at: Rig.onPill("B"))
        rig.now += 1
        overlay.dwellTimerFired()
        overlay.notePointer(at: Rig.onPill("B"))
        #expect(overlay.islandScreenID == "A")
        #expect(overlay.mirrorPanels.screenIDs == ["B"])
    }

    @Test
    func aFadingIslandIgnoresAPointerOnAnotherPillAndMovesAfterTheFade() throws {
        let rig = Rig()
        let (model, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        withExtendedLifetime(model) {}
        overlay.notchOpen(reason: .click)
        overlay.notchClose()
        try #require(overlay.closingPresentation != nil)

        overlay.notePointer(at: Rig.onPill("B"))
        rig.now += 1
        overlay.dwellTimerFired()
        overlay.notePointer(at: Rig.onPill("B"))
        #expect(overlay.islandScreenID == "A")
        #expect(overlay.mirrorPanels.screenIDs == ["B"])

        overlay.closingPresentationDidClear()
        #expect(overlay.islandScreenID == "B")
        #expect(overlay.mirrorPanels.screenIDs == ["A"])
        #expect(overlay.notchStatus == .closed)
    }

    // MARK: Docking

    @Test
    func aSecondDisplayAppearingSetsTheIslandAndPillsTheOtherOnly() {
        let rig = Rig()
        rig.ids = ["A"]
        let (model, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        withExtendedLifetime(model) {}
        #expect(overlay.islandScreenID == nil)
        #expect(overlay.mirrorPanels.screenIDs.isEmpty)

        rig.ids = ["A", "B"]
        overlay.refreshOverlayDisplayConfiguration()
        #expect(overlay.islandScreenID == "A")
        #expect(overlay.mirrorPanels.screenIDs == ["B"])
    }

    // MARK: The half second arms a timer

    @Test
    func theHalfSecondArmsATimerAndEveryExitClearsIt() {
        let rig = Rig()
        let (model, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        withExtendedLifetime(model) {}
        #expect(!overlay.hasPendingDwell)

        // The pointer goes home.
        overlay.notePointer(at: Rig.inside("B"))
        #expect(overlay.hasPendingDwell)

        // The move is made.
        rig.now += 0.5
        overlay.notePointer(at: Rig.inside("B"))
        #expect(overlay.islandScreenID == "B")
        #expect(!overlay.hasPendingDwell)

        // The mode changes.
        overlay.notePointer(at: Rig.inside("A"))
        #expect(overlay.hasPendingDwell)
        overlay.overlayDisplaySelectionID = OverlayDisplayOption.automaticID
        #expect(!overlay.hasPendingDwell)

        // The displays drop to one.
        overlay.overlayDisplaySelectionID = OverlayDisplayOption.activeScreenID
        overlay.notePointer(at: Rig.inside("B"))
        #expect(overlay.hasPendingDwell)
        rig.ids = ["A"]
        overlay.refreshOverlayDisplayConfiguration()
        #expect(!overlay.hasPendingDwell)
    }

    /// Separate from the test above on purpose: it names the one exit that
    /// does not clear the timer today. `notePointer` onto the home display
    /// gets `.stay` from the tracker, and `apply(.stay)` leaves the armed item
    /// alone. The timer then fires into a tracker with no candidate, which is
    /// harmless, but the ruling asks for it to be gone.
    @Test
    func theTimerIsGoneOnceThePointerGoesHome() {
        let rig = Rig()
        let (model, overlay) = makeModel(rig, selection: OverlayDisplayOption.activeScreenID)
        withExtendedLifetime(model) {}
        overlay.notePointer(at: Rig.inside("B"))
        #expect(overlay.hasPendingDwell)
        rig.now += 0.2
        overlay.notePointer(at: Rig.inside("A"))
        #expect(!overlay.hasPendingDwell)
    }

    // MARK: A press left unanswered

    @Test
    func aPressTheOpenIslandNeverAnsweredLeavesTheIslandWhereItWas() {
        let rig = Rig()
        let (model, overlay) = makeModel(rig, selection: OverlayDisplayOption.everyScreenID)
        withExtendedLifetime(model) {}
        overlay.notchOpen(reason: .click)

        overlay.notePress(at: Rig.onPill("B"))
        overlay.notePointer(at: Rig.inside("A"))
        overlay.notchClose()
        overlay.pressSettled()
        overlay.closingPresentationDidClear()
        #expect(overlay.islandScreenID == "A")
        #expect(overlay.notchStatus == .closed)
        #expect(overlay.mirrorPanels.screenIDs == ["B"])
    }

    // MARK: The choice survives a relaunch

    @Test
    func theChoiceSurvivesARelaunch() {
        for selection in [OverlayDisplayOption.everyScreenID, OverlayDisplayOption.activeScreenID] {
            let defaults = MemoryDefaults()
            let first = AppModel(defaults: defaults)
            first.overlay.overlayDisplaySelectionID = selection
            #expect(first.overlay.overlayDisplaySelectionID == selection)

            let second = AppModel(defaults: defaults)
            #expect(second.overlay.overlayDisplaySelectionID == selection)
            #expect(second.overlay.displayMode == first.overlay.displayMode)
        }
    }
}
