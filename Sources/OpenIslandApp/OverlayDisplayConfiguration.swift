import AppKit

struct OverlayDisplayOption: Identifiable, Equatable, Codable, Sendable {
    static let automaticID = "automatic"
    static let everyScreenID = "every-screen"
    static let activeScreenID = "active-screen"

    let id: String
    let title: String
    let isAvailable: Bool
    let hasNotch: Bool
    let pixelWidth: Int
    let pixelHeight: Int

    init(
        id: String,
        title: String,
        isAvailable: Bool = true,
        hasNotch: Bool = false,
        pixelWidth: Int = 0,
        pixelHeight: Int = 0
    ) {
        self.id = id
        self.title = title
        self.isAvailable = isAvailable
        self.hasNotch = hasNotch
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// What the saved display choice means. Any id that is not one of the three
/// known ones is a specific display pinned by its stable screen id.
enum OverlayDisplayMode: Equatable, Sendable {
    case everyScreen
    case activeScreen
    case automatic
    case display(String)

    init(selectionID: String) {
        switch selectionID {
        case OverlayDisplayOption.everyScreenID: self = .everyScreen
        case OverlayDisplayOption.activeScreenID: self = .activeScreen
        case OverlayDisplayOption.automaticID: self = .automatic
        default: self = .display(selectionID)
        }
    }

    var followsPointer: Bool {
        switch self {
        case .everyScreen, .activeScreen: true
        case .automatic, .display: false
        }
    }

    var showsPillOnEveryScreen: Bool {
        self == .everyScreen
    }
}

struct OverlayDisplayPreferenceReconciliation: Equatable, Codable, Sendable {
    let selectionID: String
    let selectionTitle: String?
    let displayOptions: [OverlayDisplayOption]
}

enum OverlayDisplayPreferencePolicy {
    static let preferenceDefaultsKey = "overlay.display.preference"
    static let preferenceTitleDefaultsKey = "overlay.display.preference.title"
    private static let legacyDisplayIDPrefix = "display-"

    /// Legacy preferences stored a transient `CGDirectDisplayID` and cannot
    /// be matched safely after a hotplug. New preferences use a stable display
    /// UUID (or the resolver's explicit fallback identifier).
    static func restoredSelectionID(from storedSelectionID: String?) -> String {
        guard let storedSelectionID,
              !storedSelectionID.isEmpty,
              !storedSelectionID.hasPrefix(legacyDisplayIDPrefix) else {
            return OverlayDisplayOption.automaticID
        }

        return storedSelectionID
    }

    /// Keeps the persisted user preference separate from the currently
    /// available displays. When the preferred display is disconnected, a
    /// disabled placeholder keeps the Picker selection intact while placement
    /// temporarily falls back to another screen.
    static func reconcile(
        availableOptions: [OverlayDisplayOption],
        selectionID: String,
        rememberedSelectionTitle: String?
    ) -> OverlayDisplayPreferenceReconciliation {
        let keepsSelectionAsIs: Bool
        switch OverlayDisplayMode(selectionID: selectionID) {
        case .automatic, .everyScreen, .activeScreen: keepsSelectionAsIs = true
        case .display: keepsSelectionAsIs = false
        }
        guard !keepsSelectionAsIs else {
            return OverlayDisplayPreferenceReconciliation(
                selectionID: selectionID,
                selectionTitle: nil,
                displayOptions: availableOptions
            )
        }

        if let selectedOption = availableOptions.first(where: { $0.id == selectionID }) {
            return OverlayDisplayPreferenceReconciliation(
                selectionID: selectionID,
                selectionTitle: selectedOption.title,
                displayOptions: availableOptions
            )
        }

        let unavailableOption = OverlayDisplayOption(
            id: selectionID,
            title: rememberedSelectionTitle ?? selectionID,
            isAvailable: false
        )
        return OverlayDisplayPreferenceReconciliation(
            selectionID: selectionID,
            selectionTitle: rememberedSelectionTitle,
            displayOptions: availableOptions + [unavailableOption]
        )
    }
}

enum OverlayPlacementMode: String, Equatable {
    case notch = "Notch area"
    case topBar = "Top bar fallback"
}

struct OverlayPlacementDiagnostics: Equatable {
    let targetScreenID: String
    let targetScreenName: String
    let selectionSummary: String
    let mode: OverlayPlacementMode
    let screenFrame: NSRect
    let visibleFrame: NSRect
    let safeAreaInsets: NSEdgeInsets
    let overlayFrame: NSRect

    /// Written by hand because `NSEdgeInsets` is not Equatable. Lets the
    /// coordinator assign the diagnostics only when something changed.
    static func == (lhs: OverlayPlacementDiagnostics, rhs: OverlayPlacementDiagnostics) -> Bool {
        lhs.targetScreenID == rhs.targetScreenID
            && lhs.targetScreenName == rhs.targetScreenName
            && lhs.selectionSummary == rhs.selectionSummary
            && lhs.mode == rhs.mode
            && lhs.screenFrame == rhs.screenFrame
            && lhs.visibleFrame == rhs.visibleFrame
            && NSEdgeInsetsEqual(lhs.safeAreaInsets, rhs.safeAreaInsets)
            && lhs.overlayFrame == rhs.overlayFrame
    }

    var targetDescription: String {
        "\(targetScreenName) · \(selectionSummary)"
    }

    var modeDescription: String {
        mode.rawValue
    }

    var screenFrameDescription: String {
        Self.format(screenFrame)
    }

    var visibleFrameDescription: String {
        Self.format(visibleFrame)
    }

    var overlayFrameDescription: String {
        Self.format(overlayFrame)
    }

    var safeAreaDescription: String {
        "top \(Int(safeAreaInsets.top)) · left \(Int(safeAreaInsets.left)) · bottom \(Int(safeAreaInsets.bottom)) · right \(Int(safeAreaInsets.right))"
    }

    private static func format(_ rect: NSRect) -> String {
        let originX = Int(rect.origin.x.rounded())
        let originY = Int(rect.origin.y.rounded())
        let width = Int(rect.size.width.rounded())
        let height = Int(rect.size.height.rounded())
        return "{{\(originX), \(originY)}, {\(width), \(height)}}"
    }
}

enum OverlayDisplayResolver {
    static let defaultPanelSize = NSSize(width: 708, height: 514)

    static func availableDisplayOptions() -> [OverlayDisplayOption] {
        NSScreen.screens.map { screen in
            OverlayDisplayOption(
                id: screenID(for: screen),
                title: screen.localizedName,
                hasNotch: screen.safeAreaInsets.top > 0,
                pixelWidth: Int(screen.frame.width.rounded()),
                pixelHeight: Int(screen.frame.height.rounded())
            )
        }
    }

    static func connectedScreenIDs() -> [String] {
        NSScreen.screens.map(screenID(for:))
    }

    /// The connected screen with this id, or nil when it is not connected.
    static func screen(withID id: String) -> NSScreen? {
        NSScreen.screens.first { screenID(for: $0) == id }
    }

    static func diagnostics(preferredScreenID: String?, panelSize: NSSize) -> OverlayPlacementDiagnostics? {
        guard let resolvedScreen = resolveScreen(preferredScreenID: preferredScreenID) else {
            return nil
        }

        let screen = resolvedScreen.screen
        let overlayFrame = frame(for: screen, panelSize: panelSize)

        return OverlayPlacementDiagnostics(
            targetScreenID: screenID(for: screen),
            targetScreenName: screen.localizedName,
            selectionSummary: resolvedScreen.selectionSummary,
            mode: placementMode(for: screen),
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            safeAreaInsets: screen.safeAreaInsets,
            overlayFrame: overlayFrame
        )
    }

    private static func frame(for screen: NSScreen, panelSize: NSSize) -> NSRect {
        let width = min(panelSize.width, screen.visibleFrame.width - 64)
        let height = panelSize.height
        let x = screen.frame.midX - (width / 2)

        let y: CGFloat
        switch placementMode(for: screen) {
        case .notch:
            y = screen.frame.maxY - height
        case .topBar:
            y = screen.visibleFrame.maxY - height - 18
        }

        return NSRect(x: x, y: y, width: width, height: height)
    }

    private static func resolveScreen(preferredScreenID: String?) -> (screen: NSScreen, selectionSummary: String)? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            return nil
        }

        if let preferredScreenID,
           let explicitScreen = screen(withID: preferredScreenID) {
            return (explicitScreen, "manual")
        }

        if preferredScreenID != nil {
            if let notchScreen = screens.first(where: isNotched) {
                return (notchScreen, "manual missing, auto fallback")
            }

            if let mainScreen = NSScreen.main {
                return (mainScreen, "manual missing, main fallback")
            }

            return (screens[0], "manual missing, first-display fallback")
        }

        if let notchScreen = screens.first(where: isNotched) {
            return (notchScreen, "automatic")
        }

        if let mainScreen = NSScreen.main {
            return (mainScreen, "automatic")
        }

        return (screens[0], "automatic")
    }

    private static func placementMode(for screen: NSScreen) -> OverlayPlacementMode {
        isNotched(screen) ? .notch : .topBar
    }

    private static func isNotched(_ screen: NSScreen) -> Bool {
        screen.safeAreaInsets.top > 0
            || screen.auxiliaryTopLeftArea?.isEmpty == false
            || screen.auxiliaryTopRightArea?.isEmpty == false
    }

    /// Returns a string that identifies the physical display backing `screen`
    /// stably across reconnects.
    ///
    /// Uses `CGDisplayCreateUUIDFromDisplayID` so the value survives the
    /// `CGDirectDisplayID` churn that happens on hotplug / sleep / arrangement
    /// changes — without this, a reassigned `CGDirectDisplayID` could silently
    /// route the overlay to a different physical monitor than the one the user
    /// picked. Falls back to a `localizedName + frame` composite when macOS
    /// can't issue a UUID (some AirPlay / virtual displays).
    static func screenID(for screen: NSScreen) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else {
            return fallbackScreenID(for: screen)
        }

        let displayID = number.uint32Value
        if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
           let cfString = CFUUIDCreateString(nil, uuid) {
            return cfString as String
        }

        return fallbackScreenID(for: screen)
    }

    /// Disambiguates identical displays (e.g. two AirPlay receivers with the
    /// same model name and resolution) by appending the arrangement origin.
    /// The origin is not stable across display rearrangement. If it changes,
    /// the preference remains unavailable until that display is reselected;
    /// it is not discarded automatically because a temporary disconnect must
    /// preserve the user's intent.
    private static func fallbackScreenID(for screen: NSScreen) -> String {
        let width = Int(screen.frame.width.rounded())
        let height = Int(screen.frame.height.rounded())
        let originX = Int(screen.frame.origin.x.rounded())
        let originY = Int(screen.frame.origin.y.rounded())
        return "fallback-\(screen.localizedName)-\(width)x\(height)@\(originX),\(originY)"
    }
}
