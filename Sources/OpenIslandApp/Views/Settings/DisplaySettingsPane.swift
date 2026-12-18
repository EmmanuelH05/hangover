import SwiftUI

// MARK: - Display

struct DisplaySettingsPane: View {
    var model: AppModel

    @Environment(\.hangoverAccent) private var accent

    private var lang: LanguageManager { model.lang }

    private var currentScreenText: String? {
        guard let diag = model.overlayPlacementDiagnostics else { return nil }
        if let count = Self.showsDisplayCount(
            mode: OverlayDisplayMode(selectionID: model.overlayDisplaySelectionID),
            options: model.overlayDisplayOptions
        ) {
            return lang.t("settings.display.displayCount", count)
        }
        return diag.targetScreenName
    }

    /// The number of displays the Current Screen line reports: the available
    /// displays when the mode is Every screen and more than one is available,
    /// otherwise nil, which means the line shows the screen's name.
    static func showsDisplayCount(mode: OverlayDisplayMode, options: [OverlayDisplayOption]) -> Int? {
        let availableCount = options.filter(\.isAvailable).count
        return mode == .everyScreen && availableCount > 1 ? availableCount : nil
    }

    var body: some View {
        ScrollViewReader { proxy in
        Form {
            Section {
                row(
                    id: OverlayDisplayOption.everyScreenID,
                    symbol: "rectangle.on.rectangle",
                    title: lang.t("settings.display.everyScreen"),
                    line: lang.t("settings.display.everyScreen.note"),
                    isAvailable: true
                )
                .settingsAnchor("display.everyScreen")

                row(
                    id: OverlayDisplayOption.activeScreenID,
                    symbol: "cursorarrow",
                    title: lang.t("settings.display.activeScreen"),
                    line: lang.t("settings.display.activeScreen.note"),
                    isAvailable: true
                )
                .settingsAnchor("display.activeScreen")

                row(
                    id: OverlayDisplayOption.automaticID,
                    symbol: "a.square",
                    title: lang.t("settings.general.automatic"),
                    line: lang.t("settings.display.automatic.note"),
                    isAvailable: true
                )

                ForEach(model.overlayDisplayOptions) { option in
                    row(
                        id: option.id,
                        symbol: "display",
                        title: option.title,
                        line: line(for: option),
                        isAvailable: option.isAvailable
                    )
                }
            } header: {
                Text(lang.t("settings.display.monitor"))
                    .settingsAnchor("display.position")
            }

            if let currentScreen = currentScreenText, let diag = model.overlayPlacementDiagnostics {
                Section(lang.t("settings.display.diagnostics")) {
                    LabeledContent(lang.t("settings.display.currentScreen"), value: currentScreen)
                    LabeledContent(lang.t("settings.display.layoutMode"), value: diag.modeDescription)
                }
            }
        }
        .settingsScrollsToJump(proxy)
        .formStyle(.grouped)
        .navigationTitle(lang.t("settings.tab.display"))
        }
    }

    private func line(for option: OverlayDisplayOption) -> String {
        guard option.isAvailable else { return lang.t("settings.display.row.unplugged") }
        let key = option.hasNotch ? "settings.display.row.notch" : "settings.display.row.noNotch"
        return lang.t(key, option.pixelWidth, option.pixelHeight)
    }

    private func row(
        id: String,
        symbol: String,
        title: String,
        line: String,
        isAvailable: Bool
    ) -> some View {
        let chosen = model.overlayDisplaySelectionID == id
        let ring = accent.highlight(V6Palette.paper)
        return Button {
            model.overlayDisplaySelectionID = id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if chosen {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(ring)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(ring, lineWidth: chosen ? 1.5 : 0)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : 0.5)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
