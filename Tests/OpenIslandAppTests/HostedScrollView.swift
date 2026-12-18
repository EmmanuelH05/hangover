import AppKit
import SwiftUI
import Testing

/// A view in a panel that is built and never ordered onto the screen, which
/// is what lays a scroll view's content out at its real size. The tests that
/// move a live scroll view share it, and each adds what it reads in an
/// extension of its own.
struct HostedScrollView {
    let panel: NSPanel
    let host: NSView
    let scroll: NSScrollView

    @MainActor
    init(_ view: some View, size: CGSize) throws {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        panel = NSPanel(
            contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        self.host = host
        Self.settle(host)
        scroll = try #require(Self.scrollView(in: host), "no scroll view was built")
    }

    /// Lays the view out and turns the run loop for a while, which is the
    /// time SwiftUI needs to take a change in.
    @MainActor
    static func settle(_ host: NSView, seconds: TimeInterval = 0.15) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    /// SwiftUI's scroll view on macOS is an `NSScrollView`.
    @MainActor
    static func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for subview in view.subviews {
            if let found = scrollView(in: subview) { return found }
        }
        return nil
    }

    @MainActor
    func close() {
        panel.contentView = nil
    }
}
