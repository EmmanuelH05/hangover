import AppKit
import SwiftUI

/// The windows that hold the small pills on the displays the island is not
/// on. One panel per display, each ignoring the mouse always.
@MainActor
final class IslandMirrorPanelController {
    /// Test seam for the screen. Off, a panel is built and framed but never
    /// ordered onto the screen.
    var putsPanelsOnScreen = true

    private var panels: [String: NSPanel] = [:]
    private var screensByID: [String: IslandMirrorScreen] = [:]
    private var order: [String] = []

    var screenIDs: [String] { order }

    func sync(model: AppModel, screens: [IslandMirrorScreen]) {
        let wanted = Set(screens.map(\.screenID))
        for id in order where !wanted.contains(id) {
            remove(id)
        }

        var newOrder: [String] = []
        for screen in screens where !newOrder.contains(screen.screenID) {
            newOrder.append(screen.screenID)
            let frame = Self.windowFrame(for: screen)
            if let panel = panels[screen.screenID] {
                if screensByID[screen.screenID] != screen {
                    panel.contentView = NSHostingView(rootView: IslandMirrorPillView(model: model, screen: screen))
                }
                panel.setFrame(frame, display: false)
            } else {
                let panel = makePanel(model: model, screen: screen, frame: frame)
                panels[screen.screenID] = panel
            }
            screensByID[screen.screenID] = screen
            if putsPanelsOnScreen {
                panels[screen.screenID]?.orderFrontRegardless()
            }
        }
        order = newOrder
    }

    func removeAll() {
        for id in order { remove(id) }
        order = []
    }

    /// The display whose pill holds the point, if any.
    func screenID(at point: NSPoint) -> String? {
        for id in order {
            guard let screen = screensByID[id] else { continue }
            if OverlayPanelController.rectContainsIncludingEdges(Self.pillRect(for: screen), point: point) {
                return id
            }
        }
        return nil
    }

    /// The hover area of the pill: the same one the island has on that kind
    /// of display. The notch rect is worked out as the island does it.
    nonisolated static func pillRect(for screen: IslandMirrorScreen) -> NSRect {
        let notchRect = NSRect(
            x: screen.frame.midX - screen.notchSize.width / 2,
            y: screen.frame.maxY - screen.notchSize.height,
            width: screen.notchSize.width,
            height: screen.notchSize.height
        )
        let closedWidth = OverlayPanelController.closedPanelWidth(
            notchWidth: screen.notchSize.width,
            isNotchedDisplay: screen.hasNotch,
            notchStatus: .closed
        )
        return OverlayPanelController.closedSurfaceRect(notchRect: notchRect, closedWidth: closedWidth)
    }

    /// 760 wide (never wider than the screen), the closed height plus 24
    /// tall, centered, with its top on the screen's top.
    nonisolated static func windowFrame(for screen: IslandMirrorScreen) -> NSRect {
        let width = min(760, screen.frame.width)
        let height = screen.closedHeight + 24
        return NSRect(
            x: screen.frame.midX - width / 2,
            y: screen.frame.maxY - height,
            width: width,
            height: height
        )
    }

    private func remove(_ id: String) {
        if let panel = panels.removeValue(forKey: id) {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        screensByID[id] = nil
    }

    private func makePanel(model: AppModel, screen: IslandMirrorScreen, frame: NSRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = IslandPanelLevel.standard
        panel.sharingType = .readOnly
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces, .ignoresCycle, .stationary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: IslandMirrorPillView(model: model, screen: screen))
        return panel
    }
}
