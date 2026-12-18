import CoreGraphics
import Foundation

/// What the small and medium tray cards do with files that do not fit in
/// one row. Scroll keeps every file in a row that swipes sideways. Count
/// fills the row and ends it with a "+N" tile that opens every file.
enum NookTrayOverflow: String, CaseIterable, Identifiable, Sendable {
    case scroll
    case count

    var id: String { rawValue }
    var titleKey: String { "nook.tray.overflow.\(rawValue)" }
}

/// The arithmetic for a row that fills by width, the large card's rule.
/// The last slot of a full row is the "+N" tile.
enum NookTrayRowLayout {
    /// The gap between tiles.
    static let spacing: CGFloat = 4
    /// The gap between the small card's pictures and the bar under a row
    /// that scrolls.
    static let scrollBarGap: CGFloat = 6

    /// How many tiles fit in a row of this width, never fewer than one.
    static func slots(width: CGFloat, tileWidth: CGFloat) -> Int {
        max(1, Int((width + spacing) / (tileWidth + spacing)))
    }

    /// The width of one of `columns` columns spread evenly across `width`
    /// with the gap between them.
    static func columnWidth(width: CGFloat, columns: Int) -> CGFloat {
        let count = CGFloat(max(1, columns))
        return max(0, (width - (count - 1) * spacing) / count)
    }

    /// How many files get a tile of their own. When every file fits that is
    /// all of them. Otherwise the last slot is the "+N" tile, and the hidden
    /// count is `count - shown`.
    static func shown(count: Int, slots: Int) -> Int {
        count <= slots ? count : max(0, slots - 1)
    }
}

/// The arithmetic of the large card's grid: up to two rows whose columns
/// share the width. The live card and Settings' picture of it both read
/// it, which keeps the picture in step with the card.
enum NookTrayGridLayout {
    static let rowCount = 2
    static let rowSpacing: CGFloat = 8

    /// How many columns of roomy tiles fit across `width`.
    static func columns(forWidth width: CGFloat) -> Int {
        NookTrayRowLayout.slots(width: width, tileWidth: NookTrayTileMetrics.roomy.width)
    }

    /// A roomy tile as wide as one of `columns` columns, which gives its
    /// name the whole column.
    static func tileMetrics(forWidth width: CGFloat, columns: Int) -> NookTrayTileMetrics {
        NookTrayTileMetrics.roomy.widened(to: NookTrayRowLayout.columnWidth(width: width, columns: columns))
    }

    /// How many of `count` files get a tile of their own in `columns`
    /// columns. The rest stand behind the "+N" tile.
    static func shown(count: Int, columns: Int) -> Int {
        NookTrayRowLayout.shown(count: count, slots: columns * rowCount)
    }
}
