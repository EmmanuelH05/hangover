import AppKit
import SwiftUI

/// The arithmetic of a tray scroll bar under the pointer. Every length runs
/// along the bar: across for the row's bar, down for the all-files strip's.
enum NookScrollBarRules {
    /// How thick every tray scroll bar is at rest, and the shortest its
    /// thumb gets. One size for the row under the small and the medium card
    /// and for the bar beside the all-files grid: a tray of a hundred files
    /// still shows a thumb that can be seen and taken.
    static let thickness: CGFloat = 5
    static let minimumThumb: CGFloat = 24

    /// The thumb's length on a track `track` long: the share of the content
    /// in view, never shorter than the minimum and never longer than the
    /// track.
    static func thumbLength(track: CGFloat, visible: CGFloat, content: CGFloat) -> CGFloat {
        guard track > 0, content > 0 else { return 0 }
        return min(track, max(minimumThumb, track * min(1, visible / content)))
    }

    /// Where the thumb starts on a track `track` long, for content that has
    /// scrolled `offset` points of the `reach` it can go. The other way
    /// round from `offset(pointer:grip:track:thumbLength:reach:)`.
    static func thumbStart(track: CGFloat, thumbLength: CGFloat, offset: CGFloat, reach: CGFloat) -> CGFloat {
        let travel = track - thumbLength
        guard travel > 0, reach > 0 else { return 0 }
        return travel * min(1, max(0, offset / reach))
    }

    /// How far into the thumb the pointer holds it, for a press `press`
    /// points along the track. A press on the thumb holds it where it landed,
    /// which keeps the thumb from jumping. A press on the track beside it
    /// holds the thumb by its middle, which brings it under the pointer.
    static func grip(press: CGFloat, thumbStart: CGFloat, thumbLength: CGFloat) -> CGFloat {
        let inside = press - thumbStart
        return inside >= 0 && inside <= thumbLength ? inside : thumbLength / 2
    }

    /// The scroll offset that puts the held thumb under a pointer `pointer`
    /// points along a track `track` long. `reach` is how far the content can
    /// scroll. The thumb stops at the track's ends, and the offset with it.
    static func offset(pointer: CGFloat, grip: CGFloat, track: CGFloat, thumbLength: CGFloat, reach: CGFloat) -> CGFloat {
        let travel = track - thumbLength
        guard travel > 0, reach > 0 else { return 0 }
        let start = min(travel, max(0, pointer - grip))
        return start / travel * reach
    }
}

/// The way from a SwiftUI scroll view to the AppKit one under it. Before
/// macOS 15 SwiftUI moves a scroll view to one of its items and never to a
/// point, and a bar needs the point. The content moves through AppKit
/// anyway: a marker placed in the content finds the scroll view around it,
/// and moving that one's clip view is what a swipe does.
@MainActor
final class NookScrollHandle {
    weak var marker: NSView?

    var scrollView: NSScrollView? { marker?.enclosingScrollView }

    /// Moves the content `offset` points along `axis`, kept inside what the
    /// scroll view can show. False when there is no scroll view to move.
    @discardableResult
    func scroll(to offset: CGFloat, along axis: Axis) -> Bool {
        guard let scroll = scrollView, let document = scroll.documentView else { return false }
        let clip = scroll.contentView
        var origin = clip.bounds.origin
        switch axis {
        case .horizontal:
            origin.x = min(max(0, offset), max(0, document.frame.width - clip.bounds.width))
        case .vertical:
            origin.y = min(max(0, offset), max(0, document.frame.height - clip.bounds.height))
        }
        clip.scroll(to: origin)
        scroll.reflectScrolledClipView(clip)
        return true
    }
}

/// An invisible view that sits in a scroll view's content and reports itself
/// to the handle. A still picture (the render tests) cannot draw an AppKit
/// view, which is why the callers leave it out there.
struct NookScrollMarker: NSViewRepresentable {
    let handle: NookScrollHandle

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        handle.marker = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        handle.marker = view
    }
}

extension View {
    /// Marks this view as the content of a scroll view the handle moves.
    /// The marker is one point in a corner and takes no clicks.
    func nookScrollMarker(_ handle: NookScrollHandle) -> some View {
        background(alignment: .topLeading) {
            NookScrollMarker(handle: handle)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A thin bar that shows where a scroll view is, and moves it. A drag on the
/// thumb scrolls, and a press on the track beside it brings the thumb there.
/// Under the pointer the bar grows a little and its thumb brightens, which
/// says it can be taken.
///
/// The bar takes the pointer in a band wider than it is drawn, since a few
/// points are too few to land on. The band reaches into the room around the
/// bar and takes none in the layout: the bar is still as thick there as
/// `NookScrollBarRules.thickness` says, the same wherever the tray has one.
struct NookScrollBar: View {
    let axis: Axis
    /// The track's length.
    let track: CGFloat
    let thumbLength: CGFloat
    /// The thumb's distance from the start of the track.
    let thumbStart: CGFloat
    /// How far the content can scroll.
    let reach: CGFloat
    let handle: NookScrollHandle

    @State private var isHovering = false
    /// How far into the thumb the pointer holds it, while a drag is on.
    @State private var grip: CGFloat?
    /// True while the button is down on the bar. SwiftUI puts it back by
    /// itself when a drag ends or is taken away, which a plain state never
    /// hears about: holding the thumb still long enough starts the page's
    /// edit mode, and that ends the drag without a word.
    @GestureState private var isHeld = false

    /// How much thicker the bar is under the pointer.
    static let growth: CGFloat = 2
    /// How far past each side of the bar the pointer still takes it.
    static let reachBeside: CGFloat = 4
    static let trackOpacity: Double = 0.08
    static let restOpacity: Double = 0.35
    static let activeOpacity: Double = 0.6

    private var isAcross: Bool { axis == .horizontal }

    var body: some View {
        let isActive = isHovering || isHeld
        let thickness = NookScrollBarRules.thickness
        let drawn = thickness + (isActive ? Self.growth : 0)
        let band = thickness + Self.reachBeside * 2
        ZStack(alignment: isAcross ? .leading : .top) {
            Capsule().fill(Color.white.opacity(Self.trackOpacity))
            Capsule()
                .fill(Color.white.opacity(isActive ? Self.activeOpacity : Self.restOpacity))
                .frame(width: isAcross ? thumbLength : nil, height: isAcross ? nil : thumbLength)
                .offset(x: isAcross ? thumbStart : 0, y: isAcross ? 0 : thumbStart)
        }
        .frame(width: isAcross ? track : drawn, height: isAcross ? drawn : track)
        .frame(width: isAcross ? track : band, height: isAcross ? band : track)
        .contentShape(Rectangle())
        .gesture(drag)
        // The grip belongs to one drag. The next press finds its own.
        .onChange(of: isHeld) { _, held in
            if !held { grip = nil }
        }
        .onHover { hovering in
            withMotion(Motion.hover) { isHovering = hovering }
        }
        .padding(isAcross ? .vertical : .horizontal, -Self.reachBeside)
        .accessibilityHidden(true)
    }

    /// The content follows the pointer for as long as the button is down.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { value in
                let pointer = isAcross ? value.location.x : value.location.y
                let press = isAcross ? value.startLocation.x : value.startLocation.y
                let held = grip
                    ?? NookScrollBarRules.grip(press: press, thumbStart: thumbStart, thumbLength: thumbLength)
                grip = held
                handle.scroll(
                    to: NookScrollBarRules.offset(
                        pointer: pointer, grip: held, track: track, thumbLength: thumbLength, reach: reach
                    ),
                    along: axis
                )
            }
            .onEnded { _ in grip = nil }
    }
}
