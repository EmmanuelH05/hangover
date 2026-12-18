import SwiftUI

/// Puts a row of the opened island's header in its band: in the middle of
/// the band, then lower by the header's drop (`IslandOpenedHeaderRules`).
/// The row keeps the band's height in the layout, and what reaches under
/// the band is drawn over the page's top gap.
///
/// Both of the island's header rows use it, the one beside a notch and the
/// one on a top bar, and Settings' picture of the island with them, which
/// keeps the three from drifting apart.
struct IslandOpenedHeaderPlacement: ViewModifier {
    let bandHeight: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(height: bandHeight)
            .offset(y: IslandOpenedHeaderRules.drop)
    }
}

extension View {
    func islandOpenedHeaderPlacement(bandHeight: CGFloat) -> some View {
        modifier(IslandOpenedHeaderPlacement(bandHeight: bandHeight))
    }
}
