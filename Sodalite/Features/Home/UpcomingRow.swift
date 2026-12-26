import SwiftUI

/// The Upcoming row (Sodalite#198). Its own row rather than `HorizontalMediaRow`: nothing on these
/// cards can be played, marked or rated yet, so the card menu and the poster badge enrichment that
/// row brings would only offer actions on an episode that does not exist.
struct UpcomingRow: View {
    let items: [JellyfinItem]
    let imageURLProvider: (JellyfinItem) -> URL?
    let onItemSelected: (JellyfinItem) -> Void
    var itemLabel: ((JellyfinItem) -> String?)? = nil
    /// A heading the user typed, shown as is instead of the row type's title.
    var verbatimTitle: String? = nil
    /// Home's landscape top-padding override (Run 58, P2): the tvOS band
    /// passes 12, so this landscape row's heading sits 8 pt closer to
    /// its cards; nil (every other host) keeps the tier's full padding.
    /// Only the top end is overridden — the bottom keeps the full
    /// value, where the focus lift's reach is larger and buys the
    /// heading nothing.
    var scrollerTopPadding: CGFloat? = nil
    /// Run 63: the tvOS band allots the heading this much less than its
    /// full 56 pt line box — the glyphs still render the whole box,
    /// top-aligned and unclipped — so the heading-to-card distance
    /// becomes a layout constant the focus engine's card-anchored
    /// park carries with it. 0 (every other host) renders exactly
    /// as before.
    var headingAllotmentTrim: CGFloat = 0
    /// Fork edit #8: reports the card that takes focus, for the tvOS focus hero.
    var onItemFocused: ((JellyfinItem) -> Void)? = nil

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    @Environment(\.locale) private var locale
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    private var leadingInset: CGFloat {
        shellPaysLeading ? metrics.rowLeading(shellPaysLeading: true) : metrics.rowInset
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            (verbatimTitle.map { Text(verbatim: $0) } ?? Text(HomeRowType.upcoming.localizedTitle))
                .font(.title3)
                .fontWeight(.semibold)
                .padding(.leading, leadingInset)
                .padding(.trailing, metrics.rowInset)
                .frame(height: 56 - headingAllotmentTrim, alignment: .top)

            RowScrollView(leading: leadingInset, trailing: metrics.rowInset,
                          vertical: metrics.rowVerticalPadding,
                          verticalTop: scrollerTopPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    ForEach(items, id: \.originKey) { item in
                        FocusableCard(action: { onItemSelected(item) }, onFocusChange: { gained in
                            if gained { onItemFocused?(item) }
                        }) { isFocused in
                            UpcomingCard(
                                item: item,
                                imageURL: imageURLProvider(item),
                                badge: HomeUpcoming.badge(
                                    for: item.premiereDate, now: Date(), calendar: .current, locale: locale
                                ),
                                isFocused: isFocused,
                                serverLabel: itemLabel?(item)
                            )
                        }
                    }
                }
            }
            .focusSectionCompat()
        }
    }
}

/// Landscape card with the show's art, its name, the episode number and when it airs.
struct UpcomingCard: View {
    let item: JellyfinItem
    let imageURL: URL?
    let badge: String?
    let isFocused: Bool
    let serverLabel: String?

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass

    private var scale: CGFloat { dependencies.appearancePreferences.cardScale }
    private var cardSize: CGSize {
        let base = LayoutMetrics.current(hSizeClass).size(for: .landscape)
        return CGSize(width: base.width * scale, height: base.height * scale)
    }
    private var badgeFontSize: CGFloat {
        PosterBadgeMetrics.fontSize(posterWidth: LayoutMetrics.current(hSizeClass).posterSize.width, scale: scale)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            artwork
            VStack(alignment: .leading, spacing: 2) {
                Text(item.seriesName ?? item.name)
                    .font(.caption)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: cardSize.width)
        .accessibilityElement(children: .combine)
        .accessibilityValue(badge ?? "")
    }

    /// Number only: the title of an episode nobody has seen is exactly what the spoiler settings
    /// exist to hold back.
    private var subtitle: String {
        if let serverLabel { return serverLabel }
        let token = EpisodeMetadataFormatter.seasonEpisode(season: item.parentIndexNumber, episode: item.indexNumber)
        return token.isEmpty ? " " : token
    }

    private var artwork: some View {
        AsyncCachedImage(url: imageURL, fallbackURL: nil) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Rectangle()
                    .fill(Color.Theme.surface)
                Image(systemName: "calendar")
                    .font(.system(size: 40))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .contentShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .overlay(alignment: .bottomTrailing) {
            if let badge {
                PosterBadgePills(pills: [badge], fontSize: badgeFontSize)
            }
        }
        .overlay(
            MediaFocusRing(cornerRadius: ArtworkCorner.radius, isFocused: isFocused)
        )
    }
}
