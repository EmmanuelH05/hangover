import AppKit
import Foundation
import SwiftUI
import Testing
@testable import OpenIslandApp

/// Pictures for the design compare of the color pass: the calendar card in
/// its month look with today visible, the music card with shuffle on and
/// repeat off, the photo booth's picker with a frame chosen (CD3) and the
/// closed island with the date icon (CD4). They draw in the Classic look
/// (no accent set) unless a test sets one. Set
/// `OPEN_ISLAND_RENDER_SNAPSHOTS=1` to write the PNGs to
/// `output/render/color-pass/`.
@MainActor
@Suite struct ColorPassRenderTests {
    @Test func theMonthCardDrawsWithToday() throws {
        let calendar = Calendar.current
        let morning = calendar.startOfDay(for: Date()).addingTimeInterval(8 * 3600)
        let defaults = MemoryDefaults()
        let nook = NookModel(
            calendar: NookCalendarService(sample: DemoCalendarSource(now: morning), defaults: defaults),
            defaults: defaults, looksForImportedGIF: false, asksMacOSForAccess: false
        )
        nook.updateDisplayPreferences(for: nook.activeProfile()) { $0.calendarStyle = .month }
        let height = NookCalendarCard.height(for: .medium, style: .month)
        let image = try Self.render(
            NookCalendarCard(nook: nook)
                .environment(\.nookWidgetSize, .medium)
                .frame(width: 484, height: height)
        )
        #expect(image.width > 0)
        try Self.write(image, name: "month-today")
    }

    @Test func theMusicCardShowsShuffleOnAndDiffersFromOff() throws {
        try NookModeButtonsOffer.$override.withValue(true) {
            let on = try Self.musicCard(shuffleOn: true)
            #expect(on.width > 0)
            try Self.write(on, name: "music-shuffle-on")
            let off = try Self.musicCard(shuffleOn: false)
            #expect(off.width > 0)
            #expect(Self.png(on) != Self.png(off))
        }
    }

    // MARK: - CD3: the photo booth's own controls

    /// The picker under the mirror with a frame chosen: Done and the ring on
    /// the chosen tile are the accent, and paper on Classic.
    @Test func theBoothsPickerDrawsDoneAndTheChosenTileInTheAccent() throws {
        let nook = NookModel(defaults: MemoryDefaults(), looksForImportedGIF: false, asksMacOSForAccess: false)
        let frame = try #require(NookMirrorDesigns.frames.first)
        nook.setMirrorFrame(frame.id)
        #expect(nook.mirrorDecorations.frameID == frame.id)
        func picker(_ accent: HangoverAccentTint) throws -> CGImage {
            try Self.render(
                NookMirrorDecorationPicker(nook: nook, startingTab: .frames, isScrollable: false)
                    .environment(\.hangoverAccent, accent)
                    .frame(width: 448, height: NookMirrorDecorationLayout.pickerHeight)
            )
        }

        let classic = try picker(.standard)
        let green = try picker(HangoverAccentTint(rgb: HangoverAccentChoice.green.fixedColor))
        try Self.write(classic, name: "booth-picker-classic")
        try Self.write(green, name: "booth-picker-green")

        #expect(Self.png(classic) != Self.png(green), "Done and the chosen tile's ring follow the accent")
        // Done is a filled capsule: paper on Classic, the accent otherwise.
        let greenColor = HangoverAccentChoice.green.fixedColor?.color ?? .clear
        let paper = RenderedPixels.count(in: classic, near: V6Palette.paper)
        let greenWithRing = RenderedPixels.count(in: green, near: greenColor)
        #expect(paper > 400, "Classic draws Done in paper (\(paper) pixels)")
        #expect(greenWithRing > 400, "an accent draws Done in the accent (\(greenWithRing) pixels)")

        // The ring is counted apart from Done: with no frame chosen the
        // only tile ringed is None, which is smaller than a frame's tile.
        nook.setMirrorFrame(nil)
        let greenOnNone = RenderedPixels.count(
            in: try picker(HangoverAccentTint(rgb: HangoverAccentChoice.green.fixedColor)), near: greenColor
        )
        nook.setMirrorFrame(NookMirrorDesigns.frames.last?.id)
        let greenOnLast = RenderedPixels.count(
            in: try picker(HangoverAccentTint(rgb: HangoverAccentChoice.green.fixedColor)), near: greenColor
        )
        #expect(greenOnNone > 400, "None is ringed in the accent while no frame is chosen (\(greenOnNone) pixels)")
        #expect(greenOnLast > 400, "the chosen frame is ringed in the accent (\(greenOnLast) pixels)")
        #expect(greenWithRing != greenOnNone, "the ring moves with the choice (\(greenWithRing) and \(greenOnNone) pixels)")
    }

    /// Done's words are ink on the paper fill, and whichever of ink and
    /// white reads better on an accent.
    @Test func theBoothsDoneButtonWritesItsWordsToBeReadOnTheFill() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/OpenIslandApp/Nook/Widgets/Mirror/Decorations/NookMirrorDecorationPicker.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(source.contains(".foregroundStyle(accent.textOnHighlight(V6Palette.ink))"))
        #expect(source.contains(".background(Capsule().fill(accent.highlight(V6Palette.paper)))"))
        #expect(source.contains("isSelected ? accent.highlight(V6Palette.paper) : Color.white.opacity(0.08)"))
    }

    /// The booth's three controls no longer name pink. The sparkles button
    /// only draws with a camera, which a test has none of, and is read here.
    @Test func theBoothsControlsNameNoPink() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/OpenIslandApp/Nook/Widgets/Mirror/Decorations", isDirectory: true)
        for name in ["NookMirrorDecorationPicker.swift", "NookMirrorDecorationEditor.swift"] {
            let source = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
            #expect(!source.contains("Color.pink"), "\(name) still draws pink")
            #expect(source.contains("accent.highlight(V6Palette.paper)"), "\(name) does not read the accent")
        }
    }

    // MARK: - CD4: the date icon

    /// The date icon on the closed island: a white page, a black number and
    /// a gray strip on top, with no red left.
    @Test func theDateIconsStripIsGrayAndNothingIsRed() throws {
        let pill = V6ClosedPill(
            mode: .idle, label: nil, rightSlot: nil, layout: .external, height: 32,
            physicalNotchWidth: 0, minWidth: 70, activity: nil, leftSlot: .date(8),
            rightExtra: nil, drawsBackground: true, isLive: true
        )
        let image = try Self.render(pill.frame(width: pill.resolvedWidth + 40, height: 56))
        try Self.write(image, name: "pill-date")

        let gray = RenderedPixels.count(in: image, near: IslandDesignPalette.Neutral.done)
        let red = RenderedPixels.count(in: image) { $0.red > 180 && $0.green < 110 && $0.blue < 110 }
        #expect(gray > 60, "the strip is the done gray (\(gray) pixels)")
        #expect(red == 0, "no red is left on the date icon (\(red) pixels)")
    }

    /// The tour's small picture of the date icon draws the same strip.
    @Test func theToursDateIconNamesNoRed() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/OpenIslandApp/Onboarding/OnboardingArt.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(!source.contains("Color.red"))
        #expect(source.contains("Rectangle().fill(IslandDesignPalette.Neutral.done)"))
    }

    // MARK: - Drawing

    /// The medium music card on a sample player, with shuffle as asked and
    /// repeat off.
    private static func musicCard(shuffleOn: Bool) throws -> CGImage {
        let player = DemoPlayer(startsPlaying: false, elapsed: 84, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let media = MediaRemoteService(sample: player)
        media.start()
        if (media.shuffle?.isOn ?? false) != shuffleOn { media.toggleShuffle() }
        var turns = 0
        while (media.repeating ?? .off) != .off, turns < 4 {
            media.cycleRepeat()
            turns += 1
        }
        #expect((media.shuffle?.isOn ?? false) == shuffleOn)
        #expect((media.repeating ?? .off) == .off)
        let nook = NookModel(media: media, defaults: MemoryDefaults(), looksForImportedGIF: false, asksMacOSForAccess: false)
        return try render(
            NookMediaCard(nook: nook)
                .environment(\.nookWidgetSize, .medium)
                .frame(width: 484, height: NookMediaCard.height(for: .medium))
        )
    }

    private static func render(_ view: some View) throws -> CGImage {
        let renderer = ImageRenderer(
            content: view
                .padding(8)
                .background(V6Palette.ink)
                .environment(\.colorScheme, .dark)
                .environment(\.nookDrawsStill, true)
        )
        renderer.scale = 2
        return try #require(renderer.cgImage, "no picture")
    }

    private static func png(_ image: CGImage) -> Data {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) ?? Data()
    }

    private static func write(_ image: CGImage, name: String) throws {
        guard ProcessInfo.processInfo.environment["OPEN_ISLAND_RENDER_SNAPSHOTS"] == "1" else { return }
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("output/render/color-pass", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png(image).write(to: directory.appendingPathComponent("\(name).png"))
    }
}
