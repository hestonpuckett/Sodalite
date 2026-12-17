import SwiftUI

/// Standing fork edit #8 (PuckFlix, added 2026-12-16 at Heston's direction; layout reworked
/// the same day after his first test): the focus-driven backdrop hero on the tvOS browse
/// screens. While the viewer moves through the Home rows or a library grid, the focused item's
/// backdrop becomes an ambient blend behind the whole screen and a short info block (logo or
/// title, facts, overview) stands in clear space of its own — on Home in the dedicated hero
/// zone above the one-row band, in a grid in the fixed slot above the cards — the way the TV
/// apps he pointed at present their home screens. tvOS only: both views render nothing on iOS,
/// so the phone's browsing is untouched. Focus itself never waits on any of this — the views
/// only READ the item that already holds focus, settle it through a short debounce so fast
/// scrolling does not thrash image loads, and paint from the shared `ImageCache` once the art
/// is decoded.

/// The full-screen backdrop layer, an ambient blend of the settled item's Backdrop image (the
/// image service already falls back to the parent series backdrop for an episode), crossfading
/// over ~0.45 s when focus settles on a different item. Each layer is the image twice: underneath,
/// the image itself blurred past recognition and grown past the screen's edges, a calm field of
/// the backdrop's own colours; above it, the sharp image feathered into that field over the top
/// right — one gradient's alpha multiplied by another's, so no seam shows where the photograph
/// ends. The info block reads over the calm left of the field, which is what keeps it legible
/// without a scrim; the one gradient left is a gentle darkening at the foot of the screen for
/// the row titles and card captions. An item with no backdrop falls back to its poster as the
/// field alone, the way the poster fallback has always been a blurred field; an item with no
/// art at all fades the layer out to the app's own background. Never a blank or broken frame: a
/// backdrop that fails to load simply leaves the previous one up.
struct FocusHeroBackdrop: View {
    /// The item that currently holds focus (raw, undebounced). Nil clears the layer.
    let item: JellyfinItem?

    @Environment(\.dependencies) private var dependencies

    private struct Layer: Identifiable {
        let id = UUID()
        let key: String
        let image: PlatformImage
        /// True when the image is a real backdrop, so it also paints the sharp feathered
        /// layer. A poster-only item has no sharp layer: its blurred field is the whole
        /// treatment.
        let hasSharp: Bool
    }

    @State private var layers: [Layer] = []

    var body: some View {
        #if os(tvOS)
        ZStack {
            ForEach(layers) { layer in
                layerView(layer)
                    .transition(.opacity)
            }
            bandGradient
                .opacity(layers.isEmpty ? 0 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .allowsHitTesting(false)
        .task(id: item?.originKey) { await settle() }
        #else
        EmptyView()
        #endif
    }

    #if os(tvOS)
    /// One backdrop, twice: the ambient field and, for a real backdrop, the sharp art
    /// feathered over its top right. Composited as one group so the crossfade fades the
    /// finished blend, never its two halves separately.
    private func layerView(_ layer: Layer) -> some View {
        ZStack {
            Image(platformImage: layer.image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .blur(radius: 55)
                .scaleEffect(1.25)
            if layer.hasSharp {
                Image(platformImage: layer.image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .mask { sharpMask }
            }
        }
        .compositingGroup()
    }

    /// The sharp layer's feather: opaque over the top right (roughly the right two thirds and
    /// the top three fifths), dissolving leftwards across the middle of the screen and downwards
    /// past it. The horizontal gradient carries the left feather; masked by the vertical one,
    /// the two alphas multiply, so the corner where they meet is the softest of all.
    private var sharpMask: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.18),
                .init(color: .white, location: 0.55),
                .init(color: .white, location: 1)
            ],
            startPoint: .leading, endPoint: .trailing
        )
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: 0.35),
                    .init(color: .clear, location: 0.75),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
    }

    /// The one gradient the rows still get: a gentle darkening across the lower third of the
    /// screen, so row titles and card captions stay legible over a bright field.
    private var bandGradient: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.5), location: 0),
                .init(color: .black.opacity(0), location: 0.35)
            ],
            startPoint: .bottom, endPoint: .top
        )
    }

    /// Debounced settle: 200 ms of stillness before anything loads, so a fast scroll across a
    /// row costs no requests. The `.task(id:)` cancellation does the debouncing — every focus
    /// move restarts this task and kills the previous one wherever it had got to.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        guard let item else {
            withAnimation(.easeInOut(duration: 0.45)) { layers = [] }
            return
        }
        let key = item.originKey
        guard layers.last?.key != key else { return }
        let service = dependencies.jellyfinImageService
        // backdropURL already walks episode -> parent series backdrop (ParentBackdrop tags).
        let backdropURL = service.backdropURL(for: item, maxWidth: ImageWidth.fullBleed)
        let posterURL = backdropURL == nil ? service.posterURL(for: item, maxWidth: 1280) : nil
        guard let url = backdropURL ?? posterURL else {
            withAnimation(.easeInOut(duration: 0.45)) { layers = [] }
            return
        }
        if ImageCache.shared.image(for: url) == nil {
            await ImageCache.prefetch([url], auth: ImageAuth.snapshot(dependencies.sessionRegistry))
        }
        guard !Task.isCancelled else { return }
        // A failed load keeps the previous layer rather than flashing to the bare background.
        guard let image = ImageCache.shared.image(for: url) else { return }
        withAnimation(.easeInOut(duration: 0.45)) {
            layers.append(Layer(key: key, image: image, hasSharp: backdropURL != nil))
            if layers.count > 2 { layers.removeFirst(layers.count - 2) }
        }
    }
    #endif
}

/// The hero's info block: the item's Logo image (the series' logo for an episode or a season)
/// or its title in large bold text when it has no logo, an episode/season line where one
/// applies, the shared metadata row (year · runtime · rating · star score, with the S/E token
/// appended for episodes), and the overview cut to three lines. Elements the item does not
/// carry are simply left out. A spoiler-veiled item keeps its veil: the title goes through the
/// spoiler policy and a veiled overview is not shown.
struct FocusHeroInfo: View {
    /// The item that currently holds focus (raw, undebounced).
    let item: JellyfinItem?
    /// False while focus sits outside the browse rows (Home's banner, the shell chrome). The
    /// block then fades out after a short delay that outlasts the transient nils focus passes
    /// through between rows, so moving between rows never flickers it.
    var isActive: Bool = true

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    @State private var settled: JellyfinItem?
    @State private var recentlyActive = true
    /// The logo owner whose request already failed once, so the text title takes the slot
    /// instead of the request being retried on every redraw.
    @State private var logoFailedFor: String?

    var body: some View {
        #if os(tvOS)
        Group {
            if let settled, recentlyActive {
                infoBlock(for: settled)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: settled?.originKey)
        .animation(.easeInOut(duration: 0.3), value: recentlyActive)
        .allowsHitTesting(false)
        .task(id: item?.originKey) { await settleItem() }
        .task(id: isActive) { await updateActivity() }
        #else
        EmptyView()
        #endif
    }

    #if os(tvOS)
    private func settleItem() async {
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        settled = item
    }

    private func updateActivity() async {
        if isActive {
            recentlyActive = true
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        recentlyActive = false
    }

    private func infoBlock(for item: JellyfinItem) -> some View {
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        return VStack(alignment: .leading, spacing: 14) {
            logoOrTitle(for: item, policy: policy)
            if let subLine = subLine(for: item, policy: policy) {
                Text(subLine)
                    .font(.title3)
                    .fontWeight(.semibold)
            }
            ItemMetadataRow(item: item, extras: metaExtras(for: item))
            if let overview = item.overview, !overview.isEmpty,
               !policy.isHidden(item, surface: .text) {
                Text(overview)
                    .font(.body)
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineLimit(3)
                    .frame(maxWidth: 780, alignment: .leading)
            }
        }
    }

    /// The S/E token rides at the end of the shared metadata row (its extras slot).
    private func metaExtras(for item: JellyfinItem) -> [AnyView] {
        guard item.type == .episode else { return [] }
        let token = EpisodeMetadataFormatter.seasonEpisode(
            season: item.parentIndexNumber, episode: item.indexNumber
        )
        return token.isEmpty ? [] : [AnyView(Text(token))]
    }

    /// Under the logo: an episode's own name (spoiler-safe), or a season's name under its
    /// series' mark. Nothing for a movie or a series itself.
    private func subLine(for item: JellyfinItem, policy: SpoilerPolicy) -> String? {
        switch item.type {
        case .episode: return policy.displayName(of: item)
        case .season: return item.seriesName != nil ? item.name : nil
        default: return nil
        }
    }

    /// The title the logo stands for: the series name for an episode or a season, the item's
    /// own (spoiler-safe) name otherwise.
    private func titleText(for item: JellyfinItem, policy: SpoilerPolicy) -> String {
        if item.type == .episode || item.type == .season {
            return item.seriesName ?? policy.displayName(of: item)
        }
        return policy.displayName(of: item)
    }

    /// Logo when the item (or its series) has one and logos are enabled, the text title
    /// otherwise. The slot's height is fixed so a late logo cannot move the lines below it,
    /// and the mark itself is capped — at most ~116 pt tall and ~45 % of the 1920 pt screen
    /// wide, aspect preserved — so a wide mark (a Die Hard) can never sprawl across the hero
    /// the way an uncapped one did over the library cards. Whether THIS item owns a logo is
    /// known from its snapshot (the row field set carries ImageTags), so a logo-less title
    /// paints its text at once; only an episode's series logo is genuinely unknown from the
    /// snapshot, and it resolves through the tagless logo URL the detail pages use, swapping
    /// to the text title if the server answers 404.
    @ViewBuilder
    private func logoOrTitle(for item: JellyfinItem, policy: SpoilerPolicy) -> some View {
        let logoOwnerID = (item.type == .episode || item.type == .season)
            ? (item.seriesId ?? item.id) : item.id
        let ownLogoKnownAbsent = item.imageTags != nil && item.imageTags?.logo == nil
            && logoOwnerID == item.id
        let showsLogo = dependencies.appearancePreferences.showContentLogos
            && !ownLogoKnownAbsent
            && logoFailedFor != logoOwnerID
        ZStack(alignment: .bottomLeading) {
            if showsLogo {
                AsyncCachedImage(
                    url: dependencies.jellyfinImageService.imageURL(
                        itemID: logoOwnerID, serverID: item.serverID,
                        imageType: .logo, maxWidth: 1000, maxHeight: 400
                    ),
                    onLoadFailed: { if $0 { logoFailedFor = logoOwnerID } }
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 860, maxHeight: 116, alignment: .leading)
                } placeholder: {
                    Color.clear
                }
            } else {
                Text(titleText(for: item, policy: policy))
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 116, maxHeight: 116, alignment: .bottomLeading)
    }
    #endif
}
