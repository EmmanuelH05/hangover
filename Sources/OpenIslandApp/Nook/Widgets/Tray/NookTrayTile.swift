import AppKit
import SwiftUI

// MARK: - Shared pieces

/// Sizes for one tile. A nil `nameSize` means icon only.
struct NookTrayTileMetrics {
    let width: CGFloat
    let icon: CGFloat
    let nameSize: CGFloat?
    let gap: CGFloat

    /// The small card: the picture alone, as big as the room under the
    /// header holds, with no slack beside it.
    static let compact = NookTrayTileMetrics(width: 52, icon: 52, nameSize: nil, gap: 0)
    /// The medium card: a slot as wide as a name of ten letters.
    static let regular = NookTrayTileMetrics(width: 50, icon: 32, nameSize: 9, gap: 2)
    /// The large card and the all-files strip. This is the narrowest their
    /// slot gets, which decides how many columns fit; each tile is then as
    /// wide as its column (`widened`).
    static let roomy = NookTrayTileMetrics(width: 60, icon: 40, nameSize: 10, gap: 3)

    /// The same tile in a slot `width` wide, in whole points and never
    /// narrower than its own. A grid that spreads its columns across the
    /// card gives each name its whole column this way.
    func widened(to width: CGFloat) -> NookTrayTileMetrics {
        NookTrayTileMetrics(width: max(self.width, width.rounded(.down)), icon: icon, nameSize: nameSize, gap: gap)
    }
}

/// The rings around a tile, one rule for every tile and size (P13 of the
/// tray's design rulings). A file that can be picked for Convert has a thin
/// ring at part strength. A chosen file has a ring twice as wide at full
/// strength, which keeps chosen the stronger of the two.
enum NookTrayTileRing {
    /// How far a ring reaches past its tile: half the gap between two
    /// tiles, which lets the rings of two neighbors meet and never cross.
    /// A view that clips its tiles (a scroll view) keeps this much room
    /// around them, which leaves a ring at its edge whole.
    static let reach = NookTrayRowLayout.spacing / 2
    static let pickableWidth: CGFloat = 1
    static let pickableOpacity: Double = 0.4
    static let chosenWidth: CGFloat = 2
    static let chosenTint: Double = 0.22
}

/// One file. Hovering shows a share button and a remove button on its
/// corners. A right click lists everything the tray can do with it.
struct NookTrayTile: View {
    var store: NookTrayStore
    let item: NookTrayItem
    let metrics: NookTrayTileMetrics
    @State private var isHovering = false
    /// The view the share picker hangs off.
    @State private var anchor = NookTrayAnchorBox()
    @Environment(\.hangoverAccent) private var accent
    @Environment(\.nookWidgetSize) private var size
    @Environment(\.nookDrawsStill) private var drawsStill

    /// True while the Convert chip waits for a file, on every card size.
    private var takesPicks: Bool {
        store.isPickingToConvert
    }

    /// While picking, a click chooses this file to convert, or does nothing
    /// when it has no conversions. Otherwise Command-click chooses or drops
    /// this file, Shift-click chooses a range, and a plain click lets go of
    /// a choice already made.
    private func handleTap() {
        if takesPicks {
            store.pickToConvert(item)
            return
        }
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            store.toggleSelection(of: item)
        } else if flags.contains(.shift) {
            store.extendSelection(to: item)
        } else if !store.selection.isEmpty {
            store.clearSelection()
        }
    }

    var body: some View {
        let url = store.storedURL(for: item)
        let isWorking = store.workingIDs.contains(item.id)
        let job = store.jobs[item.id]
        let isSelected = store.selection.contains(item.id)
        let isPicking = takesPicks
        let isPickable = isPicking && store.canPickToConvert(item)
        VStack(spacing: metrics.gap) {
            NookTrayFileIcon(thumbnails: store.thumbnails, url: url, side: metrics.icon)
                .opacity(isWorking || job != nil ? 0.4 : 1)
                .overlay {
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let job {
                        NookTrayJobBar(fraction: job.fraction)
                            .frame(width: max(12, metrics.icon - 8))
                            .padding(.bottom, 2)
                    }
                }
                .overlay(alignment: .bottom) {
                    let actions = NookTrayRecordingAction.offered(for: item, size: size)
                    if isHovering, !isPicking, job == nil, !isWorking, !actions.isEmpty {
                        NookTrayRecordingButtons(store: store, item: item, actions: actions)
                            .padding(.bottom, 1)
                    }
                }
            if let nameSize = metrics.nameSize {
                Text(item.originalName)
                    .font(.system(size: nameSize))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: metrics.width)
        // A file with nothing to convert steps back while picking.
        .opacity(isPicking && !isPickable ? 0.3 : 1)
        .background {
            // The files that can be picked wear a thin, quiet ring in the
            // accent.
            if isPickable {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        accent.highlight(V6Palette.paper).opacity(NookTrayTileRing.pickableOpacity),
                        lineWidth: NookTrayTileRing.pickableWidth
                    )
                    .padding(-NookTrayTileRing.reach)
            }
        }
        .background {
            // A chosen file wears the stronger ring. A picture that fills
            // its tile hides the tint behind it, which leaves the ring to
            // say the file is chosen; an icon shows the tint as well.
            if isSelected {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accent.highlight(V6Palette.paper).opacity(NookTrayTileRing.chosenTint))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(accent.highlight(V6Palette.paper), lineWidth: NookTrayTileRing.chosenWidth)
                    )
                    .padding(-NookTrayTileRing.reach)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAddTraits(isPickable ? .isButton : [])
        // The anchor is only a place to hang the picker. It takes no clicks,
        // which leaves dragging the tile as it was. A still picture (the
        // render tests) cannot draw an AppKit view and would paint a yellow
        // stand-in behind the tile, which is why it is left out there.
        .background {
            if !drawsStill {
                NookTrayShareAnchor(box: anchor).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            if isHovering, !isPicking {
                Button {
                    store.share(item, from: anchor.view)
                } label: {
                    Image(systemName: "square.and.arrow.up.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85), .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help(LanguageManager.shared.t("nook.tray.action.share"))
                .accessibilityLabel(LanguageManager.shared.t("nook.tray.action.share"))
            }
        }
        .overlay(alignment: .topTrailing) {
            if job != nil {
                // A running conversion shows its stop button without a
                // hover, because it is what the tile is doing right now.
                Button {
                    store.cancelJob(for: item)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85), .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help(LanguageManager.shared.t("nook.tray.convert.cancel"))
                .accessibilityLabel(LanguageManager.shared.t("nook.tray.convert.cancel"))
            } else if isHovering, !isPicking {
                Button {
                    store.remove(item)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85), .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(LanguageManager.shared.t("nook.tray.action.remove"))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { handleTap() }
        .onHover { isHovering = $0 }
        .help(metrics.nameSize == nil ? item.originalName : "")
        .onDrag {
            NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
        }
        .contextMenu {
            Button(LanguageManager.shared.t("nook.tray.action.share")) { store.share(item, from: anchor.view) }
            Button(LanguageManager.shared.t("nook.tray.action.airDrop")) { store.airDrop(item) }
            Divider()
            Button(LanguageManager.shared.t("nook.tray.action.compress")) { store.compress(item) }
            if !NookConvertRules.actions(forFileNamed: item.originalName).isEmpty {
                NookTrayConvertMenu(store: store, item: item, url: url)
            }
            Button(LanguageManager.shared.t("nook.tray.action.copyPath")) { store.copyPath(of: item) }
            // A picture can go to the design kit's references while that
            // widget is on. The tray keeps its own copy.
            if let design = store.nook?.design, store.nook?.isWidgetEnabled(.design) == true,
               NookDesignReferenceRules.isPictureFileName(item.originalName) {
                Button(LanguageManager.shared.t("nook.design.action.addFromTray")) {
                    design.addReference(fileAt: url)
                }
            }
            Divider()
            Button(LanguageManager.shared.t("nook.tray.action.reveal")) { store.revealInFinder(item) }
            Button(LanguageManager.shared.t("nook.tray.action.remove")) { store.remove(item) }
        }
    }
}

/// A thin bar on a tile whose file is being converted. A conversion that
/// cannot say how far it has got shows a bar that keeps moving.
struct NookTrayJobBar: View {
    let fraction: Double?

    var body: some View {
        Group {
            if let fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
            }
        }
        .progressViewStyle(.linear)
        .controlSize(.mini)
        .tint(.white)
    }
}

/// The Convert submenu of a file's right click: only what fits the file,
/// in groups. A GIF with several pictures says that only the first one is
/// converted.
struct NookTrayConvertMenu: View {
    var store: NookTrayStore
    let item: NookTrayItem
    let url: URL

    var body: some View {
        let actions = NookConvertRules.actions(forFileNamed: item.originalName, at: url)
        Menu(LanguageManager.shared.t("nook.tray.convert.menu")) {
            if NookConvertRules.isAnimatedGIF(at: url) {
                Button(LanguageManager.shared.t("nook.tray.convert.firstFrameOnly")) {}
                    .disabled(true)
            }
            ForEach(NookConvertGroup.allCases, id: \.self) { group in
                let inGroup = actions.filter { $0.group == group }
                if !inGroup.isEmpty {
                    Section {
                        ForEach(inGroup, id: \.self) { action in
                            Button(action.menuTitle) { store.convert(item, action: action) }
                        }
                    } header: {
                        Text(LanguageManager.shared.t(group.titleKey))
                    }
                }
            }
        }
        .disabled(store.jobs[item.id] != nil)
    }
}

/// "+N" stand-in for the files that do not fit. A caption keeps it the
/// same height as a named tile. A click opens every file in the strip above
/// the cards, and the square carries an outline in the accent, paper on
/// Classic, while that strip is open.
struct NookTrayMoreTile: View {
    var store: NookTrayStore
    let count: Int
    let side: CGFloat
    let caption: String?

    var body: some View {
        let isOpen = store.isShowingAllFiles
        let help = LanguageManager.shared.t("nook.tray.more.help")
        Button {
            store.showAllFiles()
        } label: {
            NookTrayMoreTileFace(count: count, side: side, caption: caption, isOpen: isOpen)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// What the "+N" tile draws: the square with the count, and the caption
/// under it on the cards whose tiles carry names. Settings' picture of the
/// tray draws the same one, which keeps the picture in step with the card.
struct NookTrayMoreTileFace: View {
    @Environment(\.hangoverAccent) private var accent
    let count: Int
    let side: CGFloat
    let caption: String?
    var isOpen = false

    var body: some View {
        VStack(spacing: 3) {
            Text("+\(count)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(.white.opacity(isOpen ? 1 : 0.6))
                .frame(width: side, height: side)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )
                .overlay {
                    if isOpen {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(accent.highlight(V6Palette.paper), lineWidth: 2)
                    }
                }
            if let caption {
                Text(caption)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }
}
