import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp

/// The arithmetic of a bar under the pointer: where a press holds the thumb,
/// and where the content goes for a pointer along the track.
@Suite struct NookScrollBarRulesTests {
    /// Numbers for the arithmetic alone: a track 285 long with a 12 point
    /// thumb over content that scrolls 7,917 points. The live bar's thumb
    /// is never shorter than `NookScrollBarRules.minimumThumb`.
    private static let track: CGFloat = 285
    private static let thumb: CGFloat = 12
    private static let reach: CGFloat = 7_917

    private static func offset(pointer: CGFloat, grip: CGFloat) -> CGFloat {
        NookScrollBarRules.offset(pointer: pointer, grip: grip, track: track, thumbLength: thumb, reach: reach)
    }

    @Test func aPressOnTheThumbHoldsItWhereItLanded() {
        #expect(NookScrollBarRules.grip(press: 103, thumbStart: 100, thumbLength: 12) == 3)
        #expect(NookScrollBarRules.grip(press: 100, thumbStart: 100, thumbLength: 12) == 0)
        #expect(NookScrollBarRules.grip(press: 112, thumbStart: 100, thumbLength: 12) == 12)
    }

    @Test func aPressBesideTheThumbHoldsItByItsMiddle() {
        #expect(NookScrollBarRules.grip(press: 99, thumbStart: 100, thumbLength: 12) == 6)
        #expect(NookScrollBarRules.grip(press: 200, thumbStart: 100, thumbLength: 12) == 6)
    }

    /// A press on the thumb moves nothing: the content stays where the
    /// thumb already said it was.
    @Test(arguments: [0, 1_000, 3_958.5, 7_917] as [CGFloat])
    func aPressOnTheThumbDoesNotMoveTheContent(at scrolled: CGFloat) {
        let start = (Self.track - Self.thumb) * scrolled / Self.reach
        for into in [0, 4, 12] as [CGFloat] {
            let grip = NookScrollBarRules.grip(press: start + into, thumbStart: start, thumbLength: Self.thumb)
            #expect(abs(Self.offset(pointer: start + into, grip: grip) - scrolled) < 0.001)
        }
    }

    @Test func thePointerCarriesTheContentFromOneEndToTheOther() {
        #expect(Self.offset(pointer: 6, grip: 6) == 0)
        #expect(abs(Self.offset(pointer: Self.track / 2, grip: 6) - Self.reach / 2) < 0.001)
        #expect(abs(Self.offset(pointer: Self.track - 6, grip: 6) - Self.reach) < 0.001)
    }

    @Test func theThumbStopsAtTheEndsOfTheTrack() {
        #expect(Self.offset(pointer: -80, grip: 6) == 0)
        #expect(Self.offset(pointer: 0, grip: 6) == 0)
        #expect(abs(Self.offset(pointer: Self.track, grip: 6) - Self.reach) < 0.001)
        #expect(abs(Self.offset(pointer: 900, grip: 6) - Self.reach) < 0.001)
    }

    /// Content that fits has nowhere to go, and a thumb as long as its
    /// track has no room to move.
    @Test func nothingMovesWhenThereIsNowhereToGo() {
        #expect(NookScrollBarRules.offset(pointer: 100, grip: 6, track: 285, thumbLength: 12, reach: 0) == 0)
        #expect(NookScrollBarRules.offset(pointer: 100, grip: 6, track: 285, thumbLength: 285, reach: 500) == 0)
    }

    /// The thumb is the share of the content in view, never too short to
    /// see or take and never longer than its track.
    @Test func theThumbIsTheShareInViewWithAFloor() {
        // A tray of a hundred files: the share alone would be 10 points.
        #expect(NookScrollBarRules.thumbLength(track: 285, visible: 299, content: 8_216) == NookScrollBarRules.minimumThumb)
        // A dozen files: the share itself.
        #expect(abs(NookScrollBarRules.thumbLength(track: 285, visible: 299, content: 598) - 142.5) < 0.001)
        // Everything in view, and a track shorter than the floor.
        #expect(NookScrollBarRules.thumbLength(track: 285, visible: 299, content: 200) == 285)
        #expect(NookScrollBarRules.thumbLength(track: 10, visible: 10, content: 9_000) == 10)
        #expect(NookScrollBarRules.thumbLength(track: 0, visible: 10, content: 100) == 0)
        #expect(NookScrollBarRules.thumbLength(track: 285, visible: 299, content: 0) == 0)
    }

    /// The tray has two bars, the one under the small and the medium card's
    /// row and the one beside the all-files grid. They are one size: as
    /// thick as each other, with the same shortest thumb, both bigger than
    /// the 3 point bar and the 12 point thumb the tray began with.
    @Test func everyTrayBarIsOneSize() throws {
        #expect(NookTrayAllFilesLayout.scrollBarWidth == NookScrollBarRules.thickness)
        #expect(NookScrollBarRules.thickness == 5)
        #expect(NookScrollBarRules.minimumThumb == 24)

        let layout = NookTrayAllFilesLayout.self
        let content = layout.contentHeight(forFileCount: 2_000, columns: 8)
        let thumb = try #require(layout.thumb(contentHeight: content, viewHeight: layout.bodyHeight, offset: 0))
        #expect(thumb.height == NookScrollBarRules.minimumThumb)
    }

    /// A handle whose marker was never placed has no scroll view to move.
    @MainActor @Test func aHandleWithNoScrollViewMovesNothing() {
        let handle = NookScrollHandle()
        #expect(handle.scrollView == nil)
        #expect(!handle.scroll(to: 100, along: .horizontal))
        #expect(!handle.scroll(to: 100, along: .vertical))
    }
}

/// The bar under the tray's sideways row follows the row. The live card is
/// hosted in a view that never goes on screen, scrolled the way a swipe
/// scrolls it, and drawn at two places where the row shows the same tiles:
/// every file is an mp4 and both places are whole tiles in, which leaves the
/// bar as the only thing that can differ.
@MainActor @Suite(.serialized, .noNewWindows)
struct NookTrayScrollBarTests {
    private static let fileCount = 146
    private static let cardSize = CGSize(width: 313, height: NookTrayCard.height(for: .small))
    /// One compact tile and the gap after it.
    private static let pitch = NookTrayTileMetrics.compact.width + NookTrayRowLayout.spacing

    /// A tray of recordings that scrolls.
    private static func fixture() async throws -> NookTraySampleFixture {
        try await NookTraySampleFixture(
            "NookTrayScrollBar",
            newestFirst: NookTraySampleFixture.recordings(fileCount),
            overflow: .scroll
        )
    }

    @Test func theThumbMovesWithTheRow() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        #expect(fixture.store.items.count == Self.fileCount)

        let host = NSHostingView(
            rootView: NookTrayCard(store: fixture.store, takesDrops: false)
                .environment(\.nookWidgetSize, .small)
                .frame(width: Self.cardSize.width, height: Self.cardSize.height)
                .padding(8)
                .background(V6Palette.ink)
                .environment(\.colorScheme, .dark)
        )
        host.frame = CGRect(x: 0, y: 0, width: Self.cardSize.width + 16, height: Self.cardSize.height + 16)
        Self.settle(host)
        let row = try #require(Hosted.scrollView(in: host), "the row has no scroll view")

        let near = try Self.picture(of: host, scrolledTo: NSPoint(x: Self.pitch * 20, y: 0), row)
        let far = try Self.picture(of: host, scrolledTo: NSPoint(x: Self.pitch * 100, y: 0), row)
        #expect(Self.brightPixelCount(near) > 200, "the card drew no tiles")

        let changed = Self.changedRows(near, far)
        try #require(!changed.isEmpty, "the bar did not move between 20 and 100 tiles in")
        let band = changed.max()! - changed.min()! + 1
        let barBand = (NookScrollBarRules.thickness + 1) * Self.scale(near)
        #expect(CGFloat(band) <= barBand, "more than the bar changed: rows \(changed.min()!) to \(changed.max()!)")

        let line = Self.busiestRow(changed, near, far)
        let nearCenter = try #require(Self.thumbCenter(near, row: line))
        let farCenter = try #require(Self.thumbCenter(far, row: line))
        #expect(farCenter > nearCenter + 20, "the thumb should sit further right 100 tiles in (\(nearCenter) then \(farCenter))")
    }

    /// The strip's bar has a column of its own beside the grid, which is
    /// the only part of the picture read here.
    @Test func theAllFilesThumbMovesWithTheGrid() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let layout = NookTrayAllFilesLayout.self
        let width: CGFloat = 640

        let host = NSHostingView(
            rootView: NookTrayAllFilesStrip(tray: fixture.store)
                .frame(width: width, height: layout.height)
                .background(V6Palette.ink)
                .environment(\.colorScheme, .dark)
        )
        host.frame = CGRect(x: 0, y: 0, width: width, height: layout.height)
        Self.settle(host)
        let grid = try #require(Hosted.scrollView(in: host), "the strip has no scroll view")

        let top = try Self.picture(of: host, scrolledTo: .zero, grid)
        let lower = try Self.picture(of: host, scrolledTo: NSPoint(x: 0, y: 800), grid)

        let barTop = layout.verticalPadding + layout.headerHeight + layout.headerGap
        let column = width - layout.horizontalPadding - layout.scrollBarWidth / 2
        let topCenter = try #require(Self.thumbMiddle(top, column: column, from: barTop, height: layout.bodyHeight))
        let lowerCenter = try #require(Self.thumbMiddle(lower, column: column, from: barTop, height: layout.bodyHeight))
        #expect(lowerCenter > topCenter + 20, "the thumb should sit lower 800 points down (\(topCenter) then \(lowerCenter))")
    }

    // MARK: - The bar moves what it shows

    private typealias Hosted = HostedScrollView

    /// The live card's row carries the marker, the marker leads to the row's
    /// own scroll view, and what the bar asks for moves it: half way for a
    /// press half way along, the end for the end, and never past either.
    @Test func whatTheBarAsksForMovesTheRow() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let hosted = try Hosted(
            NookTrayCard(store: fixture.store, takesDrops: false)
                .environment(\.nookWidgetSize, .small)
                .frame(width: Self.cardSize.width, height: Self.cardSize.height)
                .background(V6Palette.ink)
                .environment(\.colorScheme, .dark),
            size: Self.cardSize
        )
        defer { hosted.close() }
        let handle = try hosted.handle()
        #expect(handle.scrollView === hosted.scroll)
        let end = hosted.reach.width
        try #require(end > 1_000, "the row has nowhere to go")
        #expect(hosted.origin.x == 0)

        // The bar is as wide as the card inside its padding, and its thumb
        // is held by the middle for a press on the track.
        let track = Self.cardSize.width - 28
        let thumb = NookScrollBarRules.minimumThumb
        func ask(pointer: CGFloat) -> Bool {
            handle.scroll(
                to: NookScrollBarRules.offset(pointer: pointer, grip: thumb / 2, track: track, thumbLength: thumb, reach: end),
                along: .horizontal
            )
        }
        #expect(ask(pointer: track / 2))
        #expect(abs(hosted.origin.x - end / 2) < 0.5, "a press half way along lands half way (\(hosted.origin.x) of \(end))")
        #expect(ask(pointer: track))
        #expect(abs(hosted.origin.x - end) < 0.5, "the end of the bar is the end of the row")
        #expect(ask(pointer: -60))
        #expect(hosted.origin.x == 0, "a drag past the bar's start stops at the row's start")

        #expect(handle.scroll(to: end + 900, along: .horizontal))
        #expect(abs(hosted.origin.x - end) < 0.5, "the row never goes past its last file")
        #expect(handle.scroll(to: -900, along: .horizontal))
        #expect(hosted.origin.x == 0, "or before its first")
    }

    /// The same for the strip, whose bar runs down beside the grid.
    @Test func whatTheAllFilesBarAsksForMovesTheGrid() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let layout = NookTrayAllFilesLayout.self
        let size = CGSize(width: 640, height: layout.height)
        let hosted = try Hosted(
            NookTrayAllFilesStrip(tray: fixture.store)
                .frame(width: size.width, height: size.height)
                .background(V6Palette.ink)
                .environment(\.colorScheme, .dark),
            size: size
        )
        defer { hosted.close() }
        let handle = try hosted.handle()
        #expect(handle.scrollView === hosted.scroll)
        let end = hosted.reach.height
        try #require(end > 500, "the grid has nowhere to go")

        #expect(handle.scroll(to: end, along: .vertical))
        #expect(abs(hosted.origin.y - end) < 0.5, "the bar's bottom is the last row (\(hosted.origin.y) of \(end))")
        #expect(handle.scroll(to: end + 900, along: .vertical))
        #expect(abs(hosted.origin.y - end) < 0.5, "the grid never goes past its last row")
        #expect(handle.scroll(to: -900, along: .vertical))
        #expect(hosted.origin.y == 0, "or above its first")
        #expect(hosted.origin.x == 0, "a bar that runs down moves nothing across")
    }

    /// The ring of a chosen file reaches past its tile, and the live row's
    /// scroll view is that much bigger than the row, which leaves the first
    /// file's ring whole. Drawn from the live card on Classic: the band just
    /// left of the first tile is dark until the file is chosen, and paper
    /// after. A scroll view that began at the tile's edge would cut it.
    @Test func theFirstFilesRingIsWholeInTheLiveRow() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let hosted = try Hosted(
            NookTrayCard(store: fixture.store, takesDrops: false)
                .environment(\.nookWidgetSize, .small)
                .environment(\.hangoverAccent, .standard)
                .frame(width: Self.cardSize.width, height: Self.cardSize.height)
                .background(V6Palette.ink)
                .environment(\.colorScheme, .dark),
            size: Self.cardSize
        )
        defer { hosted.close() }

        // The card's side padding puts the first tile's left edge 14 points
        // in. The rows are well inside the tile's height.
        let tileLeft: CGFloat = 14
        let reach = NookTrayTileRing.reach
        func ringBand(_ picture: NSBitmapImageRep) -> Int {
            picture.brightCount(x: (tileLeft - reach)..<tileLeft, y: 52..<74, scale: Self.scale(picture))
        }

        let plain = try hosted.picture()
        #expect(ringBand(plain) == 0)

        fixture.store.toggleSelection(of: fixture.store.items[0])
        let chosen = try hosted.picture()
        let scale = Self.scale(chosen)
        let whole = Int(reach * scale) * Int(22 * scale)
        #expect(ringBand(chosen) >= whole * 9 / 10, "the first file's ring is cut on its left (\(ringBand(chosen)) of \(whole) pixels)")
    }

    /// No test can press a real mouse button: a drag made here never reaches
    /// SwiftUI's gesture in a window that is not on the screen. The tests
    /// above prove the two ends, the arithmetic and the handle. This pins
    /// the lines that join them: the bar's drag asks the handle, and each
    /// scroll view's content carries the marker of the handle its bar holds.
    @Test func theBarsDragIsJoinedToTheScrollView() throws {
        let tray = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/OpenIslandApp/Nook/Widgets/Tray", isDirectory: true)
        let bar = try String(contentsOf: tray.appendingPathComponent("NookTrayScrollBar.swift"), encoding: .utf8)
        #expect(bar.contains(".gesture(drag)"))
        #expect(bar.contains("DragGesture(minimumDistance: 0)"))
        #expect(bar.contains("handle.scroll("))
        #expect(bar.contains("to: NookScrollBarRules.offset("))

        let card = try String(contentsOf: tray.appendingPathComponent("NookTrayCard.swift"), encoding: .utf8)
        #expect(card.contains("ScrollView(.horizontal, showsIndicators: false) { tiles.nookScrollMarker(handle) }"))
        #expect(card.contains("reach: travel,\n            handle: handle\n        )"))

        let strip = try String(contentsOf: tray.appendingPathComponent("NookTrayAllFilesStrip.swift"), encoding: .utf8)
        #expect(strip.contains("tiles(columns: columns, tile: tile).nookScrollMarker(handle)"))
        #expect(strip.contains("reach: reach,\n            handle: handle\n        )"))
    }

    // MARK: - Helpers

    private static func settle(_ host: NSView) {
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    /// Scrolls the clip view the way a swipe does, then draws the host.
    private static func picture(of host: NSView, scrolledTo point: NSPoint, _ scroll: NSScrollView) throws -> NSBitmapImageRep {
        scroll.contentView.scroll(to: point)
        scroll.reflectScrolledClipView(scroll.contentView)
        settle(host)
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        return picture
    }

    private static func scale(_ picture: NSBitmapImageRep) -> CGFloat {
        CGFloat(picture.pixelsWide) / picture.size.width
    }

    /// How many pixels of the whole picture are bright.
    private static func brightPixelCount(_ picture: NSBitmapImageRep) -> Int {
        picture.brightCount(x: 0..<CGFloat(picture.pixelsWide), y: 0..<CGFloat(picture.pixelsHigh), scale: 1)
    }

    private static func changedRows(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> [Int] {
        (0..<a.pixelsHigh).filter { y in
            (0..<a.pixelsWide).contains { x in abs(a.brightness(x, y) - b.brightness(x, y)) > 0.02 }
        }
    }

    private static func busiestRow(_ rows: [Int], _ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Int {
        rows.max { first, second in
            changedCount(a, b, first) < changedCount(a, b, second)
        }!
    }

    private static func changedCount(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, _ y: Int) -> Int {
        (0..<a.pixelsWide).filter { x in abs(a.brightness(x, y) - b.brightness(x, y)) > 0.02 }.count
    }

    /// The middle of the brightest run down one column, in points from the
    /// top of the run's range.
    private static func thumbMiddle(_ picture: NSBitmapImageRep, column: CGFloat, from top: CGFloat, height: CGFloat) -> CGFloat? {
        let s = scale(picture)
        let x = Int(column * s)
        let rows = Int(top * s)..<Int((top + height) * s)
        let levels = rows.map { picture.brightness(x, $0) }
        guard let low = levels.min(), let high = levels.max(), high - low > 0.05 else { return nil }
        let cut = (low + high) / 2
        let thumb = levels.indices.filter { levels[$0] > cut }
        guard !thumb.isEmpty else { return nil }
        return CGFloat(thumb.reduce(0, +)) / CGFloat(thumb.count) / s
    }

    /// The middle of the brightest run on the bar's row, in pixels.
    private static func thumbCenter(_ picture: NSBitmapImageRep, row y: Int) -> CGFloat? {
        let levels = (0..<picture.pixelsWide).map { picture.brightness($0, y) }
        guard let low = levels.min(), let high = levels.max(), high - low > 0.05 else { return nil }
        let cut = (low + high) / 2
        let thumb = levels.indices.filter { levels[$0] > cut }
        guard !thumb.isEmpty else { return nil }
        return CGFloat(thumb.reduce(0, +)) / CGFloat(thumb.count)
    }
}

/// What the scroll bar tests ask of the hosted view.
private extension HostedScrollView {
    /// The view as it draws now, after time to take a change in.
    @MainActor
    func picture() throws -> NSBitmapImageRep {
        Self.settle(host, seconds: 0.3)
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        return picture
    }

    /// Where the content has scrolled to.
    @MainActor
    var origin: NSPoint { scroll.contentView.bounds.origin }

    /// The furthest the content goes, across and down.
    @MainActor
    var reach: NSSize {
        let document = scroll.documentView?.frame.size ?? .zero
        let clip = scroll.contentView.bounds.size
        return NSSize(width: max(0, document.width - clip.width), height: max(0, document.height - clip.height))
    }

    /// A new handle on the marker the view itself placed in its scroll
    /// view's content. The bar's own handle is private to the view and
    /// rests on the same marker, which is what leads to the scroll view.
    @MainActor
    func handle() throws -> NookScrollHandle {
        let handle = NookScrollHandle()
        let marker = try #require(Self.marker(in: scroll.documentView), "the content carries no marker")
        handle.marker = marker
        return handle
    }

    /// SwiftUI hosts the marker in a view named after it.
    @MainActor
    static func marker(in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if String(describing: type(of: view)).contains("NookScrollMarker") { return view }
        for subview in view.subviews {
            if let found = marker(in: subview) { return found }
        }
        return nil
    }
}
