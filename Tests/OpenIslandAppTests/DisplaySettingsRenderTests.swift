import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp

/// Pictures of the Display pane (two states) and the trimmed General pane,
/// for the compare with the frames in design/monitors. They are drawn through
/// an offscreen hosting view and written only when OPEN_ISLAND_RENDER_SNAPSHOTS
/// is 1. The model uses in-memory defaults, which keeps every window off
/// the screen.
@MainActor
struct DisplaySettingsRenderTests {
    private static let size = CGSize(width: 560, height: 640)

    private static let builtIn = OverlayDisplayOption(
        id: "screen-builtin", title: "Built-in Retina Display",
        hasNotch: true, pixelWidth: 1512, pixelHeight: 982
    )
    private static let external = OverlayDisplayOption(
        id: "screen-lg", title: "LG UltraFine",
        hasNotch: false, pixelWidth: 1920, pixelHeight: 1080
    )

    /// The selection is set first because setting it rebuilds the display
    /// list from the Mac's real screens. The options are put in afterwards.
    private func model(selection: String, options: [OverlayDisplayOption]) -> AppModel {
        let model = AppModel(defaults: MemoryDefaults())
        model.overlayDisplaySelectionID = selection
        model.overlayDisplayOptions = options
        return model
    }

    @Test
    func everyScreenWithTwoDisplays() throws {
        let model = model(selection: OverlayDisplayOption.everyScreenID, options: [Self.builtIn, Self.external])
        #expect(model.overlayDisplaySelectionID == OverlayDisplayOption.everyScreenID)
        #expect(model.overlayDisplayOptions.count == 2)
        let picture = try Self.render("settings-display", DisplaySettingsPane(model: model), model: model)
        #expect(picture.pixelsWide > 0 && picture.pixelsHigh > 0)
        #expect(Self.paintedPixelShare(picture) > 0.02, "the pane drew nothing")

        // The chosen row carries the ring and the check in the paper color. A
        // selection that matches none of the rows has neither.
        let none = self.model(selection: "screen-none", options: [Self.builtIn, Self.external])
        let unchosen = try Self.render("settings-display-none", DisplaySettingsPane(model: none), model: none, write: false)
        let ringed = Self.paperPixels(picture)
        let bare = Self.paperPixels(unchosen)
        #expect(ringed >= bare + 30, "Every screen shows no ring: \(ringed) paper pixels against \(bare) with nothing chosen")
    }

    @Test
    func aPinnedDisplayThatIsUnplugged() throws {
        let gone = OverlayDisplayOption(
            id: "screen-gone", title: "LG UltraFine", isAvailable: false,
            hasNotch: false, pixelWidth: 1920, pixelHeight: 1080
        )
        let plugged = model(selection: OverlayDisplayOption.everyScreenID, options: [Self.builtIn, Self.external])
        let model = model(selection: "screen-gone", options: [Self.builtIn, gone])
        #expect(model.overlayDisplayOptions.last?.isAvailable == false)
        let every = try Self.render("settings-display-compare", DisplaySettingsPane(model: plugged), model: plugged, write: false)
        let picture = try Self.render("settings-unplugged", DisplaySettingsPane(model: model), model: model)
        #expect(picture.pixelsWide > 0 && picture.pixelsHigh > 0)
        #expect(Self.paintedPixelShare(picture) > 0.02, "the pane drew nothing")
        #expect(
            picture.representation(using: .png, properties: [:]) != every.representation(using: .png, properties: [:]),
            "the unplugged state looks the same as Every screen"
        )

        // The same pane with that display plugged in must look different, since
        // the unplugged row is dimmed and says it is unplugged.
        let back = OverlayDisplayOption(
            id: "screen-gone", title: "LG UltraFine",
            hasNotch: false, pixelWidth: 1920, pixelHeight: 1080
        )
        let available = self.model(selection: "screen-gone", options: [Self.builtIn, back])
        let availablePicture = try Self.render("settings-unplugged-compare", DisplaySettingsPane(model: available), model: available, write: false)
        #expect(
            picture.representation(using: .png, properties: [:]) != availablePicture.representation(using: .png, properties: [:]),
            "the unplugged display looks the same as when it is available"
        )
    }

    @Test
    func generalHasNoMonitorRow() throws {
        let model = model(selection: OverlayDisplayOption.automaticID, options: [Self.builtIn, Self.external])
        let picture = try Self.render("general-trim", GeneralSettingsPane(model: model), model: model)
        #expect(picture.pixelsWide > 0 && picture.pixelsHigh > 0)
        #expect(Self.paintedPixelShare(picture) > 0.02, "the pane drew nothing")
        #expect(SettingsIndex.entries.contains { $0.id == "general.monitor" } == false)
    }

    // MARK: - The Current Screen line

    private static let gone = OverlayDisplayOption(
        id: "screen-gone", title: "LG UltraFine", isAvailable: false,
        hasNotch: false, pixelWidth: 1920, pixelHeight: 1080
    )

    @Test
    func everyScreenCountsTheAvailableDisplays() {
        #expect(DisplaySettingsPane.showsDisplayCount(mode: .everyScreen, options: [Self.builtIn, Self.external]) == 2)
        #expect(DisplaySettingsPane.showsDisplayCount(mode: .everyScreen, options: [Self.builtIn]) == nil)
        #expect(DisplaySettingsPane.showsDisplayCount(mode: .everyScreen, options: [Self.builtIn, Self.gone]) == nil)
    }

    @Test
    func otherModesNeverShowTheCount() {
        let options = [Self.builtIn, Self.external]
        for mode in [OverlayDisplayMode.activeScreen, .automatic, .display("screen-lg")] {
            #expect(DisplaySettingsPane.showsDisplayCount(mode: mode, options: options) == nil)
        }
    }

    // MARK: - Drawing

    /// The pixels within a small tolerance of the ring color, which is the
    /// paper color on Classic. Only the chosen row's ring and check use it.
    private static func paperPixels(_ picture: NSBitmapImageRep) -> Int {
        guard let target = NSColor(V6Palette.paper).usingColorSpace(.sRGB) else { return 0 }
        var count = 0
        for y in 0..<picture.pixelsHigh {
            for x in 0..<picture.pixelsWide {
                guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let delta = abs(color.redComponent - target.redComponent)
                    + abs(color.greenComponent - target.greenComponent)
                    + abs(color.blueComponent - target.blueComponent)
                if delta < 0.06 { count += 1 }
            }
        }
        return count
    }

    private static func render<Content: View>(
        _ name: String, _ pane: Content, model: AppModel, write: Bool = true
    ) throws -> NSBitmapImageRep {
        let framed = pane
            .frame(width: size.width, height: size.height)
            .background(V6Palette.ink)
            // Drawn on Classic, the look the frames show. A model on fresh
            // defaults would draw the accent a new install starts on.
            .environment(\.hangoverAccent, .standard)
            .environment(\.colorScheme, .dark)
            .preferredColorScheme(.dark)
        let host = NSHostingView(rootView: framed)
        host.frame = CGRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: .darkAqua)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds), "no bitmap for \(name)")
        host.cacheDisplay(in: host.bounds, to: picture)
        if write, ProcessInfo.processInfo.environment["OPEN_ISLAND_RENDER_SNAPSHOTS"] == "1" {
            let directory = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("output/render/monitors", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let png = try #require(picture.representation(using: .png, properties: [:]), "PNG encoding failed for \(name)")
            try png.write(to: directory.appendingPathComponent("\(name).png"))
        }
        return picture
    }

    /// The share of pixels that differ from the picture's top-left corner,
    /// which is the background. Near zero means the pane did not draw.
    private static func paintedPixelShare(_ picture: NSBitmapImageRep) -> Double {
        guard let base = picture.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB) else { return 0 }
        var painted = 0
        var total = 0
        for y in stride(from: 0, to: picture.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: picture.pixelsWide, by: 2) {
                total += 1
                guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let delta = abs(color.redComponent - base.redComponent)
                    + abs(color.greenComponent - base.greenComponent)
                    + abs(color.blueComponent - base.blueComponent)
                if delta > 0.05 { painted += 1 }
            }
        }
        return total == 0 ? 0 : Double(painted) / Double(total)
    }
}
