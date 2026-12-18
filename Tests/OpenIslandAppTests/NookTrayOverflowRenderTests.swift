import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp

/// Draws the tray card with 145 files in both overflow modes, the O2 sample
/// of the design: newest first, clip.mp4 to demo.mp3, then take 1.mp4 up to
/// take 136.mp4. Set `OPEN_ISLAND_RENDER_SNAPSHOTS=1` to also write the PNGs
/// to `output/render/tray-overflow/` under the repo root for a visual check.
///
/// `ImageRenderer` cannot draw AppKit-backed views, which is why the card is
/// drawn with its drop target off.
@MainActor @Suite(.serialized, .noNewWindows)
struct NookTrayOverflowRenderTests {
    private static func fixture() async throws -> NookTraySampleFixture {
        try await NookTraySampleFixture(
            "NookTrayOverflowRender",
            newestFirst: NookTraySampleFixture.mixedSample(takes: 136)
        )
    }

    @Test func theSampleHasTheDesignsOrder() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }
        #expect(fixture.store.items.count == 145)
        #expect(fixture.store.items.first?.originalName == "clip.mp4")
        #expect(fixture.store.items.last?.originalName == "take 136.mp4")
    }

    @Test(arguments: [NookWidgetSize.small, .medium])
    func scrollAndCountLookDifferent(size: NookWidgetSize) async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }

        fixture.store.overflow = .scroll
        let scroll = try render("scroll-\(size.rawValue)", fixture.store, size)
        fixture.store.overflow = .count
        let count = try render("fill-\(size.rawValue)", fixture.store, size)

        #expect(!scroll.isEmpty)
        #expect(!count.isEmpty)
        #expect(scroll != count, "Scroll and Count them should not draw the same row at \(size.rawValue)")
    }

    @Test func theLargeCardShowsItsOutlineWhileEveryFileIsOpen() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }

        let closed = try render("large-more", fixture.store, .large)
        fixture.store.showAllFiles()
        #expect(fixture.store.isShowingAllFiles)
        let open = try render("large-more-open", fixture.store, .large)

        #expect(!open.isEmpty)
        #expect(closed != open, "the +N tile should be outlined while every file is open")
    }

    @Test func theLargeGridIsTheSameInBothModes() async throws {
        let fixture = try await Self.fixture()
        defer { fixture.cleanUp() }

        fixture.store.overflow = .scroll
        let scroll = try render("large-scroll-mode", fixture.store, .large)
        fixture.store.overflow = .count
        let count = try render("large-count-mode", fixture.store, .large)

        #expect(scroll == count)
    }

    // MARK: - Rendering

    /// Only the pictures the design is compared with are written out.
    private func render(_ name: String, _ store: NookTrayStore, _ size: NookWidgetSize) throws -> Data {
        let wanted = ["scroll-small", "scroll-medium", "fill-small", "fill-medium", "large-more-open"]
        return try NookTrayRender.png(
            name,
            NookTrayCard(store: store, takesDrops: false),
            size,
            writesTo: wanted.contains(name) ? "tray-overflow" : nil
        )
    }
}
