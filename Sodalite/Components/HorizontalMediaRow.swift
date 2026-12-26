import SwiftUI

struct HorizontalMediaRow: View {
    let title: LocalizedStringKey
    /// Rendered verbatim instead of `title` for per-library rows whose heading is a runtime string, not a localization key.
    var verbatimTitle: String? = nil
    let items: [JellyfinItem]
    let imageURLProvider: (JellyfinItem) -> URL?
    /// Per-item fallback image tried when the primary fails (e.g. series Thumb to backdrop/still).
    var fallbackURLProvider: ((JellyfinItem) -> URL?)? = nil
    var onItemSelected: ((JellyfinItem) -> Void)?
    var cardStyle: MediaCardStyle = .poster
    /// Sodalite#66. The row paints show-level art rather than each item's own still, so the cards
    /// skip the spoiler blur (Continue Watching set to Backdrop or Thumb).
    var showsSeriesArtwork: Bool = false
    /// Per-card server chip (Sodalite#85).
    var itemLabel: ((JellyfinItem) -> String?)? = nil
    /// Set on a capped row: a trailing card that opens the full list.
    var onShowAll: (() -> Void)? = nil
    /// Overrides the tier's row inset so the row can line up with a host screen that insets differently.
    var inset: CGFloat? = nil
    /// Home's landscape top-padding override (Run 58, P2): the tvOS band
    /// passes 12 when this row's `cardStyle` is `.landscape`, so a
    /// landscape row's heading sits 8 pt closer to its cards; nil
    /// (every other host, and poster and square rows everywhere) keeps
    /// the tier's full padding.
    var scrollerTopPadding: CGFloat? = nil
    /// Run 63: the tvOS band allots the heading this much less than its
    /// full 56 pt line box — the glyphs still render the whole box,
    /// top-aligned and unclipped — so the heading-to-card distance
    /// becomes a layout constant the focus engine's card-anchored
    /// park carries with it (the park guarantees the card, and the
    /// heading rides a fixed distance above it). 0 (every other
    /// host) renders exactly as before.
    var headingAllotmentTrim: CGFloat = 0
    /// Fork edit #8: reports the card that takes focus, for the tvOS focus hero. Nil (every
    /// other host, detail pages included) leaves the row exactly as it was.
    var onItemFocused: ((JellyfinItem) -> Void)? = nil

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    private var rowInset: CGFloat { inset ?? metrics.rowInset }
    /// With the sidebar beside the content (Sodalite#140) the rail and its gap ARE the left margin.
    /// `inset` overrides the tier but not the shell: a host screen that insets differently still
    /// has to start where every other row on the same TV starts.
    private var leadingInset: CGFloat {
        shellPaysLeading ? metrics.rowLeading(shellPaysLeading: true) : rowInset
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if let verbatimTitle {
                    Text(verbatimTitle)
                } else {
                    Text(title)
                }
            }
            .font(.title3)
            .fontWeight(.semibold)
            .padding(.leading, leadingInset)
            .padding(.trailing, rowInset)
            .frame(height: 56 - headingAllotmentTrim, alignment: .top)

            RowScrollView(leading: leadingInset, trailing: rowInset,
                          vertical: metrics.rowVerticalPadding,
                          verticalTop: scrollerTopPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    // Per server: two servers can carry the same id, and a repeated identity draws a blank card.
                    ForEach(items, id: \.originKey) { item in
                        FocusableCard(opensMenuOnHold: true, action: { onItemSelected?(item) }, onFocusChange: { gained in
                            if gained { onItemFocused?(item) }
                        }) { isFocused in
                            MediaCard(
                                item: item,
                                imageURL: imageURLProvider(item),
                                fallbackURL: fallbackURLProvider?(item),
                                style: cardStyle,
                                isFocused: isFocused,
                                showsSeriesArtwork: showsSeriesArtwork,
                                serverLabel: itemLabel?(item)
                            )
                        }
                        .mediaContextMenu(for: item) { onItemSelected?($0) }
                    }
                    if let onShowAll {
                        FocusableCard(action: onShowAll, exposesButtonSemantics: true) { isFocused in
                            ShowAllCard(style: cardStyle, isFocused: isFocused)
                        }
                    }
                }
            }
            // A row is its own focus section so vertical navigation can reach it from any column (#80).
            .focusSectionCompat()
            .enrichesPosterBadges(items)
        }
    }
}
