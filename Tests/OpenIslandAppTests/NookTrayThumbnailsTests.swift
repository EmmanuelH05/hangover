import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp

/// The tray's file pictures: which files get one, that each is made once,
/// and what a card of them looks like. No test here asks Quick Look: each
/// passes a maker of its own. Set `OPEN_ISLAND_RENDER_SNAPSHOTS=1` to also
/// write the PNGs to `output/render/tray-thumbnails/` under the repo root.
@MainActor @Suite(.serialized, .noNewWindows)
struct NookTrayThumbnailsTests {
    /// Counts the calls a maker gets, from whichever thread it runs on.
    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        func add() { lock.withLock { count += 1 } }
        var total: Int { lock.withLock { count } }
    }

    /// Holds a maker until the test opens it.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            await withCheckedContinuation { continuation in
                let goesNow = lock.withLock {
                    if isOpen { return true }
                    waiting.append(continuation)
                    return false
                }
                if goesNow { continuation.resume() }
            }
        }

        func open() {
            let held = lock.withLock {
                isOpen = true
                let held = waiting
                waiting = []
                return held
            }
            held.forEach { $0.resume() }
        }
    }

    /// A folder of its own for one test, removed when the test ends.
    private struct Scratch {
        let folder: URL

        init() throws {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("NookTrayThumbnails-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        func file(_ name: String) throws -> URL {
            let url = folder.appendingPathComponent(name)
            try Data("x".utf8).write(to: url)
            return url
        }

        func cleanUp() { try? FileManager.default.removeItem(at: folder) }
    }

    /// A drawn stand-in for a video frame: wider than tall, in a color of
    /// its own for each file name, with a circle that shows where the
    /// square cut falls.
    private nonisolated static func samplePicture(for url: URL) -> NSImage? {
        let width = 160
        let height = 90
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        let seed = url.lastPathComponent.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 360 }
        let hue = CGFloat(seed) / 360
        context.setFillColor(CGColor(gray: 0.12, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(NSColor(hue: hue, saturation: 0.6, brightness: 0.8, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        context.setFillColor(NSColor(hue: hue, saturation: 0.25, brightness: 1, alpha: 1).cgColor)
        context.fillEllipse(in: CGRect(x: width / 2 - 22, y: height / 2 - 22, width: 44, height: 44))
        guard let image = context.makeImage() else { return nil }
        return NSImage(cgImage: image, size: CGSize(width: width, height: height))
    }

    // MARK: - Which files get a picture

    @Test(arguments: ["clip.mp4", "take.mov", "mock.png", "photo.HEIC", "loop.gif", "notes.pdf", "demo.mp3"])
    func aFileToLookAtGetsAPicture(name: String) {
        #expect(NookTrayThumbnails.wantsPicture(URL(fileURLWithPath: "/tmp/\(name)")))
    }

    @Test(arguments: ["main.swift", "data.csv", "build.zip", "readme.txt", "notes", "odd.zzzunknown"])
    func aFileToReadKeepsItsIcon(name: String) {
        #expect(!NookTrayThumbnails.wantsPicture(URL(fileURLWithPath: "/tmp/\(name)")))
    }

    // MARK: - Making and remembering

    @Test func aPictureIsMadeOnceAndRemembered() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("clip.mp4")
        let calls = Calls()
        let thumbnails = NookTrayThumbnails { url, _ in
            calls.add()
            return Self.samplePicture(for: url)
        }

        let key = try #require(thumbnails.key(for: url, side: 36))
        #expect(thumbnails.cached(key) == nil, "nothing is made before it is asked for")

        let first = await thumbnails.picture(for: url, side: 36)
        let second = await thumbnails.picture(for: url, side: 36)

        #expect(first != nil)
        #expect(first === second)
        #expect(thumbnails.cached(key) === first)
        #expect(calls.total == 1)
    }

    @Test func twoTilesAskingAtOnceShareOneMaking() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("clip.mp4")
        let calls = Calls()
        let gate = Gate()
        let thumbnails = NookTrayThumbnails { url, _ in
            calls.add()
            await gate.wait()
            return Self.samplePicture(for: url)
        }

        // The maker is held shut until both have asked. Nothing is
        // remembered while it is shut, which means a second asker that did
        // not join the first would call the maker again.
        let one = Task { await thumbnails.picture(for: url, side: 36) }
        let two = Task { await thumbnails.picture(for: url, side: 36) }
        for _ in 0..<200 where calls.total == 0 { await Task.yield() }
        for _ in 0..<50 { await Task.yield() }
        gate.open()
        let pictures = await [one.value, two.value]

        #expect(pictures[0] != nil)
        #expect(pictures[0] === pictures[1])
        #expect(calls.total == 1)
    }

    @Test func eachSizeHasAPictureOfItsOwn() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("clip.mp4")
        let calls = Calls()
        let thumbnails = NookTrayThumbnails { url, _ in
            calls.add()
            return Self.samplePicture(for: url)
        }

        _ = await thumbnails.picture(for: url, side: 36)
        _ = await thumbnails.picture(for: url, side: 40)

        #expect(calls.total == 2)
        #expect(thumbnails.key(for: url, side: 36) != thumbnails.key(for: url, side: 40))
    }

    @Test func aFileWithNoPictureIsAskedAboutTwiceAndThenLeftAlone() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("broken.mp4")
        let calls = Calls()
        let thumbnails = NookTrayThumbnails { _, _ in
            calls.add()
            return nil
        }

        for _ in 0..<5 {
            #expect(await thumbnails.picture(for: url, side: 36) == nil)
        }

        #expect(NookTrayThumbnails.tries == 2)
        #expect(calls.total == 2)
    }

    @Test func aPictureThatFailedOnceIsMadeOnTheNextAsk() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("clip.mp4")
        let calls = Calls()
        let thumbnails = NookTrayThumbnails { url, _ in
            calls.add()
            return calls.total == 1 ? nil : Self.samplePicture(for: url)
        }

        let first = await thumbnails.picture(for: url, side: 36)
        let second = await thumbnails.picture(for: url, side: 36)
        let third = await thumbnails.picture(for: url, side: 36)

        #expect(first == nil)
        #expect(second != nil)
        #expect(third === second)
        #expect(calls.total == 2)
    }

    // MARK: - Which picture a tile draws

    @Test func aTileDrawsThePictureItLoadedForTheFileAsItIsNow() throws {
        let mine = try #require(Self.samplePicture(for: URL(fileURLWithPath: "/tmp/mine.mp4")))
        let other = try #require(Self.samplePicture(for: URL(fileURLWithPath: "/tmp/other.mp4")))
        let loaded = NookTrayFileIcon.Loaded(key: "now", image: mine)

        let drawn = NookTrayFileIcon.picture(loaded: loaded, key: "now") { _ in other }

        #expect(drawn === mine)
    }

    @Test func aPictureLoadedForAnOlderFileIsNotDrawn() throws {
        let stale = try #require(Self.samplePicture(for: URL(fileURLWithPath: "/tmp/stale.mp4")))
        let fresh = try #require(Self.samplePicture(for: URL(fileURLWithPath: "/tmp/fresh.mp4")))
        let loaded = NookTrayFileIcon.Loaded(key: "before", image: stale)

        let remembered = NookTrayFileIcon.picture(loaded: loaded, key: "now") { $0 == "now" ? fresh : nil }
        let nothingYet = NookTrayFileIcon.picture(loaded: loaded, key: "now") { _ in nil }

        #expect(remembered === fresh)
        #expect(nothingYet == nil, "the tile falls back to the Finder icon, never to the old picture")
    }

    @Test func aFileThatGetsNoPictureDrawsNone() throws {
        let image = try #require(Self.samplePicture(for: URL(fileURLWithPath: "/tmp/any.mp4")))
        let loaded = NookTrayFileIcon.Loaded(key: "now", image: image)

        #expect(NookTrayFileIcon.picture(loaded: loaded, key: nil) { _ in image } == nil)
    }

    @Test func aFileWrittenAgainGetsANewPicture() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("clip.mp4")
        let calls = Calls()
        let thumbnails = NookTrayThumbnails { url, _ in
            calls.add()
            return Self.samplePicture(for: url)
        }

        let before = thumbnails.key(for: url, side: 36)
        _ = await thumbnails.picture(for: url, side: 36)
        let later = Date(timeIntervalSinceNow: 120)
        try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: url.path)
        let after = thumbnails.key(for: url, side: 36)
        _ = await thumbnails.picture(for: url, side: 36)

        #expect(before != after)
        #expect(calls.total == 2)
    }

    @Test func aFileToReadNeverReachesTheMaker() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("main.swift")
        let calls = Calls()
        let thumbnails = NookTrayThumbnails { url, _ in
            calls.add()
            return Self.samplePicture(for: url)
        }

        #expect(thumbnails.key(for: url, side: 36) == nil)
        #expect(await thumbnails.picture(for: url, side: 36) == nil)
        #expect(calls.total == 0)
    }

    @Test func offMakesNoPictures() async throws {
        let scratch = try Scratch()
        defer { scratch.cleanUp() }
        let url = try scratch.file("clip.mp4")

        #expect(await NookTrayThumbnails.off().picture(for: url, side: 36) == nil)
    }

    // MARK: - What the cards look like

    /// The tray-overflow sample's mixed files, then a run of videos like a
    /// tray full of recordings: 33 files, clip.mp4 the newest.
    private static func fixture(thumbnails: NookTrayThumbnails) async throws -> NookTraySampleFixture {
        try await NookTraySampleFixture(
            "NookTrayThumbnailsRender",
            newestFirst: NookTraySampleFixture.mixedSample(takes: 24),
            thumbnails: thumbnails
        )
    }

    /// Makes every picture ahead of the drawing, at each tile size. A still
    /// picture runs no tasks, which leaves a tile to draw only what is
    /// already made.
    private static func makeEveryPicture(in store: NookTrayStore) async {
        let sides = [NookTrayTileMetrics.compact, .regular, .roomy].map(\.icon)
        for item in store.items {
            for side in sides {
                _ = await store.thumbnails.picture(for: store.storedURL(for: item), side: side)
            }
        }
    }

    @Test(arguments: [NookWidgetSize.small, .medium, .large])
    func aCardWithPicturesLooksDifferentFromOneWithIcons(size: NookWidgetSize) async throws {
        let withPictures = try await Self.fixture(thumbnails: NookTrayThumbnails { url, _ in Self.samplePicture(for: url) })
        defer { withPictures.cleanUp() }
        let withIcons = try await Self.fixture(thumbnails: .off())
        defer { withIcons.cleanUp() }

        // Two stores never draw the same bytes (each has a folder of its
        // own), which is why each card is compared with itself.
        let before = try render("before-\(size.rawValue)", withPictures.store, size, writes: false)
        await Self.makeEveryPicture(in: withPictures.store)
        let pictures = try render("pictures-\(size.rawValue)", withPictures.store, size, writes: true)

        let iconsBefore = try render("icons-before-\(size.rawValue)", withIcons.store, size, writes: false)
        await Self.makeEveryPicture(in: withIcons.store)
        let iconsAfter = try render("icons-\(size.rawValue)", withIcons.store, size, writes: true)

        #expect(before != pictures, "a made picture takes the icon's place")
        #expect(iconsBefore == iconsAfter, "with no pictures made, the card keeps its Finder icons")
    }

    /// While files are picked for Convert, a file that can be picked wears a
    /// thin ring at part strength and a chosen one a wider ring at full
    /// strength. A picture that fills its tile hides the tint behind a
    /// chosen file, which leaves the ring to tell the two apart. Drawn on
    /// the small card with pictures, on Classic.
    @Test func aChosenFileWearsTheStrongerRingWhilePicking() async throws {
        let fixture = try await Self.fixture(thumbnails: NookTrayThumbnails { url, _ in Self.samplePicture(for: url) })
        defer { fixture.cleanUp() }
        await Self.makeEveryPicture(in: fixture.store)
        let plain = try render("picking-off-small", fixture.store, .small, writes: false)

        fixture.store.beginPickingToConvert()
        try #require(fixture.store.isPickingToConvert)
        let picking = try render("picking-small", fixture.store, .small, writes: true)

        // The first file: its ring is the one a row that clips would cut.
        let first = fixture.store.items[0]
        try #require(fixture.store.canPickToConvert(first))
        fixture.store.toggleSelection(of: first)
        let chosen = try render("picking-chosen-small", fixture.store, .small, writes: true)
        // The medium card too, for a look.
        _ = try render("picking-chosen-medium", fixture.store, .medium, writes: true)

        #expect(plain != picking, "a file that can be picked is outlined")
        #expect(picking != chosen, "a chosen file is told apart from one that can be picked")

        // Where the first tile sits in the picture: 8 around the card, 14 of
        // side padding, and under the header a 52 point picture in the
        // middle of the 65 points above the bar.
        let tileLeft: CGFloat = 8 + 14
        let tileTop: CGFloat = 8 + 12 + NookTrayHeaderLayout.height + 6 + (65 - NookTrayTileMetrics.compact.icon) / 2
        let reach = NookTrayTileRing.reach
        // The chosen ring is paper at full strength in the band just left of
        // the tile and in the band just above it. A row that cut its tiles at
        // its own edge would leave both dark, and the thin ring of a file
        // that can only be picked is too faint to count.
        let leftBand = (x: (tileLeft - reach)..<tileLeft, y: (tileTop + 12)..<(tileTop + 40))
        let topBand = (x: (tileLeft + 10)..<(tileLeft + 42), y: (tileTop - reach)..<tileTop)
        #expect(try Self.brightCount(picking, x: leftBand.x, y: leftBand.y) == 0)
        #expect(try Self.brightCount(chosen, x: leftBand.x, y: leftBand.y) >= 200, "the ring's left side is cut")
        #expect(try Self.brightCount(chosen, x: topBand.x, y: topBand.y) >= 230, "the ring's top is cut")
    }

    /// Settings' picture of the small tray is measured against the island's
    /// own numbers: along a line through the row, each square is as wide as
    /// the small card's tile, the squares sit the tray's gap apart, and as
    /// many show as the real card's rule gives, the "+N" square among them.
    @Test func settingsPictureOfTheSmallTrayHasTheIslandsTilesAndGap() throws {
        let png = try draw("preview-small", NookSampleCard(kind: .tray, size: .small, calendarStyle: .strip), .small, writes: true)
        let levels = try Self.brightnessAlongRow(png, y: 78)
        // The card's own surface, read right of the last square.
        let surface = levels[Int((8 + 313 - 14 - 3) * Self.renderScale)]
        var runs: [(start: Int, length: Int)] = []
        var start: Int?
        for (index, level) in levels.enumerated() {
            let isSquare = level > surface + 0.03
            if isSquare, start == nil { start = index }
            if !isSquare, let began = start {
                // The card's own hairline edge is a pixel wide and no square.
                if index - began > 6 { runs.append((began, index - began)) }
                start = nil
            }
        }
        let side = NookTrayTileMetrics.compact.width * Self.renderScale
        let gap = NookTrayRowLayout.spacing * Self.renderScale
        let slots = NookTrayRowLayout.slots(width: 313 - 28, tileWidth: NookTrayTileMetrics.compact.width)
        try #require(runs.count == slots, "expected \(slots) squares along the row, found \(runs.count)")
        #expect(abs(CGFloat(runs[0].start) - (8 + 14) * Self.renderScale) <= 1)
        for run in runs {
            #expect(abs(CGFloat(run.length) - side) <= 2, "a square is \(run.length) pixels wide, not \(side)")
        }
        for (before, after) in zip(runs, runs.dropFirst()) {
            #expect(abs(CGFloat(after.start - before.start - before.length) - gap) <= 1)
        }
    }

    /// The medium and the large picture draw, for a look.
    @Test(arguments: [NookWidgetSize.medium, .large])
    func settingsPictureOfTheTrayDraws(size: NookWidgetSize) throws {
        let png = try draw(
            "preview-\(size.rawValue)", NookSampleCard(kind: .tray, size: size, calendarStyle: .strip), size, writes: true
        )
        #expect(try Self.brightCount(png, x: 22..<300, y: 30..<80) > 200, "the card drew no files")
    }

    // MARK: - Reading a picture

    /// The pictures are read back from their PNG, whose pixels are the
    /// renderer's: two to a point.
    private static let renderScale = NookTrayRender.scale

    private static func bitmap(_ png: Data) throws -> NSBitmapImageRep {
        try #require(NSBitmapImageRep(data: png), "the picture could not be read")
    }

    /// How many pixels of a block are bright, the block given in points
    /// from the picture's top left.
    private static func brightCount(_ png: Data, x: Range<CGFloat>, y: Range<CGFloat>) throws -> Int {
        try bitmap(png).brightCount(x: x, y: y, scale: renderScale)
    }

    /// The brightness of every pixel along one line, `y` points down.
    private static func brightnessAlongRow(_ png: Data, y: CGFloat) throws -> [CGFloat] {
        let picture = try bitmap(png)
        let row = Int(y * renderScale)
        return (0..<picture.pixelsWide).map { picture.brightness($0, row) }
    }

    // MARK: - Rendering

    private func render(_ name: String, _ store: NookTrayStore, _ size: NookWidgetSize, writes: Bool) throws -> Data {
        try draw(name, NookTrayCard(store: store, takesDrops: false), size, writes: writes)
    }

    private func draw(_ name: String, _ card: some View, _ size: NookWidgetSize, writes: Bool) throws -> Data {
        try NookTrayRender.png(name, card, size, writesTo: writes ? "tray-thumbnails" : nil)
    }
}
