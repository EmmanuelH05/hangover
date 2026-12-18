import AppKit
import Foundation
import Observation
import OpenIslandCore
import SwiftUI

@MainActor
@Observable
final class OverlayUICoordinator {

    private static let notificationSurfaceAutoCollapseDelay: TimeInterval = 10

    // Each of these three can change which request is the card on screen.
    // The agent shortcuts time a card from that moment.
    var notchStatus: NotchStatus = .closed {
        didSet {
            guard notchStatus != oldValue else { return }
            appModel?.refreshAgentHotkeyCard()
            appModel?.nook.widgetsCameIntoView()
        }
    }
    var notchOpenReason: NotchOpenReason? {
        didSet {
            guard notchOpenReason != oldValue else { return }
            appModel?.refreshAgentHotkeyCard()
            // A click that pins a boot-opened island puts its tiles in the
            // user's view without any of them appearing anew.
            appModel?.nook.widgetsCameIntoView()
        }
    }
    var islandSurface: IslandSurface = .sessionList() {
        didSet { if islandSurface != oldValue { appModel?.refreshAgentHotkeyCard() } }
    }
    var isOverlayVisible: Bool { notchStatus != .closed }

    /// True while the welcome tour holds the island open on the Nook page
    /// (D44). Set only by `setTourHoldsIslandOpen`.
    private(set) var tourHoldsIslandOpen = false

    /// Heights the opened island animates to. The panel controller resolves
    /// them and `publishOpenedLayout` writes it, only when it changed (D16).
    var openedLayout: IslandOpenedLayout = .placeholder

    /// What the opened island showed when `notchClose()` began, kept until
    /// the fade finishes or the island opens again (D16).
    var closingPresentation: IslandOpenedPresentation?

    var overlayDisplayOptions: [OverlayDisplayOption] = []
    var overlayPlacementDiagnostics: OverlayPlacementDiagnostics?

    var overlayDisplaySelectionID = OverlayDisplayOption.automaticID {
        didSet {
            guard overlayDisplaySelectionID != oldValue else {
                return
            }
            persistOverlayDisplayPreference()
            refreshDisplayTable()
            resetActiveDisplay()
            seedActiveDisplay()
            refreshOverlayPlacementNow()
            syncMirrorPanels()
        }
    }

    /// The display the island is on in the two pointer modes (the tracker's
    /// active id). Nil in the other modes, and until the first sample.
    private(set) var islandScreenID: String?

    /// The small pills on the displays the island is not on.
    @ObservationIgnored
    let mirrorPanels = IslandMirrorPanelController()

    var displayMode: OverlayDisplayMode {
        OverlayDisplayMode(selectionID: overlayDisplaySelectionID)
    }

    /// Test seam: the clock the half second is counted on.
    @ObservationIgnored
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Test seam: the display a point is on. The default reads the cached
    /// table only, since the pointer monitors fire up to twenty times a second.
    @ObservationIgnored
    var screenIDAtPoint: (NSPoint) -> String? = { _ in nil }

    /// Test seam: the ids of the connected displays.
    @ObservationIgnored
    var connectedScreenIDs: () -> [String] = { OverlayDisplayResolver.connectedScreenIDs() }

    /// Test seam: the frame of a connected display, used to fill the table.
    @ObservationIgnored
    var screenFrame: (String) -> CGRect? = { id in
        OverlayDisplayResolver.screen(withID: id)?.frame
    }

    /// Test seam: the pills to draw for these display ids.
    @ObservationIgnored
    var mirrorScreens: ([String]) -> [IslandMirrorScreen] = { ids in
        NSScreen.screens
            .filter { ids.contains(OverlayDisplayResolver.screenID(for: $0)) }
            .map { IslandMirrorScreen(screen: $0) }
    }

    /// The connected displays, id and frame, refreshed when the set or the
    /// choice changes. The pointer path reads this and nothing else.
    @ObservationIgnored
    private var displayTable: [(id: String, frame: CGRect)] = []

    @ObservationIgnored
    private var activeDisplay = IslandActiveDisplay()

    @ObservationIgnored
    private var dwellWorkItem: DispatchWorkItem?

    /// True while a half second wait is armed. Tests read it.
    var hasPendingDwell: Bool { dwellWorkItem != nil }

    /// The display of a pill pressed while the island was open. The island
    /// opens there once the fade ends and the move is made.
    @ObservationIgnored
    private var pressedMirrorID: String?

    @ObservationIgnored
    weak var appModel: AppModel?

    @ObservationIgnored
    var onStatusMessage: ((String) -> Void)?

    @ObservationIgnored
    var activeIslandCardSessionAccessor: (() -> AgentSession?)?

    @ObservationIgnored
    var isSoundMutedAccessor: (() -> Bool)?

    @ObservationIgnored
    var ignoresPointerExitAccessor: (() -> Bool)?

    /// Overrides the global cursor query so pointer-sensitive behavior stays
    /// deterministic when the host machine's real cursor happens to hover the
    /// overlay area (e.g. during unit tests).
    @ObservationIgnored
    var pointerLocationProvider: (() -> NSPoint)?

    @ObservationIgnored
    var harnessRuntimeMonitor: HarnessRuntimeMonitor?

    @ObservationIgnored
    let overlayPanelController = OverlayPanelController()

    @ObservationIgnored
    private var screenParametersObserver: NSObjectProtocol?

    @ObservationIgnored
    private var overlayDisplaySelectionTitle: String?

    @ObservationIgnored
    private var overlayTransitionGeneration: UInt64 = 0

    @ObservationIgnored
    private var notificationAutoCollapseTask: Task<Void, Never>?

    /// True from the first `scheduleLayoutRefresh()` of a run-loop turn until
    /// the one refresh it queued has run.
    @ObservationIgnored
    private var isLayoutRefreshPending = false

    /// How many layout refreshes ran. Tests read it to check coalescing.
    @ObservationIgnored
    private(set) var performedLayoutRefreshCount = 0

    /// The screen the last refresh resolved, so a layout change on the same
    /// screen can animate and one that moved screens cannot.
    @ObservationIgnored
    private var lastLayoutScreenID: String?

    var hasPendingNotificationAutoCollapse: Bool {
        notificationAutoCollapseTask != nil
    }

    @ObservationIgnored
    private var autoCollapseSurfaceHasBeenEntered = false

    /// True when the hold opened the island, or held it against a close.
    /// Releasing the hold closes an island it owns and no other.
    @ObservationIgnored
    private var tourOwnsOpenIsland = false

    @ObservationIgnored
    private var isPointerInsideIslandSurface = false

    /// Kept for API compatibility; always false. The close is a SwiftUI
    /// fade over a snapshot (`closingPresentation`), so nothing is pending.
    var isCloseTransitionPending: Bool { false }

    private var activeIslandCardSession: AgentSession? {
        activeIslandCardSessionAccessor?()
    }

    private var isSoundMuted: Bool {
        isSoundMutedAccessor?() ?? false
    }

    private var ignoresPointerExitDuringHarness: Bool {
        ignoresPointerExitAccessor?() ?? false
    }

    private var currentPointerLocation: NSPoint {
        pointerLocationProvider?() ?? NSEvent.mouseLocation
    }

    /// The display the window is asked to sit on. Internal because tests read it.
    var preferredOverlayScreenID: String? {
        switch displayMode {
        case .automatic: nil
        case .display(let id): id
        case .everyScreen, .activeScreen: islandScreenID
        }
    }

    // MARK: - Initialization

    /// Where the chosen display is saved. The app model hands in its own store.
    @ObservationIgnored var defaults: UserDefaults = .standard

    init() {
        overlayPanelController.onDeferredFrameChange = { [weak self] in
            self?.refreshPlacementDiagnostics()
        }
        screenIDAtPoint = { [weak self] point in
            self?.displayTable.first { NSMouseInRect(point, $0.frame, false) }?.id
        }
    }

    func restoreDisplayPreference() {
        let storedSelectionID = defaults.string(
            forKey: OverlayDisplayPreferencePolicy.preferenceDefaultsKey
        )
        let restoredSelectionID = OverlayDisplayPreferencePolicy.restoredSelectionID(
            from: storedSelectionID
        )

        if storedSelectionID != nil,
           restoredSelectionID == OverlayDisplayOption.automaticID {
            defaults.removeObject(forKey: OverlayDisplayPreferencePolicy.preferenceDefaultsKey)
            defaults.removeObject(forKey: OverlayDisplayPreferencePolicy.preferenceTitleDefaultsKey)
        }

        overlayDisplaySelectionTitle = defaults.string(
            forKey: OverlayDisplayPreferencePolicy.preferenceTitleDefaultsKey
        )
        overlayDisplaySelectionID = restoredSelectionID
    }

    /// Re-syncs the cached display options and the target panel placement
    /// whenever macOS reports a screen configuration change (hotplug,
    /// arrangement change, sleep/wake). Without this, the picker list keeps
    /// stale entries after disconnect, and a saved preference whose
    /// `CGDirectDisplayID` gets reused for a different physical display can
    /// silently route the island to the wrong screen.
    func startObservingDisplayChanges() {
        guard screenParametersObserver == nil else { return }
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshOverlayDisplayConfiguration()
            }
        }
    }

    isolated deinit {
        if let observer = screenParametersObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Overlay transitions

    func toggleOverlay() {
        if notchStatus == .closed {
            notchOpen(reason: .click)
        } else {
            notchClose()
        }
    }

    func notchOpen(reason: NotchOpenReason, surface: IslandSurface = .sessionList()) {
        // A pill pressed earlier no longer waits: the island opens for
        // another reason.
        pressedMirrorID = nil
        // A card has news to bring (D46). Opening by hover or click leaves
        // the swipe's hidden state alone.
        if IslandPointerRules.openingBringsBackHiddenContent(reason: reason) {
            appModel?.nook.closedContentHiddenBySwipe = false
        }
        // An island that opens starts with no line held. A card still on
        // screen for the closing fade may have reported one after the close.
        if notchStatus != .opened {
            appModel?.nook.forgetDrafts()
            // The design kit looks at its files again, for a change the other
            // copy of the app made, and says once what it could not read.
            appModel?.nook.design.islandOpened()
            // A What's new card on the open island counts as seen (D82).
            appModel?.updateFlow.noteIslandOpened()
        }
        transitionOverlay(
            to: .opened,
            reason: reason,
            surface: surface,
            interactive: true,
            beforeTransition: nil,
            afterStateChange: { [weak self] in
                guard let self else { return }
                self.autoCollapseSurfaceHasBeenEntered = false
                self.isPointerInsideIslandSurface = false
                self.updateNotificationAutoCollapse()
            },
            onPlacementResolved: { [weak self] in
                guard let self, let overlayPlacementDiagnostics else { return }
                self.onStatusMessage?("Overlay showing on \(overlayPlacementDiagnostics.targetScreenName) as \(overlayPlacementDiagnostics.modeDescription.lowercased()).")
            }
        )
    }

    func notchClose() {
        // The welcome tour holds the island open (D44). Whoever asks for a
        // close, a card that is gone, the 10 second timer, the boot
        // animation or a hotkey, gets the Nook page back instead, and the
        // hold closes it when it is released.
        if tourHoldsIslandOpen {
            returnToNookForTour()
            return
        }
        closeIsland()
    }

    private func closeIsland() {
        tourOwnsOpenIsland = false
        // Snapshot what is on screen before the surface and reason reset, so
        // the view keeps drawing it while the island fades out instead of
        // swapping a notification card for the list. A second close during
        // the fade keeps the first snapshot.
        if notchStatus != .closed || closingPresentation == nil {
            closingPresentation = appModel?.liveOpenedPresentation()
        }

        transitionOverlay(
            to: .closed,
            reason: nil,
            surface: .sessionList(),
            interactive: false,
            beforeTransition: { [weak self] in
                self?.notificationAutoCollapseTask?.cancel()
                self?.notificationAutoCollapseTask = nil
            },
            afterStateChange: { [weak self] in
                self?.autoCollapseSurfaceHasBeenEntered = false
                self?.isPointerInsideIslandSurface = false
                self?.appModel?.measuredNotificationContentHeight = 0
                self?.appModel?.nook.isEditingLayout = false
                // A closed island holds no line: the next one starts clean.
                self?.appModel?.nook.forgetDrafts()
                // What the design kit still has to write is written.
                self?.appModel?.nook.design.islandClosed()
                // Closing the island turns the mirror, the camera and the
                // ring light off. The next open never starts the camera.
                self?.appModel?.nook.isMirrorOn = false
                // A half-typed event is kept for the next "+".
                self?.appModel?.nook.closeEventEditor(keepingDraft: true)
                self?.appModel?.nook.calendarExtraRows = 0
            }
        )
        scheduleClosingPresentationClear()
    }

    /// Drops the close snapshot once the opened surface has finished fading,
    /// unless the island opened again in the meantime (opening clears it too).
    private func scheduleClosingPresentationClear() {
        let generation = overlayTransitionGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.openedSurfaceUnmountDelay) { [weak self] in
            guard let self,
                  self.overlayTransitionGeneration == generation,
                  self.notchStatus != .opened else {
                return
            }
            self.closingPresentationDidClear()
        }
    }

    /// The fade is over: the snapshot goes, and a move that waited for the
    /// close may happen now.
    func closingPresentationDidClear() {
        closingPresentation = nil
        // A pill pressed while the island was open is answered here and
        // nowhere else: a later move to that display must not open it.
        let pressed = pressedMirrorID
        pressedMirrorID = nil
        let step = activeDisplay.islandClosed(at: uptime())
        apply(step)
        if case .move(let id) = step, id == pressed {
            notchOpen(reason: .click)
        }
    }

    /// Coordinates overlay transitions.
    ///
    /// Shape morphing, content fade and corner radius are driven by SwiftUI
    /// `.animation()` modifiers reacting to `notchStatus` and `openedLayout`.
    /// The window is resized around them, never animated: it grows before the
    /// shape and shrinks after it (`OverlayPanelController.updatePlacement`).
    /// Opening publishes the layout before `notchStatus` flips, so the open
    /// spring lands on the right size.
    private func transitionOverlay(
        to status: NotchStatus,
        reason: NotchOpenReason?,
        surface: IslandSurface,
        interactive: Bool,
        beforeTransition: (() -> Void)?,
        afterStateChange: (() -> Void)? = nil,
        onPlacementResolved: (() -> Void)? = nil
    ) {
        beforeTransition?()

        overlayTransitionGeneration &+= 1

        // Reset measured notification height when the surface changes so stale
        // measurements from a previous notification don't mis-size the new one.
        if surface != islandSurface {
            appModel?.measuredNotificationContentHeight = 0
        }

        islandSurface = surface
        notchOpenReason = reason

        if status == .opened {
            closingPresentation = nil
            // Resolve and publish the heights now, with the surface and
            // reason already set and before `notchStatus` changes. Coming
            // from closed this is not animated; re-presenting while already
            // open follows the open-island rule in `publishOpenedLayout`.
            performLayoutRefresh(animated: true, allowsWithoutPanel: true)
        }

        notchStatus = status
        overlayPanelController.setInteractive(interactive)

        if status == .opened, let appModel {
            assignPlacementDiagnostics(
                overlayPanelController.show(
                    model: appModel,
                    preferredScreenID: preferredOverlayScreenID
                )
            )
        }

        afterStateChange?()
        onPlacementResolved?()
    }

    func notchPop() {
        guard notchStatus == .closed else { return }
        islandSurface = .sessionList()
        notchStatus = .popping
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.popDuration) { [weak self] in
            guard self?.notchStatus == .popping else { return }
            self?.notchStatus = .closed
        }
    }

    func performBootAnimation() {
        DispatchQueue.main.asyncAfter(deadline: .now() + IslandBootAnimation.openDelay) { [weak self] in
            // A link or a card may have opened the island already. The
            // animation leaves it alone.
            guard let self, IslandBootAnimation.shouldOpen(status: self.notchStatus) else { return }
            self.notchOpen(reason: .boot, surface: .sessionList())
            DispatchQueue.main.asyncAfter(deadline: .now() + IslandBootAnimation.openDuration) { [weak self] in
                // Closes only what it opened. An island a link pinned in
                // the meantime no longer carries the boot reason.
                guard let self, IslandBootAnimation.shouldClose(reason: self.notchOpenReason) else { return }
                self.notchClose()
            }
        }
    }

    func ensureOverlayPanel() {
        guard let appModel else { return }
        overlayPanelController.ensurePanel(model: appModel, preferredScreenID: preferredOverlayScreenID)
    }

    // Legacy compatibility
    func showOverlay() { notchOpen(reason: .click, surface: .sessionList()) }
    func hideOverlay() { notchClose() }

    /// A link from another app turned the page of an island that was only
    /// passing through: hover-opened, or up for the boot animation. It now
    /// stays open like one opened by a click.
    func pinIslandOpenedForLink() {
        guard notchStatus == .opened, IslandURLPageMove.pinsOnTurn(reason: notchOpenReason) else { return }
        notchOpenReason = .click
    }

    /// Transition from notification mode (single session) to full session list.
    /// - Parameter clearExpansion: If true, clears the actionable session's expansion
    ///   (used for completion notifications which are informational only).
    func expandNotificationToSessionList(clearExpansion: Bool = false) {
        if clearExpansion {
            islandSurface = .sessionList()
        }
        // When not clearing, keep actionableSessionID so approval/question expansion persists
        notchOpenReason = .click
        notificationAutoCollapseTask?.cancel()
        notificationAutoCollapseTask = nil
        refreshOverlayPlacementIfVisible()
    }

    /// The island's footprint for the tour's window. See
    /// `OverlayPanelController.openedIslandFootprint`.
    func openedIslandFootprint() -> OnboardingIslandFootprint? {
        overlayPanelController.openedIslandFootprint(
            model: appModel,
            preferredScreenID: preferredOverlayScreenID
        )
    }

    // MARK: - Display configuration

    func refreshOverlayDisplayConfiguration() {
        refreshDisplayTable()
        let reconciliation = OverlayDisplayPreferencePolicy.reconcile(
            availableOptions: overlayPanelController.availableDisplayOptions(),
            selectionID: overlayDisplaySelectionID,
            rememberedSelectionTitle: overlayDisplaySelectionTitle
        )
        overlayDisplaySelectionID = reconciliation.selectionID
        overlayDisplaySelectionTitle = reconciliation.selectionTitle
        overlayDisplayOptions = reconciliation.displayOptions
        persistOverlayDisplayPreference()

        if displayMode.followsPointer, displayTable.count > 1 {
            if activeDisplay.activeID == nil {
                seedActiveDisplay()
            } else {
                apply(activeDisplay.screensChanged(
                    connected: displayTable.map(\.id),
                    pointerOn: screenIDAtPoint(currentPointerLocation)
                ))
            }
        } else {
            resetActiveDisplay()
        }
        refreshOverlayPlacementNow()
        syncMirrorPanels()
    }

    // MARK: - The display you're using

    /// A pointer sample from the panel controller's monitors (M13, M14, M18).
    func notePointer(at location: NSPoint) {
        guard displayMode.followsPointer, displayTable.count > 1 else { return }
        let open = islandIsOpenForDisplayRule
        if displayMode.showsPillOnEveryScreen, !open,
           let mirrorID = mirrorPanels.screenID(at: location) {
            apply(activeDisplay.activate(mirrorID, at: uptime(), islandIsOpen: false))
            return
        }
        guard let id = screenIDAtPoint(location) else { return }
        apply(activeDisplay.pointerMoved(onto: id, at: uptime(), islandIsOpen: open))
    }

    /// A press on another display's pill (M15). Closed, that display becomes
    /// the island's at once. Open, the island closes and opens there.
    func notePress(at location: NSPoint) {
        guard displayMode.showsPillOnEveryScreen, displayTable.count > 1,
              let mirrorID = mirrorPanels.screenID(at: location) else { return }
        if islandIsOpenForDisplayRule {
            // The press is a click outside the open island, and the island's
            // own click rules answer it right after this: they close it, or
            // they keep it open (the tour's hold, an open picker, a decision
            // that is pending). This only remembers where to go.
            apply(activeDisplay.activate(mirrorID, at: uptime(), islandIsOpen: true))
            pressedMirrorID = mirrorID
        } else {
            apply(activeDisplay.activate(mirrorID, at: uptime(), islandIsOpen: false))
        }
    }

    /// The island's click rules have answered the press `notePress` saw. An
    /// island they kept open forgets the press and the display it named:
    /// without this it would jump there the next time it closed.
    func pressSettled() {
        guard pressedMirrorID != nil, notchStatus == .opened else { return }
        pressedMirrorID = nil
        activeDisplay.forgetCandidate()
    }

    /// The timer armed for a `.wait`: the pointer rested on another display.
    func dwellTimerFired() {
        dwellWorkItem = nil
        apply(activeDisplay.timerFired(at: uptime(), islandIsOpen: islandIsOpenForDisplayRule))
    }

    private var islandIsOpenForDisplayRule: Bool {
        notchStatus == .opened || closingPresentation != nil
    }

    private func apply(_ step: IslandActiveDisplay.Step) {
        switch step {
        case .stay:
            // With no display waiting any more (the pointer went home), a
            // timer armed for one has nothing left to do.
            if activeDisplay.candidateID == nil {
                dwellWorkItem?.cancel()
                dwellWorkItem = nil
            }
        case .wait(let until):
            armDwellTimer(until: until)
        case .move(let id):
            moveIsland(to: id)
        }
    }

    private func armDwellTimer(until: TimeInterval) {
        dwellWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.dwellTimerFired() }
        }
        dwellWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, until - uptime()), execute: item)
    }

    private func moveIsland(to id: String) {
        dwellWorkItem?.cancel()
        dwellWorkItem = nil
        islandScreenID = id
        refreshOverlayPlacementNow()
        syncMirrorPanels()
    }

    private func refreshDisplayTable() {
        displayTable = connectedScreenIDs().map { id in
            (id: id, frame: screenFrame(id) ?? .zero)
        }
    }

    private func resetActiveDisplay() {
        activeDisplay.reset()
        dwellWorkItem?.cancel()
        dwellWorkItem = nil
        pressedMirrorID = nil
        islandScreenID = nil
    }

    /// Starts the tracker on the pointer's display (or the first one), which
    /// gives the island and the pills a place before the first pointer sample.
    private func seedActiveDisplay() {
        guard displayMode.followsPointer, displayTable.count > 1 else { return }
        let id = screenIDAtPoint(currentPointerLocation) ?? displayTable[0].id
        if case .move(let moved) = activeDisplay.pointerMoved(onto: id, at: uptime(), islandIsOpen: false) {
            islandScreenID = moved
        }
    }

    private func syncMirrorPanels() {
        guard displayMode.showsPillOnEveryScreen, displayTable.count > 1, let appModel else {
            mirrorPanels.removeAll()
            return
        }
        let others = displayTable.map(\.id).filter { $0 != islandScreenID }
        mirrorPanels.sync(model: appModel, screens: mirrorScreens(others))
    }

    /// Coalesced: any number of calls in one run-loop turn become one layout
    /// refresh at the end of it.
    func refreshOverlayPlacement() {
        scheduleLayoutRefresh()
    }

    func refreshOverlayPlacementIfVisible() {
        scheduleLayoutRefresh()
    }

    /// Refreshes at once, without animation. For display changes, the open
    /// and show paths and tests.
    func refreshOverlayPlacementNow() {
        performLayoutRefresh(animated: false)
    }

    /// Asks for one layout refresh at the end of this run-loop turn. Content
    /// changes often arrive in bursts (a page switch resizes two to four
    /// times), and each refresh resolves the layout and may resize the window.
    func scheduleLayoutRefresh() {
        guard !isLayoutRefreshPending else {
            OverlayTrace.log("layout refresh requested (already pending)")
            return
        }

        isLayoutRefreshPending = true
        if OverlayTrace.isEnabled {
            let target = overlayPanelController.resolvePlacement(
                model: appModel,
                preferredScreenID: preferredOverlayScreenID
            )?.frame.height
            OverlayTrace.log("layout refresh requested (target height \(target.map { "\($0)" } ?? "none"))")
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isLayoutRefreshPending = false
            self.performLayoutRefresh(animated: true)
        }
    }

    /// Resolves the layout, applies the window frame, then publishes the
    /// layout: a grow reaches the window before the shape moves, and a
    /// shrink is left to the controller's delayed work item.
    ///
    /// Without a panel there is nothing to size, so only the diagnostics
    /// update, unless `allowsWithoutPanel` (the open path, which must publish
    /// before the first panel exists).
    func performLayoutRefresh(animated: Bool) {
        performLayoutRefresh(animated: animated, allowsWithoutPanel: false)
    }

    private func performLayoutRefresh(animated: Bool, allowsWithoutPanel: Bool) {
        performedLayoutRefreshCount += 1
        let signpost = OverlayTrace.signposter.beginInterval("LayoutRefresh")
        defer { OverlayTrace.signposter.endInterval("LayoutRefresh", signpost) }

        guard allowsWithoutPanel || overlayPanelController.hasPanel else {
            assignPlacementDiagnostics(
                overlayPanelController.placementDiagnostics(preferredScreenID: preferredOverlayScreenID)
            )
            OverlayTrace.log("layout refresh performed without a panel")
            return
        }

        guard let update = overlayPanelController.updatePlacement(
            model: appModel,
            preferredScreenID: preferredOverlayScreenID
        ) else {
            assignPlacementDiagnostics(nil)
            return
        }

        // The open path can run before the first panel exists; `show()` then
        // returns the diagnostics for the real panel size.
        if overlayPanelController.hasPanel {
            assignPlacementDiagnostics(update.diagnostics)
        }
        let placement = update.placement
        OverlayTrace.log(
            "layout refresh performed (target height \(placement.frame.height), shape \(placement.layout.shapeHeight), animated \(animated), status \(String(describing: notchStatus)))"
        )

        // While the island fades out the view keeps drawing the opened
        // layout, so it must not change under the fade.
        let holdsLayoutForClose = notchStatus != .opened && closingPresentation != nil
        if !holdsLayoutForClose {
            publishOpenedLayout(placement.layout, screenID: placement.screenID, animated: animated)
        }
        lastLayoutScreenID = placement.screenID
    }

    /// Publishes `layout` only when it changed. It animates with
    /// `Motion.islandResize` when `animated` and the island is open on the
    /// same screen as the last refresh; otherwise (opening, closed, another
    /// screen) it lands without animation.
    func publishOpenedLayout(_ layout: IslandOpenedLayout, screenID: String, animated: Bool) {
        guard layout != openedLayout else { return }

        let animates = animated && notchStatus == .opened && lastLayoutScreenID == screenID
        if animates {
            withMotion(Motion.islandResize) {
                openedLayout = layout
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                openedLayout = layout
            }
        }
    }

    /// Assigns only when the value differs, so views that read the
    /// diagnostics do not re-render on every refresh.
    private func assignPlacementDiagnostics(_ diagnostics: OverlayPlacementDiagnostics?) {
        guard diagnostics != overlayPlacementDiagnostics else { return }
        overlayPlacementDiagnostics = diagnostics
    }

    /// Re-reads the diagnostics after the window frame changed on its own
    /// (a delayed shrink).
    private func refreshPlacementDiagnostics() {
        assignPlacementDiagnostics(
            overlayPanelController.placementDiagnostics(preferredScreenID: preferredOverlayScreenID)
        )
    }

    // MARK: - The tour's hold (D44)

    /// Turns the welcome tour's hold on or off. On: the island is open on
    /// the Nook page and stays open; the pointer leaving, a click outside,
    /// a click on the notch and every other request to close leave it
    /// open (`IslandPointerRules`, `notchClose`). It opens without
    /// taking keyboard focus from the tour's window. Off: an island the
    /// hold opened, or held against a close, is closed; one the user had
    /// open before follows its own rules again.
    func setTourHoldsIslandOpen(_ holds: Bool) {
        guard holds != tourHoldsIslandOpen else { return }
        tourHoldsIslandOpen = holds
        if holds {
            showNookForTour()
        } else if tourOwnsOpenIsland {
            let wasOpen = notchStatus != .closed
            tourOwnsOpenIsland = false
            if wasOpen { closeIsland() }
        }
    }

    private func showNookForTour() {
        if notchStatus == .opened {
            // Already open for another reason: keep it and turn it to
            // the Nook page. It stays the user's, and closes under its
            // own rules once the hold is off.
            appModel?.showNookPage()
            return
        }
        tourOwnsOpenIsland = true
        appModel?.notchOpen(reason: .click, page: .nook)
    }

    /// A close was asked for while the hold is on. A card or the boot
    /// animation is replaced by the Nook page; the Nook page stays.
    private func returnToNookForTour() {
        guard notchStatus != .opened || notchOpenReason == .notification || notchOpenReason == .boot else { return }
        tourOwnsOpenIsland = true
        notificationAutoCollapseTask?.cancel()
        notificationAutoCollapseTask = nil
        appModel?.notchOpen(reason: .click, page: .nook)
    }

    // MARK: - Pointer tracking

    var shouldAutoCollapseOnMouseLeave: Bool {
        IslandPointerRules.pointerLeaveCloses(
            otherRules: autoCollapsesWithoutTourHold,
            holdsOpenForTour: tourHoldsIslandOpen
        )
    }

    private var autoCollapsesWithoutTourHold: Bool {
        if ignoresPointerExitDuringHarness {
            return false
        }

        guard notchStatus == .opened else {
            return false
        }

        // Dragging and resizing Nook widgets must not close the island.
        if appModel?.nook.isEditingLayout == true, appModel?.showsNookPage == true {
            return false
        }

        // A mirror in use must not vanish when the pointer drifts off, and
        // neither must a half-typed calendar event.
        if appModel?.showsNookPage == true,
           appModel?.nookMirrorHeight != nil || appModel?.nook.isAddingEvent == true {
            return false
        }

        // A question in the design card that waits for a name.
        if appModel?.showsNookPage == true, appModel?.nook.design.isAskingForName == true {
            return false
        }

        // The tray's share picker and the to-do date popover hang off the
        // island. Closing under one would pull it away mid-choice.
        if appModel?.nook.hasOpenPicker == true {
            return false
        }

        // Nor must a reply to an agent that is being typed.
        if appModel?.isTypingAgentReply == true {
            return false
        }

        // Nor a line typed in a widget and not saved: a note, a to-do, a
        // timer length (`NookDraft`).
        // Only on the Nook page: a card or the agents page shows no widget
        // that could hold one.
        if appModel?.showsNookPage == true, appModel?.nook.holdsUnsavedDraft == true {
            return false
        }

        if notchOpenReason == .hover && !islandSurface.isNotificationCard {
            return true
        }

        return notchOpenReason == .notification
            && islandSurface.autoDismissesWhenPresentedAsNotification(session: activeIslandCardSession)
    }

    var autoCollapseOnMouseLeaveRequiresPriorSurfaceEntry: Bool {
        guard notchOpenReason == .notification else { return false }
        // If the session was removed from state (e.g. by process monitoring),
        // default to requiring prior surface entry — prevents the notification
        // from closing immediately on pointer exit before the user sees it.
        guard let session = activeIslandCardSession else { return true }
        return islandSurface.autoDismissesWhenPresentedAsNotification(session: session)
    }

    var showsNotificationCard: Bool {
        islandSurface.isNotificationCard
    }

    func notePointerInsideIslandSurface() {
        guard shouldTrackPointerInsideIslandSurface else {
            return
        }

        isPointerInsideIslandSurface = true
        autoCollapseSurfaceHasBeenEntered = true

        if notchOpenReason == .notification {
            notificationAutoCollapseTask?.cancel()
            notificationAutoCollapseTask = nil
        }
    }

    func handlePointerExitedIslandSurface() {
        guard shouldTrackPointerInsideIslandSurface else {
            return
        }

        isPointerInsideIslandSurface = false

        guard shouldAutoCollapseOnMouseLeave else {
            return
        }

        guard !autoCollapseOnMouseLeaveRequiresPriorSurfaceEntry
                || autoCollapseSurfaceHasBeenEntered else {
            return
        }

        notchClose()
    }

    // MARK: - Notification surfaces

    func presentNotificationSurface(_ surface: IslandSurface) {
        guard surface.isNotificationCard else {
            return
        }

        guard !shouldPreserveCurrentNotificationSurface(against: surface) else {
            return
        }

        appModel?.measuredNotificationContentHeight = 0
        NotificationSoundService.playNotification(isMuted: isSoundMuted)
        notchOpen(reason: .notification, surface: surface)
    }

    func shouldPreserveCurrentNotificationSurface(against candidate: IslandSurface) -> Bool {
        guard candidate.isNotificationCard,
              notchStatus == .opened,
              notchOpenReason == .notification,
              islandSurface.isNotificationCard,
              islandSurface != candidate else {
            return false
        }

        return isPointerInsideCurrentNotificationCard
    }

    func reconcileIslandSurfaceAfterStateChange() {
        guard islandSurface.isNotificationCard else {
            return
        }

        let session = activeIslandCardSession
        guard islandSurface.matchesCurrentState(of: session) else {
            if notchOpenReason == .notification {
                notchClose()
            } else {
                islandSurface = .sessionList()
            }
            return
        }

        updateNotificationAutoCollapse()
    }

    func dismissNotificationSurfaceIfPresent(for sessionID: String) {
        guard islandSurface.sessionID == sessionID,
              notchOpenReason == .notification else {
            return
        }

        notchClose()
    }

    func dismissOverlayForJump() {
        guard isOverlayVisible else {
            return
        }

        notchClose()
    }

    private func updateNotificationAutoCollapse() {
        notificationAutoCollapseTask?.cancel()
        notificationAutoCollapseTask = nil

        guard notchStatus == .opened,
              notchOpenReason == .notification,
              islandSurface.autoDismissesWhenPresentedAsNotification(session: activeIslandCardSession) else {
            return
        }

        if overlayPanelController.isPointInExpandedArea(currentPointerLocation) {
            notePointerInsideIslandSurface()
            return
        }

        notificationAutoCollapseTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(Self.notificationSurfaceAutoCollapseDelay))
            } catch {
                // Task was cancelled (e.g. a new event reset the timer).
                // Do NOT proceed — the replacement task owns the new timer.
                return
            }

            guard let self,
                  self.notchStatus == .opened,
                  self.notchOpenReason == .notification,
                  self.islandSurface.autoDismissesWhenPresentedAsNotification(session: self.activeIslandCardSession) else {
                return
            }

            guard !self.shouldDeferTimedNotificationAutoCollapse else {
                return
            }

            self.notchClose()
        }
    }

    var shouldDeferTimedNotificationAutoCollapse: Bool {
        isPointerInsideIslandSurface
            || overlayPanelController.isPointInExpandedArea(currentPointerLocation)
            || appModel?.isTypingAgentReply == true
    }

    private var shouldTrackPointerInsideIslandSurface: Bool {
        shouldAutoCollapseOnMouseLeave
            || (notchStatus == .opened && notchOpenReason == .notification && islandSurface.isNotificationCard)
    }

    private var isPointerInsideCurrentNotificationCard: Bool {
        isPointerInsideIslandSurface
            || overlayPanelController.isPointInExpandedArea(currentPointerLocation)
    }

    // MARK: - Debug snapshots (overlay portion)

    func applyOverlayState(from snapshot: IslandDebugSnapshot, presentOverlay: Bool, autoCollapseNotificationCards: Bool) {
        notificationAutoCollapseTask?.cancel()
        notificationAutoCollapseTask = nil
        autoCollapseSurfaceHasBeenEntered = false
        isPointerInsideIslandSurface = false

        islandSurface = snapshot.islandSurface
        notchOpenReason = snapshot.notchOpenReason
        closingPresentation = nil
        if presentOverlay, snapshot.notchStatus == .opened {
            // Same order as a real open: heights first, then the status.
            performLayoutRefresh(animated: true, allowsWithoutPanel: true)
        }
        notchStatus = snapshot.notchStatus

        if autoCollapseNotificationCards {
            updateNotificationAutoCollapse()
        }

        guard presentOverlay, let appModel else {
            return
        }

        // Immediate interactivity update.
        let interactive = snapshot.notchStatus == .opened
        overlayPanelController.setInteractive(interactive)

        // Present the panel on the next run-loop iteration, after the state above lands.
        overlayTransitionGeneration &+= 1
        let capturedGeneration = overlayTransitionGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.overlayTransitionGeneration == capturedGeneration else { return }
            switch snapshot.notchStatus {
            case .opened:
                self.assignPlacementDiagnostics(
                    self.overlayPanelController.show(
                        model: appModel,
                        preferredScreenID: self.preferredOverlayScreenID
                    )
                )
            case .closed, .popping:
                self.overlayPanelController.ensurePanel(
                    model: appModel,
                    preferredScreenID: self.preferredOverlayScreenID
                )
                self.refreshOverlayPlacementNow()
            }
            self.harnessRuntimeMonitor?.recordMilestone("overlayPresented", message: snapshot.title)
        }
    }

    // MARK: - Persistence

    private func persistOverlayDisplayPreference() {
        if overlayDisplaySelectionID == OverlayDisplayOption.automaticID {
            overlayDisplaySelectionTitle = nil
            defaults.removeObject(forKey: OverlayDisplayPreferencePolicy.preferenceDefaultsKey)
            defaults.removeObject(forKey: OverlayDisplayPreferencePolicy.preferenceTitleDefaultsKey)
        } else {
            if let selectedOption = overlayDisplayOptions.first(where: {
                $0.id == overlayDisplaySelectionID && $0.isAvailable
            }) {
                overlayDisplaySelectionTitle = selectedOption.title
            }
            defaults.set(
                overlayDisplaySelectionID,
                forKey: OverlayDisplayPreferencePolicy.preferenceDefaultsKey
            )
            if let overlayDisplaySelectionTitle {
                defaults.set(
                    overlayDisplaySelectionTitle,
                    forKey: OverlayDisplayPreferencePolicy.preferenceTitleDefaultsKey
                )
            }
        }
    }
}
