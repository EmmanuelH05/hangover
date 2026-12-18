import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp

// Shared by the tests that fill a tray and look at how it draws. Nothing
// here shows a window or reads the real tray folder or the real settings.

/// A tray in a folder of its own, filled with sample files of one byte each.
struct NookTraySampleFixture {
    let store: NookTrayStore
    private let folders: [URL]

    /// `label` names the two temp folders. The first name given ends up the
    /// tray's newest file, which is the order the tray shows them in. With
    /// no `thumbnails` the store makes its own, as the app does.
    @MainActor
    init(
        _ label: String,
        newestFirst names: [String],
        overflow: NookTrayOverflow? = nil,
        thumbnails: NookTrayThumbnails? = nil
    ) async throws {
        let id = UUID().uuidString
        let temporary = FileManager.default.temporaryDirectory
        let folder = temporary.appendingPathComponent("\(label)-\(id)", isDirectory: true)
        let incoming = temporary.appendingPathComponent("\(label)Incoming-\(id)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        folders = [folder, incoming]
        let defaults = MemoryDefaults()
        store = NookTrayStore(
            folder: folder,
            clipboard: NookClipboardMonitor(pasteboard: NookFakePasteboard(), defaults: defaults),
            defaults: defaults,
            thumbnails: thumbnails
        )
        if let overflow { store.overflow = overflow }
        // The newest file goes in last.
        for name in names.reversed() {
            let source = incoming.appendingPathComponent(name)
            try Data("x".utf8).write(to: source)
            await store.add(fileAt: source)?.value
        }
    }

    /// A tray full of recordings, newest first: the last take is the newest.
    static func recordings(_ count: Int) -> [String] {
        (1...count).reversed().map { "take \($0).mp4" }
    }

    /// The design's mixed sample, newest first: nine files of different
    /// kinds, then a run of videos from take 1 up.
    static func mixedSample(takes count: Int) -> [String] {
        ["clip.mp4", "demo.mp4", "intro.mp4", "notes.pdf", "mock.png", "main.swift", "data.csv", "build.zip", "demo.mp3"]
            + (1...count).map { "take \($0).mp4" }
    }

    func cleanUp() {
        folders.forEach { try? FileManager.default.removeItem(at: $0) }
    }
}

/// Drawing a tray card off screen, the way the tray's render tests do.
@MainActor
enum NookTrayRender {
    static let scale: CGFloat = 2

    /// The size each card has on the island.
    static func cardSize(_ size: NookWidgetSize) -> CGSize {
        switch size {
        case .small: CGSize(width: 313, height: NookTrayCard.height(for: .small))
        case .medium: CGSize(width: 640, height: NookTrayCard.height(for: .medium))
        case .large: CGSize(width: 416, height: NookTrayCard.height(for: .large))
        }
    }

    /// Draws one card at its size on the app's ink, on Classic, with 8
    /// points around it. With a `folder` and `OPEN_ISLAND_RENDER_SNAPSHOTS=1`
    /// the PNG is also written to `output/render/<folder>/` under the repo
    /// root, for a visual check.
    static func png(
        _ name: String,
        _ card: some View,
        _ size: NookWidgetSize,
        writesTo folder: String? = nil
    ) throws -> Data {
        let cardSize = cardSize(size)
        let framed = card
            .environment(\.nookWidgetSize, size)
            .environment(\.hangoverAccent, .standard)
            .frame(width: cardSize.width, height: cardSize.height)
            .padding(8)
            .background(V6Palette.ink)
            .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: framed.environment(\.nookDrawsStill, true))
        renderer.scale = scale
        let rendered = renderer.cgImage
        let image = try #require(rendered, "ImageRenderer returned no image for \(name)")

        let representation = NSBitmapImageRep(cgImage: image)
        let encoded = representation.representation(using: .png, properties: [:])
        let png = try #require(encoded, "PNG encoding failed for \(name)")

        if let folder, ProcessInfo.processInfo.environment["OPEN_ISLAND_RENDER_SNAPSHOTS"] == "1" {
            // `Tests/OpenIslandAppTests/<this file>` sits three levels below the root.
            let directory = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("output/render/\(folder)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try png.write(to: directory.appendingPathComponent("\(name).png"))
        }
        return png
    }
}

extension NSBitmapImageRep {
    /// The mean of a pixel's three channels, and 0 where there is no pixel.
    func brightness(_ x: Int, _ y: Int) -> CGFloat {
        guard let color = colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return 0 }
        return (color.redComponent + color.greenComponent + color.blueComponent) / 3
    }

    /// How many pixels of a block are bright, the block given in points
    /// from the picture's top left, at `scale` pixels to a point.
    func brightCount(x: Range<CGFloat>, y: Range<CGFloat>, scale: CGFloat) -> Int {
        var count = 0
        for row in Int(y.lowerBound * scale)..<Int(y.upperBound * scale) {
            for column in Int(x.lowerBound * scale)..<Int(x.upperBound * scale) where brightness(column, row) > 0.7 {
                count += 1
            }
        }
        return count
    }
}
