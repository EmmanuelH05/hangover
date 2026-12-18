import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp

/// Where the round buttons sit in the opened island's header. Near the top
/// of a band as tall as the notch, they had 6 points over them and 12 under,
/// and read as cut by the top of the screen. They sit lower now, with as
/// much room over them as under them, down to the Nook page's first card.
@MainActor
struct IslandOpenedHeaderTests {
    // MARK: The rule

    @Test func besideA32PointNotchTheButtonsHaveNinePointsEachWay() {
        let room = IslandOpenedHeaderRules.room(headerHeight: 32)
        #expect(room.above == 9)
        #expect(room.below == 9)
    }

    /// A short menu bar leaves less room, and still the same over as under.
    @Test func underA24PointMenuBarTheButtonsHaveFivePointsEachWay() {
        let room = IslandOpenedHeaderRules.room(headerHeight: 24)
        #expect(room.above == 5)
        #expect(room.below == 5)
    }

    /// The gap in the rule is the one the Nook page really keeps.
    @Test func theGapIsTheNookPagesOwn() {
        #expect(IslandOpenedHeaderRules.pageTopGap == NookPanelView.verticalPadding)
        #expect(IslandOpenedHeaderRules.drop == NookPanelView.verticalPadding / 2)
    }

    // MARK: The placement, drawn

    /// The placement the island's header rows use, drawn around a white
    /// button in bands as tall as a menu bar and as two notches. The button
    /// lands where the rule says: as far under the top as the rule's room.
    @Test(arguments: [24, 32, 37] as [CGFloat])
    func thePlacementPutsAButtonWhereTheRuleSays(band: CGFloat) throws {
        let top = try Self.topOfTheButton(in: band) {
            Self.button.islandOpenedHeaderPlacement(bandHeight: band)
        }
        #expect(abs(top - IslandOpenedHeaderRules.room(headerHeight: band).above) <= 0.5, "the button's top is \(top) points down")
    }

    /// The row beside a notch sits in a GeometryReader, which puts what it
    /// holds at its top. The placement brings the row to the same place
    /// there.
    @Test(arguments: [24, 32, 37] as [CGFloat])
    func thePlacementDoesTheSameInsideAGeometryReader(band: CGFloat) throws {
        let top = try Self.topOfTheButton(in: band) {
            GeometryReader { geometry in
                Self.button.islandOpenedHeaderPlacement(bandHeight: geometry.size.height)
            }
            .frame(height: band)
        }
        #expect(abs(top - IslandOpenedHeaderRules.room(headerHeight: band).above) <= 0.5, "the button's top is \(top) points down")
    }

    /// Without the placement the same button sits at the very top, which is
    /// what the readers above would say if the placement did nothing.
    @Test func withNoPlacementAButtonInAGeometryReaderSitsAtTheTop() throws {
        let top = try Self.topOfTheButton(in: 32) {
            GeometryReader { _ in Self.button }.frame(height: 32)
        }
        #expect(top <= 0.5)
    }

    private static var button: some View {
        Circle().fill(Color.white)
            .frame(width: IslandOpenedHeaderRules.buttonSize, height: IslandOpenedHeaderRules.buttonSize)
    }

    /// Draws a header row on black with room under the band, and reads how
    /// far under the top the white button begins, in points.
    private static func topOfTheButton(in band: CGFloat, @ViewBuilder row: () -> some View) throws -> CGFloat {
        let stage = row()
            .frame(width: 60, height: band + 24, alignment: .top)
            .background(Color.black)
        let renderer = ImageRenderer(content: stage)
        renderer.scale = 2
        let image = try #require(renderer.cgImage, "the row could not be drawn")
        let picture = NSBitmapImageRep(cgImage: image)
        // Any column: a GeometryReader also puts what it holds at its left.
        for y in 0..<picture.pixelsHigh {
            for x in 0..<picture.pixelsWide {
                guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if color.redComponent > 0.5 { return CGFloat(y) / 2 }
            }
        }
        Issue.record("no button was drawn")
        return -1
    }

    // MARK: Settings' picture

    /// Settings' picture of the opened island, measured: down the middle of
    /// the last button, the room from the top of the island to the button is
    /// the room from the button to the first card.
    @Test(arguments: [IslandAppearanceDisplayProfile.notch, .topBar])
    func inSettingsPictureTheButtonsSitEvenly(profile: IslandAppearanceDisplayProfile) throws {
        let look = IslandOpenedLook.standard
        let metrics = IslandOpenedMetrics.resolve(look: look, profile: profile)
        let width = min(metrics.panelWidth, PreviewNookPanel.maxWidth)
        let panel = PreviewNookPanel(
            placements: [NookWidgetPlacement(kind: .media, size: .medium)],
            calendarStyle: .strip,
            profile: profile,
            look: look,
            showsAgentsBar: false,
            emptyTitle: ""
        )
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: panel)
        renderer.scale = 2
        let image = try #require(renderer.cgImage, "the picture could not be drawn")
        let picture = NSBitmapImageRep(cgImage: image)

        func level(_ x: Int, _ y: Int) -> CGFloat {
            guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return 0 }
            return (color.redComponent + color.greenComponent + color.blueComponent) / 3
        }
        // Down the middle of the last button, half a button in from the
        // header's inset.
        let column = Int((width - metrics.headerInset - IslandOpenedHeaderRules.buttonSize / 2) * 2)
        // The island's own surface, read in the header left of the buttons.
        let surface = level(Int(width), 10)
        var edges: [Int] = []
        var wasSurface = true
        for y in 0..<min(picture.pixelsHigh, 200) {
            let isSurface = abs(level(column, y) - surface) < 0.015
            if isSurface != wasSurface { edges.append(y) }
            wasSurface = isSurface
        }
        try #require(edges.count >= 3, "expected a button and a card down the column, found edges at \(edges)")
        let above = CGFloat(edges[0]) / 2
        let button = CGFloat(edges[1] - edges[0]) / 2
        let below = CGFloat(edges[2] - edges[1]) / 2
        #expect(abs(button - IslandOpenedHeaderRules.buttonSize) <= 1, "the button is \(button) points tall")
        #expect(abs(above - below) <= 1, "\(above) points over the button and \(below) under it")
        #expect(above >= 9, "the button crowds the top: \(above) points")
    }

    // MARK: The island's own rows

    /// The live island cannot be drawn in a test: it needs the whole app
    /// behind it. The placement itself is drawn above. This pins that both
    /// of the island's header rows go through it, the one beside a notch
    /// with the height its GeometryReader has and the one on a top bar with
    /// the band's, and that the 2 point top padding they had is gone.
    @Test func bothOfTheIslandsHeaderRowsGoThroughThePlacement() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/OpenIslandApp/Views/IslandPanelView.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(source.contains(".islandOpenedHeaderPlacement(bandHeight: geometry.size.height)"))
        #expect(source.contains(".islandOpenedHeaderPlacement(bandHeight: bandHeight)"))
        #expect(source.contains("openedHeaderContent(bandHeight: layout.headerHeight)"))
        #expect(!source.contains("headerTopPadding"))
    }
}
