import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp

/// A wheel event that is made and never posted: nothing on the Mac scrolls.
@MainActor
private enum Wheel {
    /// `upDown` and `sideways` in whole lines or in points. Below zero rolls
    /// toward the end of a page or a row.
    static func event(_ units: CGScrollEventUnit = .line, upDown: Int32 = 0, sideways: Int32 = 0) throws -> NSEvent {
        let source = try made(units, upDown: upDown, sideways: sideways)
        return try #require(NSEvent(cgEvent: source), "no wheel event could be made")
    }

    /// A slow roll of a real wheel: less than one line, which only the
    /// finer numbers of the event hold.
    static func slowRoll(lines: Double, points: Int64) throws -> NSEvent {
        let source = try made(.line, upDown: 0, sideways: 0)
        source.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: lines)
        source.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: points)
        return try #require(NSEvent(cgEvent: source), "no wheel event could be made")
    }

    /// A new event is stamped with the keys held on the real keyboard at
    /// that moment, and macOS turns an up and down roll sideways while Shift
    /// is down. Someone typing a capital letter during a run made these
    /// tests fail, which is why every event made here has its keys cleared.
    static func made(_ units: CGScrollEventUnit, upDown: Int32, sideways: Int32) throws -> CGEvent {
        let source = try #require(
            CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: upDown, wheel2: sideways, wheel3: 0),
            "no wheel event could be made"
        )
        source.flags = []
        return source
    }
}

// MARK: - Which wheel is turned

@MainActor
struct IslandSidewaysWheelRuleTests {
    /// With Shift down macOS hands an up and down roll over as a sideways
    /// one, and the island leaves that event as it is. An event made for a
    /// test holds no keys, whatever is held on the real keyboard.
    @Test func aRollWithShiftHeldComesSidewaysAndATestEventHoldsNoKeys() throws {
        let shifted = try Wheel.made(.line, upDown: -3, sideways: 0)
        shifted.flags = .maskShift
        let turnedByShift = try #require(NSEvent(cgEvent: shifted))
        #expect(turnedByShift.scrollingDeltaY == 0)
        #expect(turnedByShift.scrollingDeltaX != 0)
        #expect(!IslandSidewaysWheel.isPlainUpDown(turnedByShift))

        let plain = try Wheel.event(upDown: -3)
        #expect(plain.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty)
        #expect(plain.scrollingDeltaX == 0)
        #expect(plain.scrollingDeltaY != 0)
        #expect(IslandSidewaysWheel.isPlainUpDown(plain))
    }

    @Test func aPlainWheelRollingUpOrDownIsTurned() {
        #expect(IslandSidewaysWheel.isPlainUpDown(phase: [], momentumPhase: [], deltaX: 0, deltaY: -3))
        #expect(IslandSidewaysWheel.isPlainUpDown(phase: [], momentumPhase: [], deltaX: 0, deltaY: 0.1))
        #expect(IslandSidewaysWheel.isPlainUpDown(phase: [], momentumPhase: [], deltaX: 1, deltaY: 4))
    }

    /// A trackpad and a Magic Mouse scroll sideways themselves, and a swipe
    /// up on them still closes the island.
    @Test func fingersOnATrackpadAreLeftAlone() {
        for phase in [NSEvent.Phase.began, .changed, .ended, .mayBegin] {
            #expect(!IslandSidewaysWheel.isPlainUpDown(phase: phase, momentumPhase: [], deltaX: 0, deltaY: -3))
        }
        #expect(!IslandSidewaysWheel.isPlainUpDown(phase: [], momentumPhase: .changed, deltaX: 0, deltaY: -3))
    }

    /// With Shift held the Mac has already turned the wheel.
    @Test func aWheelThatAlreadyGoesSidewaysIsLeftAlone() {
        #expect(!IslandSidewaysWheel.isPlainUpDown(phase: [], momentumPhase: [], deltaX: -3, deltaY: 0))
        #expect(!IslandSidewaysWheel.isPlainUpDown(phase: [], momentumPhase: [], deltaX: 4, deltaY: 1))
        #expect(!IslandSidewaysWheel.isPlainUpDown(phase: [], momentumPhase: [], deltaX: 0, deltaY: 0))
    }

    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func theTurnedEventCarriesTheSameTravelSideways(units: CGScrollEventUnit) throws {
        for amount in [Int32(-3), 5] {
            let event = try Wheel.event(units, upDown: amount)
            #expect(IslandSidewaysWheel.isPlainUpDown(event))
            let turned = try #require(IslandSidewaysWheel.turned(event))

            #expect(turned.scrollingDeltaX == event.scrollingDeltaY, "\(amount) in \(units)")
            #expect(turned.scrollingDeltaY == 0)
            #expect(turned.hasPreciseScrollingDeltas == event.hasPreciseScrollingDeltas)
            #expect(event.scrollingDeltaX == 0, "the event that came in is not changed")
            #expect(!IslandSidewaysWheel.isPlainUpDown(turned), "a turned event is never turned again")
        }
    }

    /// A wheel turned slowly sends less than a whole line at a time.
    @Test func aSlowRollKeepsItsSmallTravel() throws {
        let event = try Wheel.slowRoll(lines: -0.3, points: -2)
        try #require(abs(event.scrollingDeltaY + 0.3) < 0.01, "the event was not made as a slow roll")
        #expect(IslandSidewaysWheel.isPlainUpDown(event))

        let turned = try #require(IslandSidewaysWheel.turned(event))
        #expect(abs(turned.scrollingDeltaX - event.scrollingDeltaY) < 0.001)
        #expect(turned.scrollingDeltaY == 0)
        #expect(turned.cgEvent?.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == -2)
        #expect(turned.cgEvent?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 0)
        #expect(!turned.hasPreciseScrollingDeltas)
    }

    /// The keys held and the pointer's place go with the turned event.
    @Test func theTurnedEventKeepsWhereAndWhen() throws {
        let event = try Wheel.event(upDown: -3)
        let turned = try #require(IslandSidewaysWheel.turned(event))
        #expect(turned.cgEvent?.location == event.cgEvent?.location)
        #expect(turned.cgEvent?.flags == event.cgEvent?.flags)
        #expect(turned.cgEvent?.timestamp == event.cgEvent?.timestamp)
        #expect(turned.phase.isEmpty && turned.momentumPhase.isEmpty)
    }

    /// The island's window offers every scroll event to the row before
    /// AppKit sends it on, and the swipe asks the same question of a wheel.
    @Test func theIslandsWindowOffersItsScrollEventsToTheRow() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/OpenIslandApp/OverlayPanelController.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(source.contains("if event.type == .scrollWheel, notchController?.panelScrolledSidewaysRow(event) == true {"))
        #expect(source.contains("isPlainWheel: sample.phase == .none && !sample.isMomentum"))
    }

    @Test func theRectsTellARowFromAList() {
        let view = CGRect(x: 0, y: 0, width: 300, height: 60)
        let row = CGRect(x: 0, y: 0, width: 900, height: 60)
        let list = CGRect(x: 0, y: 0, width: 300, height: 600)
        let both = CGRect(x: 0, y: 0, width: 900, height: 600)

        #expect(IslandScrollContent.isSidewaysOnly(visible: view, document: row))
        #expect(!IslandScrollContent.isSidewaysOnly(visible: view, document: list))
        #expect(!IslandScrollContent.isSidewaysOnly(visible: view, document: both))
        #expect(!IslandScrollContent.isSidewaysOnly(visible: view, document: view), "everything fits")
    }

    @Test func aRowTravelsOnlyTowardWhatItHides() {
        let row = CGRect(x: 0, y: 0, width: 900, height: 60)
        let atStart = CGRect(x: 0, y: 0, width: 300, height: 60)
        let inTheMiddle = CGRect(x: 300, y: 0, width: 300, height: 60)
        let atEnd = CGRect(x: 600, y: 0, width: 300, height: 60)

        #expect(IslandScrollContent.canTravelSideways(.towardEnd, visible: atStart, document: row))
        #expect(!IslandScrollContent.canTravelSideways(.towardStart, visible: atStart, document: row))
        #expect(IslandScrollContent.canTravelSideways(.towardEnd, visible: inTheMiddle, document: row))
        #expect(IslandScrollContent.canTravelSideways(.towardStart, visible: inTheMiddle, document: row))
        #expect(!IslandScrollContent.canTravelSideways(.towardEnd, visible: atEnd, document: row))
        #expect(IslandScrollContent.canTravelSideways(.towardStart, visible: atEnd, document: row))
    }
}

// MARK: - Which row takes it

@MainActor
struct IslandSidewaysRowTests {
    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// A scroll view 300 by 100 on a document of the given size, with a
    /// small view inside the document to stand under the pointer.
    private static func scrollView(document size: CGSize, at origin: CGPoint = .zero) -> (NSScrollView, NSView) {
        let scrollView = NSScrollView(frame: NSRect(origin: origin, size: CGSize(width: 300, height: 100)))
        let document = FlippedView(frame: NSRect(origin: .zero, size: size))
        scrollView.documentView = document
        let inner = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
        document.addSubview(inner)
        return (scrollView, inner)
    }

    private static let row = CGSize(width: 900, height: 100)
    private static let list = CGSize(width: 300, height: 700)

    @Test func aRowUnderThePointerIsFound() {
        let (scrollView, inner) = Self.scrollView(document: Self.row)
        #expect(IslandScrollContent.sidewaysRow(from: inner) === scrollView)
        #expect(IslandScrollContent.sidewaysRow(from: scrollView) === scrollView)
    }

    @Test func aListKeepsTheWheel() {
        let (_, inner) = Self.scrollView(document: Self.list)
        #expect(IslandScrollContent.sidewaysRow(from: inner) == nil)
    }

    @Test func nothingToScrollIsNoRow() {
        let (_, inner) = Self.scrollView(document: CGSize(width: 300, height: 100))
        #expect(IslandScrollContent.sidewaysRow(from: inner) == nil)
        #expect(IslandScrollContent.sidewaysRow(from: nil) == nil)
        #expect(IslandScrollContent.sidewaysRow(from: NSView()) == nil)
        #expect(IslandScrollContent.sidewaysRow(from: NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))) == nil)
    }

    /// A row inside a page that scrolls: the wheel is the page's.
    @Test func aRowInAPageThatScrollsLeavesTheWheelToThePage() {
        let (page, pageInner) = Self.scrollView(document: Self.list)
        let (row, rowInner) = Self.scrollView(document: Self.row)
        pageInner.superview?.addSubview(row)
        #expect(IslandScrollContent.sidewaysRow(from: rowInner) == nil)

        // The same row in a page with nothing more to show takes it.
        page.documentView?.setFrameSize(CGSize(width: 300, height: 100))
        #expect(IslandScrollContent.sidewaysRow(from: rowInner) === row)
    }

    /// A hosting view may answer a hit test with itself: the row is then
    /// looked for under the pointer inside it.
    @Test func aRowInsideTheViewThatWasHitIsFoundUnderThePointer() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let (row, _) = Self.scrollView(document: Self.row, at: CGPoint(x: 100, y: 200))
        container.addSubview(row)

        #expect(IslandScrollContent.sidewaysRow(from: container, windowPoint: NSPoint(x: 150, y: 250)) === row)
        #expect(IslandScrollContent.sidewaysRow(from: container, windowPoint: NSPoint(x: 20, y: 20)) == nil)
        #expect(IslandScrollContent.sidewaysRow(from: container) == nil, "without the pointer nothing is looked for")
    }

    /// A page scrolled down hides the row that sits lower in it. The row's
    /// own frame still reaches under the pointer, outside the page, and
    /// must not be found there.
    @Test func aRowScrolledOutOfItsPageIsUnderNothing() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 800))
        let (page, pageInner) = Self.scrollView(document: Self.list, at: CGPoint(x: 100, y: 600))
        container.addSubview(page)
        let (row, _) = Self.scrollView(document: Self.row, at: CGPoint(x: 0, y: 400))
        pageInner.superview?.addSubview(row)

        // The page shows its first 100 points. The row starts 400 down,
        // which puts its frame 300 below the page's top edge.
        let underTheHiddenRow = NSPoint(x: 150, y: 250)
        #expect(row.convert(row.bounds, to: nil).contains(underTheHiddenRow), "the point is not under the row's frame")
        #expect(IslandScrollContent.shownRect(of: row).isEmpty, "the row is not hidden")
        #expect(!IslandScrollContent.shownRect(of: page).isEmpty, "the page itself is in sight")
        #expect(IslandScrollContent.sidewaysRow(from: container, windowPoint: underTheHiddenRow) == nil)
        #expect(!IslandScrollContent.takesScroll(
            from: container, windowPoint: underTheHiddenRow, travel: .towardEnd, isPlainWheel: true
        ))
    }

    /// The same for a list: one scrolled out of its page does not hold a
    /// swipe that passes over where its frame would be.
    @Test func aListScrolledOutOfItsPageIsUnderNothing() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 800))
        // A page that is as wide as it is tall, with nothing more to show
        // up or down but a list far to its right.
        let (page, pageInner) = Self.scrollView(document: CGSize(width: 1200, height: 100), at: CGPoint(x: 100, y: 600))
        container.addSubview(page)
        let (list, _) = Self.scrollView(document: Self.list, at: CGPoint(x: 600, y: 0))
        pageInner.superview?.addSubview(list)

        let underTheHiddenList = NSPoint(x: 750, y: 650)
        #expect(list.convert(list.bounds, to: nil).contains(underTheHiddenList), "the point is not under the list's frame")
        #expect(IslandScrollContent.shownRect(of: list).isEmpty, "the list is not hidden")
        #expect(!IslandScrollContent.isScrollable(from: container, windowPoint: underTheHiddenList, travel: .towardEnd))
    }

    /// The swipe's question, with swipes on: a wheel that can still move the
    /// row is the row's, and one that would push it past its end is not.
    @Test func aPlainWheelOverARowBelongsToTheRowWhileItCanTravel() {
        let (row, inner) = Self.scrollView(document: Self.row)
        #expect(IslandScrollContent.takesScroll(from: inner, travel: .towardEnd, isPlainWheel: true))
        #expect(!IslandScrollContent.takesScroll(from: inner, travel: .towardStart, isPlainWheel: true), "the row is at its start")

        row.contentView.scroll(to: NSPoint(x: 600, y: 0))
        row.reflectScrolledClipView(row.contentView)
        #expect(!IslandScrollContent.takesScroll(from: inner, travel: .towardEnd, isPlainWheel: true), "the row is at its end")
        #expect(IslandScrollContent.takesScroll(from: inner, travel: .towardStart, isPlainWheel: true))
    }

    /// Fingers going up over the row are a swipe, as they were.
    @Test func fingersOverARowDoNotBelongToIt() {
        let (_, inner) = Self.scrollView(document: Self.row)
        #expect(!IslandScrollContent.takesScroll(from: inner, travel: .towardEnd, isPlainWheel: false))
        #expect(!IslandScrollContent.takesScroll(from: inner, travel: .towardStart, isPlainWheel: false))
    }

    @Test func aListAnswersAsItDidForEitherKindOfScroll() {
        let (_, inner) = Self.scrollView(document: Self.list)
        for plain in [true, false] {
            #expect(IslandScrollContent.takesScroll(from: inner, travel: .towardEnd, isPlainWheel: plain))
            #expect(!IslandScrollContent.takesScroll(from: inner, travel: .towardStart, isPlainWheel: plain))
        }
    }
}

// MARK: - The tray's own row

/// The live tray card in a window that is never put on the screen, which
/// gives the hit test and the scroll view what they need. A wheel mouse
/// rolls up and down over the file row and the row moves.
@MainActor @Suite(.serialized, .noNewWindows)
struct IslandSidewaysWheelTrayTests {
    private static let fileCount = 60
    private static let cardSize = CGSize(width: 313, height: NookTrayCard.height(for: .small))

    /// A tray of recordings that scrolls, with no pictures unless a test
    /// brings a maker of its own.
    private static func fixture(thumbnails: NookTrayThumbnails = .off()) async throws -> NookTraySampleFixture {
        try await NookTraySampleFixture(
            "IslandSidewaysWheel",
            newestFirst: NookTraySampleFixture.recordings(fileCount),
            overflow: .scroll,
            thumbnails: thumbnails
        )
    }

    private typealias Hosted = HostedScrollView

    private static func card(_ store: NookTrayStore) -> some View {
        NookTrayCard(store: store, takesDrops: false)
            .environment(\.nookWidgetSize, .small)
            .frame(width: cardSize.width, height: cardSize.height)
            .background(V6Palette.ink)
            .environment(\.colorScheme, .dark)
    }

    private nonisolated static func picture() -> NSImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: 144, height: 93, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 144, height: 93))
        return context.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: 72, height: 46.5)) }
    }

    /// The reason for the turn: left as it comes, a wheel that rolls up and
    /// down does nothing to a row that scrolls sideways.
    @Test func leftAsItComesAnUpDownWheelDoesNotMoveTheRow() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let hosted = try Hosted(Self.card(fixture.store), size: Self.cardSize)
        defer { hosted.close() }

        let hit = hosted.host.superview.flatMap { hosted.host.hitTest($0.convert(hosted.pointer, from: nil)) }
        try #require(hit != nil, "nothing is under the pointer")
        hit?.scrollWheel(with: try Wheel.event(upDown: -3))
        Hosted.settle(hosted.host, seconds: 0.4)
        #expect(hosted.scroll.contentView.bounds.origin.x == 0)

        hit?.scrollWheel(with: try Wheel.event(sideways: -3))
        Hosted.settle(hosted.host, seconds: 0.4)
        #expect(hosted.scroll.contentView.bounds.origin.x > 0, "the row itself scrolls sideways")
    }

    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func aWheelRollingDownMovesTheRowTowardItsEndAndUpBringsItBack(units: CGScrollEventUnit) async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let hosted = try Hosted(Self.card(fixture.store), size: Self.cardSize)
        defer { hosted.close() }
        let step: Int32 = units == .line ? 3 : 60

        #expect(hosted.send(try Wheel.event(units, upDown: -step)))
        let moved = hosted.scroll.contentView.bounds.origin.x
        #expect(moved > 0, "rolling down did not move the row")

        #expect(hosted.send(try Wheel.event(units, upDown: -step)))
        let further = hosted.scroll.contentView.bounds.origin.x
        #expect(further > moved, "rolling on did not move the row further")

        #expect(hosted.send(try Wheel.event(units, upDown: step)))
        #expect(hosted.scroll.contentView.bounds.origin.x < further, "rolling up did not bring the row back")
    }

    /// The report came with the file pictures on the tiles.
    @Test func theRowMovesWithPicturesOnItsTiles() async throws {
        let fixture = try await Self.fixture(thumbnails: NookTrayThumbnails { _, _ in Self.picture() })
        defer { fixture.cleanUp() }
        let hosted = try Hosted(Self.card(fixture.store), size: Self.cardSize)
        defer { hosted.close() }
        // Time for the first tiles to get their pictures.
        try await Task.sleep(for: .milliseconds(150))
        Hosted.settle(hosted.host, seconds: 0.3)
        let first = fixture.store.items[0]
        let key = try #require(fixture.store.thumbnails.key(for: fixture.store.storedURL(for: first), side: NookTrayTileMetrics.compact.icon))
        try #require(fixture.store.thumbnails.cached(key) != nil, "the first tile has no picture yet")

        #expect(hosted.send(try Wheel.event(upDown: -3)))
        #expect(hosted.scroll.contentView.bounds.origin.x > 0)
    }

    /// A wheel already going sideways (Shift held) reaches the row as it is.
    @Test func aSidewaysWheelIsNotTurned() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let hosted = try Hosted(Self.card(fixture.store), size: Self.cardSize)
        defer { hosted.close() }

        #expect(!hosted.send(try Wheel.event(sideways: -3)))
        #expect(hosted.scroll.contentView.bounds.origin.x > 0)
    }

    /// Every file in the strip above the cards scrolls up and down, which a
    /// wheel does by itself.
    @Test func theAllFilesGridKeepsTheWheel() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        let size = CGSize(width: 640, height: NookTrayAllFilesLayout.height)
        let hosted = try Hosted(
            NookTrayAllFilesStrip(tray: fixture.store)
                .frame(width: size.width, height: size.height)
                .background(V6Palette.ink)
                .environment(\.colorScheme, .dark),
            size: size
        )
        defer { hosted.close() }

        #expect(!hosted.send(try Wheel.event(upDown: -3)), "the grid is not a sideways row")
        #expect(hosted.scroll.contentView.bounds.origin.y > 0, "the grid scrolls down by itself")
        #expect(hosted.scroll.contentView.bounds.origin.x == 0)
    }
}

/// What the wheel tests ask of the hosted view.
private extension HostedScrollView {
    /// The middle of the scroll view, in the window.
    @MainActor
    var pointer: NSPoint {
        scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
    }

    /// What the panel does with a scroll event: the view under the
    /// pointer is found the way the island finds it, and a plain wheel
    /// over a sideways row goes to the row.
    @MainActor
    func send(_ event: NSEvent) -> Bool {
        let hit = host.superview.flatMap { host.hitTest($0.convert(pointer, from: nil)) }
        let turned = IslandSidewaysWheel.scrollRow(under: hit, windowPoint: pointer, with: event)
        if !turned { (hit ?? host).scrollWheel(with: event) }
        Self.settle(host, seconds: 0.4)
        return turned
    }
}
