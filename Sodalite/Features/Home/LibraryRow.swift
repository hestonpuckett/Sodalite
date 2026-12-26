import SwiftUI

/// "My Media" row: one tile per video library, opening it in the shared FilteredGridView.
struct LibraryRow: View {
    let titleKey: LocalizedStringKey
    /// A heading the user typed, shown as is instead of `titleKey`.
    var verbatimTitle: String? = nil
    let libraries: [JellyfinLibrary]
    /// A suffix for the tile name, the server's when two servers share a library name (Sodalite#85).
    var label: (JellyfinLibrary) -> String? = { _ in nil }
    let onSelect: (JellyfinLibrary) -> Void
    /// Run 63: the tvOS band allots the heading this much less than its
    /// full 56 pt line box — the glyphs still render the whole box,
    /// top-aligned and unclipped — so the heading-to-card distance
    /// becomes a layout constant the focus engine's card-anchored
    /// park carries with it. 0 (every other host) renders exactly
    /// as before.
    var headingAllotmentTrim: CGFloat = 0
    /// Fork edit #8: reports a library tile taking focus, so the host can stand the library's
    /// own artwork in the focus hero's backdrop (Run 29). Nil for every other host.
    var onLibraryFocused: ((JellyfinLibrary) -> Void)? = nil

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            (verbatimTitle.map { Text(verbatim: $0) } ?? Text(titleKey))
                .font(.title3)
                .fontWeight(.semibold)
                .padding(.leading, metrics.rowLeading(shellPaysLeading: shellPaysLeading))
                .padding(.trailing, metrics.rowInset)
                .frame(height: 56 - headingAllotmentTrim, alignment: .top)

            RowScrollView(
                leading: metrics.rowLeading(shellPaysLeading: shellPaysLeading),
                trailing: metrics.rowInset,
                vertical: metrics.rowVerticalPadding
            ) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    ForEach(libraries, id: \.originKey) { library in
                        LibraryTile(library: library, label: label(library),
                                    onFocused: onLibraryFocused.map { report in { report(library) } }) {
                            onSelect(library)
                        }
                    }
                }
            }
            .focusSectionCompat()
        }
    }
}

private struct LibraryTile: View {
    let library: JellyfinLibrary
    let label: String?
    /// Fork edit #8: called when this tile takes focus (see `LibraryRow.onLibraryFocused`).
    var onFocused: (() -> Void)? = nil
    let action: () -> Void

    /// The server is in the corner badge, so the name stays the library's own.
    private var name: String { library.name }

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    // The shared 16:9 tile size (see LayoutMetrics.landscapeSize).
    private var size: CGSize {
        LayoutMetrics.current(hSizeClass)
            .tileSize(cardScale: dependencies.appearancePreferences.cardScale)
    }

    /// Off by default, because a library image nearly always has the library's own name burnt into
    /// it and drawing ours on top reads as two captions on one tile. A viewer whose images carry no
    /// text turns it on and gets the name in the app's own font, like the Genres row below
    /// (Sodalite#84).
    private var drawsNameOverArtwork: Bool {
        dependencies.appearancePreferences.showLibraryNames
    }

    var body: some View {
        ArtworkTile(
            title: drawsNameOverArtwork ? name : nil,
            artworkURL: dependencies.jellyfinImageService.libraryArtworkURL(for: library),
            size: size,
            serverBadge: label,
            onFocusChange: { gained in if gained { onFocused?() } },
            action: action
        ) {
            ZStack {
                ArtworkTileSurface()

                // The icon sits in the corner rather than above the name, which on a compact tile
                // would overlap it.
                Image(systemName: symbol(for: library))
                    .font(.system(size: size.height * 0.22))
                    .foregroundStyle(.tint)
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                // Only when the tile above is unlabelled, else ArtworkTile draws a second copy of
                // the name right on top of this one.
                if !drawsNameOverArtwork {
                    ArtworkTileLabel(title: name)
                }
            }
        }
        .accessibilityLabel([library.name, label].compactMap { $0 }.joined(separator: ", "))
    }

    private func symbol(for library: JellyfinLibrary) -> String {
        switch MyMediaLibraries.aggregateType(library) {
        case .movie: return HomeRowType.allMovies.systemImage
        case .series: return HomeRowType.allSeries.systemImage
        default: break
        }
        return switch library.libraryType {
        case .movies: "film"
        case .tvshows: "tv"
        case .homevideos: "video"
        case .boxsets: "square.stack"
        case .playlists: "list.bullet"
        default: "rectangle.stack"
        }
    }
}
