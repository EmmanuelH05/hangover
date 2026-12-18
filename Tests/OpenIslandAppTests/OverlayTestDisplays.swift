import AppKit
@testable import OpenIslandApp

/// Made-up displays behind the coordinator's test seams: A, B and C side by
/// side, each 1000 by 800 and none with a notch. A test moves the clock,
/// the connected displays and the pointer by setting them here.
@MainActor
final class OverlayTestDisplays {
    nonisolated static let frames: [String: CGRect] = [
        "A": CGRect(x: 0, y: 0, width: 1000, height: 800),
        "B": CGRect(x: 1000, y: 0, width: 1000, height: 800),
        "C": CGRect(x: 2000, y: 0, width: 1000, height: 800),
    ]

    var now: TimeInterval = 100
    var ids = ["A", "B"]
    var pointer = OverlayTestDisplays.inside("A")
    /// The coordinator holds its model weakly. This holds it for as long as
    /// the coordinator's seams hold this object, which is the whole test: a
    /// test that drops the model would run without one.
    var model: AppModel?

    /// A point on the display, away from its pill.
    nonisolated static func inside(_ id: String) -> NSPoint {
        let frame = frames[id]!
        return NSPoint(x: frame.midX + 300, y: frame.midY)
    }

    /// A point on the pill the display would show, top center.
    nonisolated static func onPill(_ id: String) -> NSPoint {
        let frame = frames[id]!
        return NSPoint(x: frame.midX, y: frame.maxY - 5)
    }

    /// A model whose coordinator sees these displays and none of the Mac's
    /// own. The display choice is left for the test to set, after any seam
    /// of its own.
    func makeModel() -> AppModel {
        let model = AppModel(defaults: MemoryDefaults())
        self.model = model
        let overlay = model.overlay
        overlay.uptime = { self.now }
        overlay.connectedScreenIDs = { self.ids }
        overlay.screenFrame = { Self.frames[$0] }
        overlay.pointerLocationProvider = { self.pointer }
        overlay.mirrorScreens = { ids in
            ids.map {
                IslandMirrorScreen(
                    screenID: $0,
                    frame: Self.frames[$0] ?? .zero,
                    hasNotch: false,
                    notchSize: CGSize(width: 190, height: 38),
                    closedHeight: 24
                )
            }
        }
        return model
    }
}
