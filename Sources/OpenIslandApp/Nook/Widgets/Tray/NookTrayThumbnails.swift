import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Small pictures of the tray's files: a frame of a video, the picture
/// itself, the cover of a song, the first page of a PDF. Every other file,
/// and a file Quick Look has no picture for, keeps its Finder icon.
///
/// A picture is made once and remembered under the file, the time it last
/// changed and the size asked for. A file that gave no picture is asked
/// about once more, since Quick Look can fail under load, and then left
/// alone, which keeps a row of such files from asking each time it scrolls
/// by.
@MainActor
final class NookTrayThumbnails {
    /// Makes the picture of one file for a square of `side` points, or nil
    /// when the file has none.
    typealias Maker = @Sendable (_ url: URL, _ side: CGFloat) async -> NSImage?

    /// How many pictures are kept. A tray past this many lets some go.
    nonisolated static let limit = 400

    /// How often a file is asked for its picture before it keeps its icon.
    nonisolated static let tries = 2

    private let maker: Maker
    private let cache = NSCache<NSString, NSImage>()
    /// How many times each file has given no picture.
    private var misses: [String: Int] = [:]
    private var making: [String: Task<NSImage?, Never>] = [:]

    /// The app asks Quick Look. Tests pass a maker of their own.
    init(maker: @escaping Maker = NookTrayThumbnails.quickLook) {
        self.maker = maker
        cache.countLimit = Self.limit
    }

    /// Makes no pictures at all: every tile keeps its Finder icon.
    static func off() -> NookTrayThumbnails {
        NookTrayThumbnails { _, _ in nil }
    }

    /// True for the kinds of file whose contents are something to look at:
    /// pictures, videos, sound (for its cover) and PDFs. Text and code stay
    /// with their icon, which says more at this size than a page of words.
    nonisolated static func wantsPicture(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .audiovisualContent) || type.conforms(to: .pdf)
    }

    /// The name one picture is kept under, or nil for a file that gets none.
    /// The time the file last changed is part of it, which gives a file that
    /// was written again a new picture.
    func key(for url: URL, side: CGFloat) -> String? {
        guard Self.wantsPicture(url) else { return nil }
        var fresh = url
        fresh.removeAllCachedResourceValues()
        let changed = (try? fresh.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return "\(url.path)|\(changed?.timeIntervalSinceReferenceDate ?? 0)|\(Int(side.rounded()))"
    }

    /// The picture already made under this name, without making one.
    func cached(_ key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    /// The file's picture, made now when there is none yet. Two tiles that
    /// ask for the same one at once share the making of it.
    func picture(for url: URL, side: CGFloat) async -> NSImage? {
        guard let key = key(for: url, side: side) else { return nil }
        if let image = cached(key) { return image }
        if misses[key, default: 0] >= Self.tries { return nil }
        if let running = making[key] { return await running.value }

        let maker = maker
        let task = Task { await maker(url, side) }
        making[key] = task
        let image = await task.value
        making[key] = nil
        if let image {
            cache.setObject(image, forKey: key as NSString)
            misses[key] = nil
        } else {
            misses[key, default: 0] += 1
        }
        return image
    }

    /// Asks Quick Look for the file's own picture, at twice the tile's side
    /// in points, which leaves enough of a wide video to fill the square.
    /// Only a real picture counts: the plain icon Quick Look can also hand
    /// back is the one the tile shows anyway.
    nonisolated static let quickLook: Maker = { url, side in
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: side * 2, height: side * 2),
            scale: 2,
            representationTypes: .thumbnail
        )
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                continuation.resume(returning: representation?.nsImage)
            }
        }
    }
}

/// What a tile shows for its file: the file's own picture once there is
/// one, and the Finder icon until then and for a file that has none. The
/// picture fills the square and is cut to it, with a thin edge that keeps a
/// dark frame apart from the card.
struct NookTrayFileIcon: View {
    let thumbnails: NookTrayThumbnails
    let url: URL
    let side: CGFloat

    @State private var loaded: Loaded?

    /// A picture this tile loaded, with the name it was made under.
    struct Loaded {
        let key: String
        let image: NSImage
    }

    static let cornerRadius: CGFloat = 8

    var body: some View {
        let key = thumbnails.key(for: url, side: side)
        Group {
            if let picture = Self.picture(loaded: loaded, key: key, cached: thumbnails.cached) {
                let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                Image(nsImage: picture)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: side, height: side)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: side, height: side)
            }
        }
        .task(id: key) {
            guard let key, let image = await thumbnails.picture(for: url, side: side) else { return }
            loaded = Loaded(key: key, image: image)
        }
    }

    /// The picture to draw: the one this tile loaded, as long as it was made
    /// under the name the file has now, and otherwise one made earlier for
    /// another tile of the same file. A file that gets no picture has no
    /// name and draws none.
    @MainActor
    static func picture(loaded: Loaded?, key: String?, cached: @MainActor (String) -> NSImage?) -> NSImage? {
        guard let key else { return nil }
        if let loaded, loaded.key == key { return loaded.image }
        return cached(key)
    }
}
