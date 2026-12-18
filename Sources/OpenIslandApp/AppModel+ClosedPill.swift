import SwiftUI

/// Everything a closed pill draws, worked out for one kind of display.
struct IslandClosedPillInputs {
    var mode: UnifiedBars.Mode
    var label: String?
    var rightSlot: IslandRightSlotContent?
    var activity: NookClosedActivity?
    var agentsNeedAttention: Bool
    var agentStatusTint: Color?
    var leftSlot: NookSideSlotContent?
    var rightExtra: NookSideSlotContent?
    var showsAttentionDot: Bool
}

extension V6ClosedPill {
    /// The pill for one display, drawn from what the model says a display
    /// of its kind shows. Only a display without a notch has room for the
    /// label, and only a notch has a cutout to wrap.
    init(
        inputs: IslandClosedPillInputs,
        layout: V6ClosedLayout,
        height: CGFloat,
        notchWidth: CGFloat,
        drawsBackground: Bool,
        isLive: Bool
    ) {
        self.init(
            mode: inputs.mode,
            label: layout == .external ? inputs.label : nil,
            rightSlot: inputs.rightSlot,
            layout: layout,
            height: height,
            physicalNotchWidth: layout == .macbook ? notchWidth : 0,
            minWidth: 70,
            activity: inputs.activity,
            agentsNeedAttention: inputs.agentsNeedAttention,
            agentStatusTint: inputs.agentStatusTint,
            leftSlot: inputs.leftSlot,
            rightExtra: inputs.rightExtra,
            drawsBackground: drawsBackground,
            isLive: isLive,
            attentionDot: inputs.showsAttentionDot ? IslandDesignPalette.Status.waitingForApproval : nil
        )
    }
}

extension AppModel {
    /// What the closed pill shows on a display of this kind. The island's
    /// own pill reads it for the kind of display the island is on.
    func closedPillInputs(for profile: IslandAppearanceDisplayProfile) -> IslandClosedPillInputs {
        IslandClosedPillInputs(
            mode: islandClosedPillMode,
            label: islandClosedLabelWithNook(for: profile),
            rightSlot: islandClosedRightSlotContent(for: profile),
            activity: nookClosedActivity(for: profile),
            agentsNeedAttention: islandClosedMode == .waiting,
            agentStatusTint: nookAgentStatusTint(for: profile),
            leftSlot: nookLeftSlotContent(for: profile),
            rightExtra: nookRightSlotContent(for: profile),
            showsAttentionDot: false
        )
    }

    /// What the small pill on a display the island is not on shows. It
    /// never shows the waiting state or the update ask; a single dot says
    /// that an agent waits, and the display in use holds the ask.
    func mirrorPillInputs(for profile: IslandAppearanceDisplayProfile) -> IslandClosedPillInputs {
        var inputs = closedPillInputs(for: profile)
        inputs.activity = nookClosedActivity(for: profile, includesAsk: false)
        inputs.label = islandClosedLabelWithNook(for: profile, includesAsk: false, ignoresWaiting: true)
        inputs.rightSlot = inputs.rightSlot.map(Self.restingWaitingTiles)
        inputs.leftSlot = inputs.leftSlot.map(Self.restingWaitingTiles)
        inputs.rightExtra = inputs.rightExtra.map(Self.restingWaitingTiles)
        guard islandClosedMode == .waiting else { return inputs }

        let running = surfacedSessions.contains { $0.phase == .running }
        inputs.mode = running ? .running : .idle
        inputs.agentsNeedAttention = false
        // Agent bars in a side slot would still draw the waiting state.
        if case .bars(.waiting)? = inputs.leftSlot { inputs.leftSlot = .bars(inputs.mode) }
        if case .bars(.waiting)? = inputs.rightExtra { inputs.rightExtra = .bars(inputs.mode) }
        inputs.agentStatusTint = running && nook.displayPreferences(for: profile).showsAgentDotOnArt
            ? IslandDesignPalette.Status.running
            : nil
        inputs.showsAttentionDot = true
        return inputs
    }

    /// On a mirror pill the one dot is the only approval color (M25): a
    /// waiting agent's tile in an agents grid is drawn as a resting tile.
    private static func restingWaitingTiles(_ content: IslandRightSlotContent) -> IslandRightSlotContent {
        guard case .agents(let cells) = content else { return content }
        return .agents(cells.map { cell in
            guard case .session(_, .waiting) = cell else { return cell }
            return .tile(.idle)
        })
    }

    private static func restingWaitingTiles(_ content: NookSideSlotContent) -> NookSideSlotContent {
        guard case .agentSlot(let slot) = content else { return content }
        return .agentSlot(restingWaitingTiles(slot))
    }
}
