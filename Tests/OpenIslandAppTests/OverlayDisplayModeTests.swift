import Testing
@testable import OpenIslandApp

struct OverlayDisplayModeTests {
    @Test
    func knownIDsParseToTheirModes() {
        let cases: [(String, OverlayDisplayMode)] = [
            ("every-screen", .everyScreen),
            ("active-screen", .activeScreen),
            ("automatic", .automatic),
        ]
        for (id, mode) in cases {
            #expect(OverlayDisplayMode(selectionID: id) == mode)
        }
    }

    @Test
    func unknownStringIsAPinnedDisplay() {
        let id = "7A4C9F42-40FD-4EB4-B189-27F55385629C"
        #expect(OverlayDisplayMode(selectionID: id) == .display(id))
    }

    @Test
    func pointerAndEveryScreenFlags() {
        #expect(OverlayDisplayMode.everyScreen.followsPointer)
        #expect(OverlayDisplayMode.activeScreen.followsPointer)
        #expect(!OverlayDisplayMode.automatic.followsPointer)
        #expect(!OverlayDisplayMode.display("x").followsPointer)

        #expect(OverlayDisplayMode.everyScreen.showsPillOnEveryScreen)
        #expect(!OverlayDisplayMode.activeScreen.showsPillOnEveryScreen)
        #expect(!OverlayDisplayMode.automatic.showsPillOnEveryScreen)
        #expect(!OverlayDisplayMode.display("x").showsPillOnEveryScreen)
    }

    @Test
    func restoredSelectionKeepsNewIDs() {
        #expect(
            OverlayDisplayPreferencePolicy.restoredSelectionID(from: OverlayDisplayOption.everyScreenID)
                == OverlayDisplayOption.everyScreenID
        )
        #expect(
            OverlayDisplayPreferencePolicy.restoredSelectionID(from: OverlayDisplayOption.activeScreenID)
                == OverlayDisplayOption.activeScreenID
        )
    }

    @Test
    func reconcileKeepsNewIDsWithoutAddingRows() {
        let builtIn = OverlayDisplayOption(id: "built-in", title: "Built-in Display")
        for id in [OverlayDisplayOption.everyScreenID, OverlayDisplayOption.activeScreenID] {
            let result = OverlayDisplayPreferencePolicy.reconcile(
                availableOptions: [builtIn],
                selectionID: id,
                rememberedSelectionTitle: "Old Title"
            )
            #expect(result.selectionID == id)
            #expect(result.selectionTitle == nil)
            #expect(result.displayOptions == [builtIn])
        }
    }

    @Test
    func reconcileStillAddsDimmedRowForMissingPinnedDisplay() {
        let builtIn = OverlayDisplayOption(id: "built-in", title: "Built-in Display")
        let result = OverlayDisplayPreferencePolicy.reconcile(
            availableOptions: [builtIn],
            selectionID: "gone",
            rememberedSelectionTitle: "External"
        )
        #expect(result.displayOptions.count == 2)
        #expect(result.displayOptions.last?.id == "gone")
        #expect(result.displayOptions.last?.isAvailable == false)
    }

    @Test
    func newFactsDefaultToEmpty() {
        let option = OverlayDisplayOption(id: "a", title: "A")
        #expect(option.hasNotch == false)
        #expect(option.pixelWidth == 0)
        #expect(option.pixelHeight == 0)
    }
}
