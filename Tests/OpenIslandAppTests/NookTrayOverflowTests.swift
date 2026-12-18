import Foundation
import Testing
@testable import OpenIslandApp

/// The tray's overflow choice, the row arithmetic and the all-files state,
/// on a folder and settings of their own held in a temp folder and memory.
@MainActor
private struct OverflowFixture {
    let store: NookTrayStore
    let folder: URL
    let incoming: URL
    let defaults: UserDefaults

    init(defaults: UserDefaults = MemoryDefaults()) throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NookTrayOverflowTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        incoming = FileManager.default.temporaryDirectory
            .appendingPathComponent("NookTrayOverflowIncoming-\(UUID().uuidString)", isDirectory: true)
        self.defaults = defaults
        store = Self.makeStore(folder: folder, defaults: defaults)
    }

    static func makeStore(folder: URL, defaults: UserDefaults) -> NookTrayStore {
        NookTrayStore(
            folder: folder,
            clipboard: NookClipboardMonitor(pasteboard: NookFakePasteboard(), defaults: defaults),
            defaults: defaults
        )
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: incoming)
    }

    /// Puts a file in the tray under `name` and waits for the copy.
    @discardableResult
    func add(named name: String, contents: URL? = nil) async throws -> NookTrayItem {
        let source = incoming.appendingPathComponent("incoming-\(UUID().uuidString)").appendingPathComponent(name)
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let contents {
            try FileManager.default.copyItem(at: contents, to: source)
        } else {
            try Data("hello".utf8).write(to: source)
        }
        await store.add(fileAt: source)?.value
        return try #require(store.items.first { $0.originalName == name })
    }
}

@MainActor @Suite(.serialized, .noNewWindows) struct NookTrayOverflowTests {
    // MARK: The choice

    @Test func scrollIsTheDefault() throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        #expect(fixture.store.overflow == .scroll)
    }

    @Test func theChoicePersistsInTheDefaultsItWasGiven() throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        fixture.store.overflow = .count
        let second = OverflowFixture.makeStore(folder: fixture.folder, defaults: fixture.defaults)
        #expect(second.overflow == .count)
    }

    @Test func anUnknownStoredValueReadsScroll() throws {
        let defaults = MemoryDefaults()
        defaults.set("sideways", forKey: NookTrayStore.overflowKey)
        let fixture = try OverflowFixture(defaults: defaults)
        defer { fixture.cleanUp() }
        #expect(fixture.store.overflow == .scroll)
    }

    // MARK: The row math

    /// The widths are the cards' own: 285 inside a small card 313 wide, and
    /// 612 inside a medium one on the widest island.
    @Test func smallAtCompactFitsFiveSlotsAndShowsFour() {
        let slots = NookTrayRowLayout.slots(width: 285, tileWidth: NookTrayTileMetrics.compact.width)
        #expect(slots == 5)
        #expect(NookTrayRowLayout.shown(count: 145, slots: slots) == 4)
    }

    @Test func mediumAtRegularFitsElevenSlotsAndShowsTen() {
        let slots = NookTrayRowLayout.slots(width: 612, tileWidth: NookTrayTileMetrics.regular.width)
        #expect(slots == 11)
        #expect(NookTrayRowLayout.shown(count: 145, slots: slots) == 10)
    }

    /// The numbers the tray is drawn with. The small card's picture is its
    /// whole slot, the gap between two tiles is the same on every card, and
    /// a slot with a name is never narrower than its picture.
    @Test func theTilesSitCloseTogether() {
        #expect(NookTrayRowLayout.spacing == 4)
        #expect(NookTrayTileMetrics.compact.width == NookTrayTileMetrics.compact.icon)
        #expect(NookTrayTileMetrics.compact.nameSize == nil)
        for metrics in [NookTrayTileMetrics.regular, .roomy] {
            #expect(metrics.width >= metrics.icon)
            #expect(metrics.nameSize != nil)
        }
    }

    /// The large card and the strip spread their columns across the width,
    /// and each tile is as wide as its column, in whole points. A name gets
    /// the whole column that way, and a tile is never narrower than the slot
    /// the column count was worked out from.
    @Test func aTileInAGridIsAsWideAsItsColumn() {
        // Six columns and five gaps of 4 in 388: 368 over 6.
        #expect(abs(NookTrayRowLayout.columnWidth(width: 388, columns: 6) - 61.3333) < 0.001)
        #expect(NookTrayRowLayout.columnWidth(width: 100, columns: 1) == 100)
        #expect(NookTrayRowLayout.columnWidth(width: 100, columns: 0) == 100)
        #expect(NookTrayRowLayout.columnWidth(width: 0, columns: 4) == 0)

        let roomy = NookTrayTileMetrics.roomy
        #expect(roomy.widened(to: 71.25).width == 71)
        #expect(roomy.widened(to: 12).width == roomy.width)
        let wide = roomy.widened(to: 80)
        #expect(wide.icon == roomy.icon)
        #expect(wide.nameSize == roomy.nameSize)
        #expect(wide.gap == roomy.gap)

        // Eight columns on the widest island's strip, six on the default one.
        let strip = NookTrayAllFilesLayout.self
        #expect(strip.tileMetrics(forWidth: 612, columns: 8).width == 71)
        #expect(strip.tileMetrics(forWidth: 420, columns: 6).width == 64)
    }

    /// The small card is 120 tall with 12 of padding above and below, a 14
    /// point header and 6 under it, which leaves 76 for the row. The picture,
    /// the gap to the bar and the bar fit in that with room to spare on both
    /// sides of the picture.
    @Test func theSmallCardsPictureFitsUnderTheHeaderWithTheBar() {
        let room = NookTrayCard.height(for: .small) - 24 - NookTrayHeaderLayout.height - 6
        let used = NookTrayTileMetrics.compact.icon + NookTrayRowLayout.scrollBarGap + NookScrollBarRules.thickness
        #expect(room == 76)
        #expect(used <= room)
        #expect(room - used <= 16, "the picture should fill the row, not float in it")
    }

    @Test func aRowThatFitsShowsEveryFile() {
        #expect(NookTrayRowLayout.shown(count: 4, slots: 6) == 4)
        #expect(NookTrayRowLayout.shown(count: 6, slots: 6) == 6)
    }

    @Test func slotsAreNeverBelowOne() {
        #expect(NookTrayRowLayout.slots(width: 0, tileWidth: 40) == 1)
        #expect(NookTrayRowLayout.slots(width: 10, tileWidth: 400) == 1)
        #expect(NookTrayRowLayout.shown(count: 5, slots: 1) == 0)
    }

    // MARK: All files

    @Test func showAllFilesNeedsFiles() throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        fixture.store.showAllFiles()
        #expect(!fixture.store.isShowingAllFiles)
    }

    @Test func showAllFilesAndHideAllFilesToggleTheState() async throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        try await fixture.add(named: "a.txt")
        fixture.store.showAllFiles()
        #expect(fixture.store.isShowingAllFiles)
        fixture.store.hideAllFiles()
        #expect(!fixture.store.isShowingAllFiles)
    }

    @Test func openingTheConvertStripClosesAllFiles() async throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.add(named: "a.txt")
        fixture.store.showAllFiles()
        fixture.store.convertSourceItem = item
        #expect(!fixture.store.isShowingAllFiles)
        #expect(fixture.store.convertSourceItem == item)
    }

    @Test func openingTheGIFOptionsClosesAllFiles() async throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        let files = try NookConvertFixtures()
        defer { files.cleanUp() }
        let item = try await fixture.add(named: "clip.mov", contents: try files.movie(seconds: 1))
        fixture.store.showAllFiles()
        #expect(fixture.store.isShowingAllFiles)
        #expect(fixture.store.convert(item, action: .makeGIF) == nil)
        #expect(fixture.store.gifSourceItem == item)
        #expect(!fixture.store.isShowingAllFiles)
    }

    @Test func showAllFilesClosesAnOpenConvertStrip() async throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.add(named: "a.txt")
        fixture.store.convertSourceItem = item
        fixture.store.showAllFiles()
        #expect(fixture.store.convertSourceItem == nil)
        #expect(fixture.store.isShowingAllFiles)
    }

    @Test func showAllFilesClosesAnOpenGIFStrip() async throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        let files = try NookConvertFixtures()
        defer { files.cleanUp() }
        let item = try await fixture.add(named: "clip.mov", contents: try files.movie(seconds: 1))
        _ = fixture.store.convert(item, action: .makeGIF)
        #expect(fixture.store.gifSourceItem == item)
        fixture.store.showAllFiles()
        #expect(fixture.store.gifSourceItem == nil)
        #expect(fixture.store.isShowingAllFiles)
    }

    @Test func clearingTheTrayClosesAllFiles() async throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        try await fixture.add(named: "a.txt")
        fixture.store.showAllFiles()
        fixture.store.clear()
        #expect(fixture.store.items.isEmpty)
        #expect(!fixture.store.isShowingAllFiles)
    }

    @Test func removingTheLastFileClosesAllFiles() async throws {
        let fixture = try OverflowFixture()
        defer { fixture.cleanUp() }
        let item = try await fixture.add(named: "a.txt")
        fixture.store.showAllFiles()
        fixture.store.remove(item)
        #expect(!fixture.store.isShowingAllFiles)
    }
}
