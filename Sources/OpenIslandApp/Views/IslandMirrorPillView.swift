import AppKit
import SwiftUI

/// What the small pill needs to know about one display. A plain value,
/// which lets a test describe a screen without owning one.
struct IslandMirrorScreen: Equatable, Sendable {
    let screenID: String
    /// The screen's frame, in global coordinates.
    let frame: CGRect
    let hasNotch: Bool
    /// `NSScreen.notchSize`. The hit rect needs the height as well as the width.
    let notchSize: CGSize
    /// `NSScreen.islandClosedHeight`.
    let closedHeight: CGFloat

    var profile: IslandAppearanceDisplayProfile { hasNotch ? .notch : .topBar }

    init(screenID: String, frame: CGRect, hasNotch: Bool, notchSize: CGSize, closedHeight: CGFloat) {
        self.screenID = screenID
        self.frame = frame
        self.hasNotch = hasNotch
        self.notchSize = notchSize
        self.closedHeight = closedHeight
    }

    @MainActor
    init(screen: NSScreen) {
        self.init(
            screenID: OverlayDisplayResolver.screenID(for: screen),
            frame: screen.frame,
            hasNotch: screen.safeAreaInsets.top > 0,
            notchSize: screen.notchSize,
            closedHeight: screen.islandClosedHeight
        )
    }
}

/// The closed pill a display shows while the island is on another one. It
/// draws that display's own closed content and nothing else: no glow, no
/// hover scale, no tap and no drop target. The island's own pointer
/// monitors do the pointing.
struct IslandMirrorPillView: View {
    var model: AppModel
    var screen: IslandMirrorScreen

    var body: some View {
        V6ClosedPill(
            inputs: model.mirrorPillInputs(for: screen.profile),
            layout: screen.hasNotch ? .macbook : .external,
            height: screen.closedHeight,
            notchWidth: screen.notchSize.width,
            drawsBackground: true,
            isLive: true
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
        .environment(\.hangoverAccent, model.accentTint)
        .allowsHitTesting(false)
    }
}
