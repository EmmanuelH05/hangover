import Testing
import SwiftUI
import OpenIslandCore
@testable import OpenIslandApp

struct IslandDesignPaletteTests {
    private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255.0, green: g / 255.0, blue: b / 255.0)
    }

    @Test func neutralsHaveTheRuledValues() {
        #expect(IslandDesignPalette.Neutral.live == rgb(244, 244, 245))
        #expect(IslandDesignPalette.Neutral.rest == rgb(161, 161, 166))
        #expect(IslandDesignPalette.Neutral.done == rgb(142, 142, 147))
    }

    /// Each status by its ruled value, read the way the app reads it:
    /// working is the live white, finished the done gray, and both kinds of
    /// waiting the one pink.
    @Test func statusColorsHaveTheRuledValues() {
        #expect(IslandDesignPalette.Status.tint(for: .running) == rgb(244, 244, 245))
        #expect(IslandDesignPalette.Status.tint(for: .completed) == rgb(142, 142, 147))
        #expect(IslandDesignPalette.Status.tint(for: .waitingForApproval) == rgb(244, 164, 164))
        #expect(IslandDesignPalette.Status.tint(for: .waitingForAnswer) == rgb(244, 164, 164))
        #expect(IslandDesignPalette.Status.waitingAggregate == rgb(231, 167, 98))
    }
}
