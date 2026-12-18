import Foundation
import SwiftUI
import Testing
@testable import OpenIslandApp
import OpenIslandCore

@MainActor
struct ClosedPillInputsTests {
    @Test
    func eachProfileShowsItsOwnChoices() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .running)])

        let notch = model.closedPillInputs(for: .notch)
        let topBar = model.closedPillInputs(for: .topBar)

        #expect(notch.label == "alpha")
        #expect(topBar.label == nil)
        #expect(notch.rightSlot == .count(1))
        if case .agents? = topBar.rightSlot {} else { Issue.record("Expected the top bar's agent grid") }
        #expect(notch.leftSlot == nil)
        if case .date? = topBar.leftSlot {} else { Issue.record("Expected the top bar's date tile") }
        #expect(notch.rightExtra == nil)
        #expect(topBar.rightExtra == .agentSlot(.count(1)))
        #expect(!notch.showsAttentionDot && !topBar.showsAttentionDot)
    }

    @Test
    func aWaitingAgentShowsOnTheIslandsOwnPill() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .waitingForApproval)])
        #expect(model.islandClosedMode == .waiting)
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let inputs = model.closedPillInputs(for: profile)
            #expect(inputs.mode == .waiting)
            #expect(inputs.agentsNeedAttention)
            #expect(!inputs.showsAttentionDot)
        }
    }

    @Test
    func aPillSwipedAwayShowsNothingOnEitherKindOfDisplay() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .running)])
        model.nook.closedContentHiddenBySwipe = true
        #expect(model.closedContentIsHidden)
        #expect(model.islandClosedMode == .running)
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let inputs = model.closedPillInputs(for: profile)
            // The pill is idle while hidden, whatever the agent is doing.
            #expect(inputs.mode == .idle)
            #expect(inputs.label == nil)
            #expect(inputs.rightSlot == nil)
            #expect(inputs.leftSlot == .hidden)
            #expect(inputs.rightExtra == nil)
            #expect(inputs.agentStatusTint == nil)
        }
    }

    @Test
    func mirrorWhileAnAgentWaitsHidesTheWaitingState() {
        let model = makeModel()
        model.state = SessionState(sessions: [
            makeSession(id: "alpha", phase: .waitingForApproval),
            makeSession(id: "beta", phase: .running),
        ])
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let mirror = model.mirrorPillInputs(for: profile)
            #expect(mirror.mode == .running)
            #expect(!mirror.agentsNeedAttention)
            #expect(mirror.agentStatusTint != IslandDesignPalette.Status.waitingAggregate)
            #expect(mirror.agentStatusTint == IslandDesignPalette.Status.running)
            #expect(mirror.showsAttentionDot)
        }
    }

    @Test
    func mirrorWhileOnlyAnAgentWaitsIsIdle() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .waitingForApproval)])
        let mirror = model.mirrorPillInputs(for: .notch)
        #expect(mirror.mode == .idle)
        #expect(mirror.agentStatusTint == nil)
        #expect(!mirror.agentsNeedAttention)
        #expect(mirror.showsAttentionDot)
    }

    @Test
    func mirrorWithNothingWaitingEqualsTheClosedPill() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .running)])
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let closed = model.closedPillInputs(for: profile)
            let mirror = model.mirrorPillInputs(for: profile)
            #expect(mirror.mode == closed.mode)
            #expect(mirror.label == closed.label)
            #expect(mirror.activity == closed.activity)
            #expect(mirror.rightSlot == closed.rightSlot)
            #expect(mirror.leftSlot == closed.leftSlot)
            #expect(mirror.rightExtra == closed.rightExtra)
            #expect(!mirror.showsAttentionDot)
        }
    }

    @Test
    func mirrorActivityEqualsTheClosedPillWithMusicPlaying() {
        let fixture = DemoFixture.showingMusic()
        defer { fixture.remove() }
        let model = makeMusicModel(on: fixture)
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .running)])
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let closed = model.closedPillInputs(for: profile)
            let mirror = model.mirrorPillInputs(for: profile)
            #expect(closed.activity != nil)
            #expect(mirror.activity == closed.activity)
        }
    }

    @Test
    func mirrorActivityEqualsTheClosedPillWithATimerRunning() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .running)])
        model.nook.timer.start(length: 600)
        defer { model.nook.timer.reset() }
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let closed = model.closedPillInputs(for: profile)
            let mirror = model.mirrorPillInputs(for: profile)
            #expect(closed.activity != nil, "the timer shows on \(profile)")
            #expect(mirror.activity == closed.activity)
        }
    }

    // MARK: - the update ask and the update mark

    @Test
    func theUpdateAskStaysOnTheDisplayInUse() throws {
        let model = makeUpdateModel()
        model.updateFlow.noteDownloaded(version: "1.0.14", install: {})
        #expect(model.updateFlow.isAsking)
        let ask = try #require(model.updateAskActivity)

        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            #expect(model.closedPillInputs(for: profile).activity == ask)
            #expect(model.mirrorPillInputs(for: profile).activity == nil)
            #expect(model.mirrorPillInputs(for: profile).activity?.leadingText != ask.leadingText)
        }
    }

    @Test
    func theUpdateMarkStaysOnTheMirrorsRightSide() {
        let model = makeUpdateModel()
        model.updateFlow.noteDownloaded(version: "1.0.14", install: {})
        model.handleAgentHotkey(.deny)
        #expect(model.updateFlow.closedMark == .ready)

        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            #expect(model.closedPillInputs(for: profile).rightExtra == .notice("Update ready"))
            #expect(model.mirrorPillInputs(for: profile).rightExtra == .notice("Update ready"))
            #expect(model.mirrorPillInputs(for: profile).activity == nil)
        }
    }

    // MARK: - agent bars in a side slot

    @Test
    func mirrorBarsInASideSlotAreNotWaiting() {
        for runs in [true, false] {
            let model = makeModel()
            var sessions = [makeSession(id: "alpha", phase: .waitingForApproval)]
            if runs { sessions.append(makeSession(id: "beta", phase: .running)) }
            model.state = SessionState(sessions: sessions)
            #expect(model.islandClosedMode == .waiting)
            let expected: UnifiedBars.Mode = runs ? .running : .idle

            for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
                // The right side holding the bars.
                model.nook.updateDisplayPreferences(for: profile) { $0.rightSlot = .agents }
                #expect(model.closedPillInputs(for: profile).rightExtra == .bars(.waiting))
                #expect(model.mirrorPillInputs(for: profile).rightExtra == .bars(expected))

                // The left side set to the bars. A left side that shows the
                // bars has no content of its own: the pill draws them from
                // its mode, which the mirror keeps out of the waiting state.
                model.nook.updateDisplayPreferences(for: profile) { $0.leftSlot = .agents }
                let closed = model.closedPillInputs(for: profile)
                let mirror = model.mirrorPillInputs(for: profile)
                #expect(closed.leftSlot == nil)
                #expect(mirror.leftSlot == nil)
                #expect(closed.mode == .waiting)
                #expect(mirror.mode == expected)
            }
        }
    }

    @Test
    func mirrorWithMusicPlayingShowsTheSameMusicAsTheClosedPill() throws {
        let fixture = DemoFixture.showingMusic()
        defer { fixture.remove() }
        let model = makeMusicModel(on: fixture)
        let title = try #require(model.nook.nowPlaying?.title)

        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let closed = model.closedPillInputs(for: profile)
            let mirror = model.mirrorPillInputs(for: profile)
            #expect(closed.activity?.showsArtwork == true)
            #expect(mirror.activity?.showsArtwork == true)
            #expect(mirror.activity == closed.activity)
            #expect(mirror.label == closed.label)
            #expect(!mirror.showsAttentionDot)
        }
        #expect(model.mirrorPillInputs(for: .topBar).label == title)
    }

    @Test
    func mirrorWithMusicAndAWaitingAgentKeepsTheMusicAndGainsTheDot() {
        let fixture = DemoFixture.showingMusic()
        defer { fixture.remove() }
        let model = makeMusicModel(on: fixture)
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .waitingForApproval)])
        #expect(model.islandClosedMode == .waiting)

        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let mirror = model.mirrorPillInputs(for: profile)
            #expect(mirror.activity?.showsArtwork == true)
            #expect(mirror.showsAttentionDot)
            #expect(!mirror.agentsNeedAttention)
        }
    }

    @Test
    func mirrorLabelKeepsTheTrackWhileAnAgentWaits() throws {
        let fixture = DemoFixture.showingMusic()
        defer { fixture.remove() }
        let model = makeMusicModel(on: fixture)
        model.updateAppearancePreferences(for: .topBar) { $0.centerLabel = .sessionName }
        let title = try #require(model.nook.nowPlaying?.title)

        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .running)])
        #expect(model.mirrorPillInputs(for: .topBar).label == title)
        #expect(model.mirrorPillInputs(for: .topBar).label == model.closedPillInputs(for: .topBar).label)

        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .waitingForApproval)])
        #expect(model.islandClosedMode == .waiting)
        #expect(model.mirrorPillInputs(for: .topBar).label == title)
        #expect(model.closedPillInputs(for: .topBar).label != title)
    }

    @Test
    func mirrorLabelNamesTheRunningAgentNotTheWaitingOne() {
        let model = makeModel()
        model.state = SessionState(sessions: [
            makeSession(id: "alpha", phase: .waitingForApproval),
            makeSession(id: "beta", phase: .running),
        ])
        #expect(model.mirrorPillInputs(for: .notch).label == "beta")
        #expect(model.closedPillInputs(for: .notch).label == "alpha")
    }

    @Test
    func mirrorLabelIsNilWhenOnlyAnAgentWaits() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .waitingForApproval)])
        #expect(model.mirrorPillInputs(for: .notch).label == nil)
        #expect(model.closedPillInputs(for: .notch).label == "alpha")
    }

    @Test
    func mirrorLabelEqualsTheIslandsWhenNothingWaits() {
        let model = makeModel()
        model.state = SessionState(sessions: [makeSession(id: "alpha", phase: .running)])
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            #expect(model.mirrorPillInputs(for: profile).label == model.closedPillInputs(for: profile).label)
        }
        #expect(model.mirrorPillInputs(for: .notch).label == "alpha")
    }

    @Test
    func mirrorDrawsWaitingGridTilesAsRestingTiles() {
        let model = makeModel()
        model.state = SessionState(sessions: [
            makeSession(id: "alpha", phase: .waitingForApproval),
            makeSession(id: "beta", phase: .waitingForAnswer),
            makeSession(id: "gamma", phase: .running),
        ])
        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            model.updateAppearancePreferences(for: profile) { $0.rightSlot = .agents }
            model.nook.updateDisplayPreferences(for: profile) { $0.leftSlot = .grid }

            let closed = model.closedPillInputs(for: profile)
            let mirror = model.mirrorPillInputs(for: profile)
            #expect(mirror.showsAttentionDot)

            let slots: [(IslandRightSlotContent?, IslandRightSlotContent?)] = [
                (closed.rightSlot, mirror.rightSlot),
                (gridContent(closed.leftSlot), gridContent(mirror.leftSlot)),
            ]
            for (closedSlot, mirrorSlot) in slots {
                guard case .agents(let closedCells)? = closedSlot,
                      case .agents(let mirrorCells)? = mirrorSlot else {
                    Issue.record("Expected an agents grid for \(profile)")
                    continue
                }
                #expect(closedCells.filter { isWaiting($0) }.count == 2)
                #expect(closedCells.filter { isApprovalColored($0) }.count == 2)
                #expect(mirrorCells.count == closedCells.count)
                #expect(!mirrorCells.contains { isWaiting($0) })
                #expect(!mirrorCells.contains { isApprovalColored($0) })
                let resting = AgentGridCell.session(color: IslandDesignPalette.Neutral.rest, state: .idle)
                #expect(mirrorCells.filter { $0 == resting }.count == 2)
                for (before, after) in zip(closedCells, mirrorCells) where !isWaiting(before) {
                    #expect(before == after)
                }
            }
        }
    }

    // MARK: - helpers

    private func gridContent(_ slot: NookSideSlotContent?) -> IslandRightSlotContent? {
        if case .agentSlot(let content)? = slot { return content }
        return nil
    }

    private func isWaiting(_ cell: AgentGridCell) -> Bool {
        if case .session(_, .waiting) = cell { return true }
        return false
    }

    private func isApprovalColored(_ cell: AgentGridCell) -> Bool {
        if case .session(let color, _) = cell { return color == IslandDesignPalette.Status.waitingForApproval }
        return false
    }

    /// The notch and the top bar get different choices everywhere: a read
    /// of the wrong profile shows up whichever one is active.
    private func makeModel() -> AppModel {
        let model = AppModel(defaults: MemoryDefaults())
        model.updateAppearancePreferences(for: .notch) {
            $0.rightSlot = .count
            $0.centerLabel = .sessionName
        }
        model.updateAppearancePreferences(for: .topBar) {
            $0.rightSlot = .agents
            $0.centerLabel = .off
        }
        model.nook.updateDisplayPreferences(for: .notch) {
            $0.leftSlot = .agents
            $0.rightSlot = nil
        }
        model.nook.updateDisplayPreferences(for: .topBar) {
            $0.leftSlot = .date
            $0.rightSlot = .count
        }
        return model
    }

    /// An app model with agents on and stores of its own, over the fixture's
    /// Nook. The demo's own model has agents switched off.
    private func makeMusicModel(on fixture: DemoFixture) -> AppModel {
        AppModel(agentsDefaults: MemoryDefaults(), defaults: MemoryDefaults(), nookModel: fixture.nook)
    }

    /// A model with the About switch on, as a release has it, and no ring
    /// light to show.
    private func makeUpdateModel() -> AppModel {
        let model = AppModel(agentsDefaults: MemoryDefaults(), defaults: MemoryDefaults())
        model.nook.presentRingLight = { _ in }
        model.updateChecker.installsAutomatically = true
        return model
    }

    private func makeSession(id: String, phase: SessionPhase) -> AgentSession {
        let now = Date(timeIntervalSince1970: 100_000)
        var session = AgentSession(
            id: id,
            title: "Claude · \(id)",
            tool: .claudeCode,
            origin: .live,
            attachmentState: .attached,
            phase: phase,
            summary: "",
            updatedAt: now,
            firstSeenAt: now,
            permissionRequest: phase == .waitingForApproval
                ? PermissionRequest(title: "edit", summary: "edit", affectedPath: "/tmp/x")
                : nil,
            jumpTarget: JumpTarget(
                terminalApp: "Ghostty",
                workspaceName: id,
                paneTitle: "claude ~/\(id)",
                workingDirectory: "/tmp/\(id)",
                terminalSessionID: "ghostty-\(id)"
            ),
            claudeMetadata: ClaudeSessionMetadata(
                transcriptPath: "/tmp/\(id).jsonl",
                currentTool: "Task"
            )
        )
        session.isProcessAlive = true
        session.isHookManaged = true
        return session
    }
}
