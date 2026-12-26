import SwiftUI

struct TagRow: View {
    let title: LocalizedStringKey
    /// A heading the user typed, shown as is instead of `title`.
    var verbatimTitle: String? = nil
    let tags: [TagCardData]
    var onTagSelected: ((TagCardData) -> Void)?
    /// Run 63: the tvOS band allots the heading this much less than its
    /// full 56 pt line box — the glyphs still render the whole box,
    /// top-aligned and unclipped — so the heading-to-card distance
    /// becomes a layout constant the focus engine's card-anchored
    /// park carries with it. 0 (every other host) renders exactly
    /// as before.
    var headingAllotmentTrim: CGFloat = 0
    /// Fork edit #8: reports a genre card taking focus, so the host can stand the card's own
    /// artwork in the focus hero's backdrop (Run 29). Nil for every other host.
    var onTagFocused: ((TagCardData) -> Void)?

    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            (verbatimTitle.map { Text(verbatim: $0) } ?? Text(title))
                .font(.title3)
                .fontWeight(.semibold)
                .padding(.horizontal, metrics.rowInset)
                .frame(height: 56 - headingAllotmentTrim, alignment: .top)

            RowScrollView(leading: metrics.rowInset, trailing: metrics.rowInset,
                          vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    ForEach(tags) { tag in
                        GenreCard(data: tag, onFocused: onTagFocused.map { report in { report(tag) } }) {
                            onTagSelected?(tag)
                        }
                    }
                }
            }
            .focusSectionCompat()
        }
    }
}

struct TagCardData: Identifiable, Sendable {
    let id: String
    let name: String
    let backdropURL: URL?
    /// The same artwork at full-bleed width, for the focus hero's backdrop (fork edit #8,
    /// Run 29): the tile's `wideCard` fetch is 960 px, which reads soft stretched across
    /// a TV. Nil when the tile has no artwork at all. A `var`, not a `let`: a constant
    /// with a default value is left out of the memberwise initializer entirely, so the
    /// one construction that passes it would not compile (found by the Run 29 tvOS build).
    var heroBackdropURL: URL? = nil
}

struct GenreCard: View {
    let data: TagCardData
    /// Fork edit #8: called when this card takes focus (see `TagRow.onTagFocused`).
    var onFocused: (() -> Void)? = nil
    let action: () -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass

    var body: some View {
        ArtworkTile(
            title: data.name,
            artworkURL: data.backdropURL,
            size: LayoutMetrics.current(hSizeClass)
                .tileSize(cardScale: dependencies.appearancePreferences.cardScale),
            onFocusChange: { gained in if gained { onFocused?() } },
            action: action
        ) {
            ArtworkTileSurface()
        }
    }
}
