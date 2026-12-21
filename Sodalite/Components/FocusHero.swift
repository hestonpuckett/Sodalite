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
/// over 0.35 s when focus settles on a different item (Run 38: the hop's shared clock). Each layer is the image twice: underneath,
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
    /// A Trakt catalog entry that holds focus (Run 29): a title the server does not have,
    /// whose art is Trakt's own fanart, with its poster as the field-only fallback — the
    /// same two shapes a library item takes. Only read when `item` is nil.
    var catalog: TraktListItem? = nil
    /// Landscape artwork standing in for a focused browse tile that is not a title at all
    /// (a genre, provider or library tile, Run 29): the tile's own art under the same
    /// ambient treatment, sharp layer included. Only read when both are nil.
    var artworkURL: URL? = nil
    /// Fork edit #8 (Run 58, P4): the index of the Home section focus
    /// currently sits in, passed by Home so `settle()` can tell a row
    /// change from a move within the row and pick its hold accordingly.
    /// Nil — the library grid mounts this view without one — means no
    /// row concept: every settle takes the long hold, exactly as
    /// before Run 58.
    var rowKey: Int? = nil

    @Environment(\.dependencies) private var dependencies

    /// How far right the sharp layer sits (Run 29, Heston's measure: about ten inches on
    /// his 75-inch TV, of the 1920 pt layout). The masked sharp view translates whole —
    /// art and feather together, nothing further cropped — and the blurred field, which
    /// is full-frame underneath either way, fills the wider calm the shift leaves on the
    /// left for the info block.
    private static var sharpShift: CGFloat { 290 }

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

    /// The row key of the last settle this view completed (Run 58, P4).
    /// Written only by `settle()` itself, after its sleep, beside the
    /// `layers` writes; read only at the next settle's start to pick
    /// the hold. No layout, focus or scroll path ever reads it.
    @State private var lastSettledRowKey: Int? = nil

    var body: some View {
        #if os(tvOS)
        ZStack {
            ForEach(layers) { layer in
                layerView(layer)
            }
            bandGradient
                .opacity(layers.isEmpty ? 0 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .allowsHitTesting(false)
        .task(id: settleKey) { await settle() }
        #else
        EmptyView()
        #endif
    }

    #if os(tvOS)
    /// Which source the settle works on, in priority order: a library item, then a Trakt
    /// catalog entry, then a browse tile's artwork. The hosts keep only one set at a time;
    /// the order just keeps a transient overlap from painting the wrong hero.
    private var settleKey: String {
        if let item { return "item:\(item.originKey)" }
        if let catalog { return "catalog:\(catalog.id)" }
        if let artworkURL { return "art:\(artworkURL.absoluteString)" }
        return "none"
    }

    /// One backdrop, twice: the ambient field and, for a real backdrop, the sharp art
    /// feathered over its top right. Composited as one group so the blend swaps as one
    /// finished picture, never its two halves separately. (Run 38: the opacity
    /// transition Run 36 removed is restored, driven by settle()'s withAnimation on
    /// the hop's shared 0.35 clock.)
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
                    // The Run 29 rebalance: the masked sharp view — art and feather as
                    // one piece — sits `sharpShift` further right, so the subject stands
                    // clear of the text and the calm field widens by the same amount.
                    .offset(x: Self.sharpShift)
            }
        }
        .compositingGroup()
        .transition(.opacity)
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

    /// Debounced settle: 650 ms of stillness before anything loads, so a fast scroll across a
    /// row costs no requests. The `.task(id:)` cancellation does the debouncing — every focus
    /// move restarts this task and kills the previous one wherever it had got to.
    /// Run 31 raised the hold from 200 ms: at 200 ms the pauses in ordinary left-right
    /// browsing kept tripping the settle, so mid-scroll the layer repeatedly loaded and
    /// crossfaded a new full-screen blend — two full-screen radius-55 blurred
    /// compositing groups for 0.45 s, plus the prefetch and decode — against the card
    /// focus and scroll animations, and the row hitched. At 350 ms the backdrop only
    /// repaints once focus has genuinely rested; at rest nothing changes.
    /// Run 50 raised the hold from 350 ms to 650 ms as a fade-timing test: Run 49
    /// removed the band's manual scroll pin and the scroll jitter went with it, but
    /// a small unsmoothness remained at the very end of the scroll transition, and
    /// at 350 ms the crossfade's opening frames land exactly as the ~0.35 s glide
    /// ends. At 650 ms the fade runs ~650–1000 ms, clear of the glide. The scrim
    /// settle below shares this clock and moved with it.
    /// Run 58 (P4): the hold is chosen per settle, by row. Home passes
    /// the focused section's index as `rowKey`; a settle whose row
    /// matches the last settled row — a left/right move within the
    /// row — holds only 120 ms: there is no vertical glide for the
    /// crossfade to fight on a horizontal hop, 120 sits below Run 31's
    /// 200 ms trip point and under a fast run's inter-press interval
    /// (so a run still cancels every task and only the resting title
    /// loads), and same-row art is usually already in the
    /// prefetch-warmed cache. A row change, the first settle, and a
    /// nil row key keep the 650 ms hold exactly as Run 50 set it. The
    /// bookkeeping (`lastSettledRowKey`) is written only here, after
    /// the sleep, beside the `layers` writes — a timing decision
    /// inside the settle task; nothing in layout, focus or scroll
    /// reads it. The scrim settle in `FocusHeroInfo` runs the
    /// identical rule on the identical values, per Run 50's pairing.
    private func settle() async {
        // Run 58 (P4): pick the hold before sleeping — same row as the
        // last settle takes the short hold; anything else the long one.
        let row = rowKey
        let hold: Duration = row != nil && row == lastSettledRowKey
            ? .milliseconds(120) : .milliseconds(650)
        try? await Task.sleep(for: hold)
        guard !Task.isCancelled else { return }
        lastSettledRowKey = row
        let key = settleKey
        // Resolve the focused source's art: a real backdrop paints the sharp layer over
        // the field; a poster alone is the field only, for a library item and a Trakt
        // entry alike. No art from any source clears the layer to the app's background.
        let service = dependencies.jellyfinImageService
        let url: URL?
        let hasSharp: Bool
        if let item {
            // backdropURL already walks episode -> parent series backdrop (ParentBackdrop tags).
            let backdropURL = service.backdropURL(for: item, maxWidth: ImageWidth.fullBleed)
            url = backdropURL ?? service.posterURL(for: item, maxWidth: 1280)
            hasSharp = backdropURL != nil
        } else if let catalog {
            url = catalog.backdropURL ?? catalog.posterURL
            hasSharp = catalog.backdropURL != nil
        } else if let artworkURL {
            url = artworkURL
            hasSharp = true
        } else {
            url = nil
            hasSharp = false
        }
        guard let url else {
            withAnimation(.easeInOut(duration: 0.35)) { layers = [] }
            return
        }
        guard layers.last?.key != key else { return }
        if ImageCache.shared.image(for: url) == nil {
            // Retry the warm-up instead of trusting a single pass (Run 28). Every surface
            // that reliably shows art loads through AsyncCachedImage's multi-attempt
            // ladder; this settle used to make exactly one prefetch pass, and
            // `prefetchOne` treats a truncated body — the server still writing its
            // resize, the Sodalite#123 race — or any transient failure as final. So
            // whether a title got a backdrop at all depended on whether another
            // surface had already warmed this exact URL into the cache, which is
            // what left roughly half of Heston's movies with no backdrop in Run 27
            // (the server serves every one of them: verified against his library in
            // the Run 28 audit). A refused payload is dropped from the HTTP cache by
            // ImageFetch itself, so each pass asks the server again; three passes
            // with a short backoff mirror the foreground ladder closely enough.
            let auth = ImageAuth.snapshot(dependencies.sessionRegistry)
            for attempt in 0..<3 {
                await ImageCache.prefetch([url], auth: auth)
                if ImageCache.shared.image(for: url) != nil || Task.isCancelled { break }
                try? await Task.sleep(for: .milliseconds(300 * (attempt + 1)))
                guard !Task.isCancelled else { return }
            }
        }
        guard !Task.isCancelled else { return }
        // A failed load keeps the previous layer rather than flashing to the bare background.
        guard let image = ImageCache.shared.image(for: url) else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            layers.append(Layer(key: key, image: image, hasSharp: hasSharp))
            if layers.count > 2 { layers.removeFirst(layers.count - 2) }
        }
    }
    #endif
}

/// The hero's info block: the item's Logo image (the series' logo for an episode or a season)
/// or its title in large bold text when it has no logo, an episode/season line where one
/// applies, the shared metadata row (year · runtime · rating · star score, with the S/E token
/// appended for episodes), and the overview cut to three lines (two at the large card scale since Run 58). Elements the item does not
/// carry are simply left out. A spoiler-veiled item keeps its veil: the title goes through the
/// spoiler policy and a veiled overview is not shown.
struct FocusHeroInfo: View {
    /// The item that currently holds focus (raw, undebounced).
    let item: JellyfinItem?
    /// A Trakt catalog entry that holds focus (Run 29): rendered from Trakt's own logo,
    /// facts and overview when there is no library item — the entry is not in the library,
    /// so there is no Jellyfin record to read, and Trakt's `extended=full` payload already
    /// carries everything the block shows. Only read when `item` is nil.
    var catalog: TraktListItem? = nil
    /// False while focus sits outside the browse rows (Home's banner, the shell chrome);
    /// the block then renders nothing. The caller owns the exit debounce: Home passes its
    /// `focusInRows`, which already holds for 300 ms after focus leaves the rows — outlasting
    /// the transient nils focus passes through between rows, so moving between rows never
    /// flickers the block — and the library grid passes true (focus there is always on a
    /// title). Keeping the delay in the caller leaves this view with exactly one gate —
    /// active, with an item — instead of a second debounced state of its own.
    var isActive: Bool = true
    /// Fork edit #8 (Run 58, P4): the index of the Home section focus
    /// currently sits in, passed by Home so `settleScrim()` can tell a
    /// row change from a move within the row — the backdrop's rule, on
    /// the same values. Nil — the library grid mounts this view
    /// without one — means every settle takes the long hold, exactly
    /// as before Run 58.
    var rowKey: Int? = nil

    /// The overview's line cap (Run 58, P1): two lines at the large card
    /// scale, three at the standard scale. The Run 58 plan audit found
    /// the hero block the Run 57 move-down was priced on (~312 pt) was
    /// the movie block — an episode hero's episode line never entered
    /// it — so at 1.3 the tallest block's third overview line printed
    /// over the focused row's heading. Capping the overview at the
    /// large scale is the closing stack's largest single lever
    /// (~33 pt); the logo keeps its full 150 pt slot — the shrink
    /// Heston rejected was the logo's, not the overview's.
    /// `cardScale` is binary (1.0 or 1.3, from the large-cards
    /// preference), and both of this view's mounts are tvOS hero
    /// mounts, so the cap reaches the Home and grid heroes only.
    private var overviewLineLimit: Int {
        dependencies.appearancePreferences.cardScale > 1 ? 2 : 3
    }

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    /// The current item's detail record, fetched when the row payload lacks something
    /// the block shows, and the item it belongs to. A supplement only (Run 28): the block
    /// paints its logo, facts and episode line straight from the item it is handed,
    /// immediately — the Run 25–27 design gated the WHOLE block on a debounced settle
    /// state fed by a `.task(id:)`, and on device the block never painted at all, under
    /// two different gating arrangements in a row. Nothing async stands between the item
    /// and the block any more; this fetch only joins what it carries when (and if) it
    /// lands — since Run 29 that is the quality chips' stream and source facts as well
    /// as a missing overview, because the row field set carries neither MediaStreams
    /// nor MediaSources.
    @State private var fetchedDetail: JellyfinItem?
    @State private var fetchedDetailFor: String?
    /// The logo owner whose request already failed once, so the text title takes the slot
    /// instead of the request being retried on every redraw.
    @State private var logoFailedFor: String?
    /// The same latch for a Trakt entry's logo.
    @State private var catalogLogoFailedFor: String?
    /// Fork edit #8 (Run 31): whether the frosted dark panel stands behind this
    /// block's facts group — set by `settleScrim` when the settled backdrop
    /// proves bright in the region behind the block, so the white text stops
    /// washing out on a white backdrop (Heston's Cheaper by the Dozen photo:
    /// the overview all but invisible over the fanart). Dark backdrops keep
    /// the clean no-panel look the hero has always had. Run 32 rescoped the
    /// panel to the facts group alone (see `scrimPanel`).
    @State private var infoScrimVisible = false
    /// The row key of the last scrim settle this view completed
    /// (Run 58, P4). Written only by `settleScrim()` itself, beside
    /// the `infoScrimVisible` writes; read only at the next settle's
    /// start to pick the hold. No layout, focus or scroll path
    /// reads it.
    @State private var lastSettledRowKey: Int? = nil

    /// The overview the block shows for `item`: the payload's own now that the row
    /// field set carries it (Run 28), else the fetched detail's when it belongs to
    /// this item.
    private func overviewText(for item: JellyfinItem) -> String? {
        if let overview = item.overview, !overview.isEmpty { return overview }
        guard fetchedDetailFor == item.originKey else { return nil }
        return fetchedDetail?.overview
    }

    /// The richest record available for `item`: its detail fetch when one has landed
    /// for it, else the row payload itself. The quality chips read their stream and
    /// source facts from here.
    private func factsItem(for item: JellyfinItem) -> JellyfinItem {
        guard fetchedDetailFor == item.originKey, let fetchedDetail else { return item }
        return fetchedDetail
    }

    var body: some View {
        #if os(tvOS)
        Group {
            if let item, isActive {
                infoBlock(for: item)
                    .transition(.opacity)
            } else if let catalog, isActive {
                catalogBlock(for: catalog)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: isActive)
        .animation(.easeInOut(duration: 0.35), value: item?.originKey)
        .animation(.easeInOut(duration: 0.35), value: catalog?.id)
        .animation(.easeInOut(duration: 0.3), value: infoScrimVisible)
        .allowsHitTesting(false)
        .task(id: item?.originKey) { await fetchDetailIfNeeded() }
        .task(id: scrimSettleKey) { await settleScrim() }
        #else
        EmptyView()
        #endif
    }

    #if os(tvOS)
    /// Backstop for an item whose row payload lacks a fact the block shows: no overview
    /// (a surface still on a slim field set), no MediaStreams (the DV chip's evidence),
    /// or no MediaSources (the IMAX chip's). One fetch per settled item, the cost the
    /// overview backstop already paid; the block is up without it, and a failure just
    /// leaves the missing facts out.
    private func fetchDetailIfNeeded() async {
        fetchedDetail = nil
        fetchedDetailFor = nil
        guard let target = item,
              (target.overview?.isEmpty ?? true)
                || target.mediaStreams == nil || target.mediaSources == nil
        else { return }
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let session = dependencies.sessionRegistry.session(for: target)
        guard let detail = try? await session.itemService.getItemDetail(
                userID: session.userID, itemID: target.id),
              !Task.isCancelled, item?.originKey == target.originKey else { return }
        fetchedDetail = detail
        fetchedDetailFor = target.originKey
    }

    /// Which source the scrim settle works on — the backdrop's own key scheme, so
    /// the panel's verdict always belongs to the hero currently standing.
    private var scrimSettleKey: String {
        if let item { return "item:\(item.originKey)" }
        if let catalog { return "catalog:\(catalog.id)" }
        return "none"
    }

    /// The frosted dark panel (Run 31; rescoped Run 32): a dark-tinted material
    /// rounded rect standing behind the block's FACTS GROUP only — the facts
    /// line and the overview, never the title logo (Heston's Run 31
    /// correction: the logo reads fine on a bright field; it is the small
    /// white text that washes out). It is the facts group's own background, so
    /// it hugs that group's frame — as wide as the widest facts line or the
    /// overview's text block, never stretching toward the screen's right side
    /// the way the whole-block panel did (the logo slot's full-width frame
    /// used to set the old panel's width). The material blurs the backdrop
    /// behind it — the frost — and the black wash is what guarantees the white
    /// text its contrast on a near-white field. It crossfades on the block's
    /// own 0.3 s clock (see the animation keyed on `infoScrimVisible` in the
    /// body). The outset is 20 pt at the top, 26 pt on the sides and a shorter
    /// 18 pt at the bottom. The top outset works against the blocks' outer
    /// logo-to-facts spacing (16 since Run 60's S-B stack; 24 in
    /// Run 58; 32 in Runs 51–57): the panel's top edge now stands
    /// 4 pt into the logo slot's bottom strip — the audit's priced
    /// trade, meeting only empty slot space or a tall logo's lowest
    /// ink, never text; through Run 59 it cleared the slot by 4 pt —
    /// before Run 51 the pair was
    /// spacing 14 against a −26 outset, so the panel reached 12 pt INTO the
    /// logo's strip, masked only by the logos' own transparent bottom
    /// margins (Heston's Snoopy photo, where the panel all but touched the
    /// lettering). The bottom is the edge that matters for the band: the
    /// facts group is the block's lowest element, and since Run 51 the block
    /// is top-anchored in Home's hero zone. Run 57's move-down raised the
    /// top margin to 116 at both scales and trimmed the 1.3 band clamp to
    /// 660 (zone 420); Run 58's P1 stack — the overview capped at two
    /// lines at the large scale, the clamp trimmed again to 640 (zone
    /// 440), the outer spacing 32 → 24 — repriced the tightest geometry
    /// against the Run 58 audit's corrected block: an episode hero at
    /// 1.3 now stands ≈334 pt, so the panel's foot (116 + 334 + 18
    /// ≈ 468) stands ~28 pt past the 440 zone, into the band's top
    /// strip the band paints over, with the first row's cards (band
    /// y 100) still ~72 pt clear — and the overview's own last line
    /// ends at band y ≈10, flush with the heading glyph band's top
    /// and clear of its glyphs. At the standard scale every variant's
    /// text stays inside the 500 pt zone. (Through Run 56 the margin was 24 pt
    /// and the foot cleared by ~26 pt at 1.3 and ~146 pt at 1.0 — with the
    /// logo slot's top 90 pt behind the shell-bar pill, the defect Run 57
    /// trades this overhang to fix.) In the
    /// library grid the hero slot is fixed and clipped, so the panel cannot
    /// reach the cards there either.
    private var scrimPanel: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color.black.opacity(0.30))
            }
            .padding(EdgeInsets(top: -20, leading: -26, bottom: -18, trailing: -26))
            .opacity(infoScrimVisible && isActive && (item != nil || catalog != nil) ? 1 : 0)
    }

    /// The mean-luminance line (Run 31; raised Run 32): above it, the backdrop
    /// region behind the block counts as bright and the scrim stands. Run 31's
    /// 0.6 line caught backdrops that were merely brightish — Heston saw the
    /// panel standing where the text read fine without it — so the line rose
    /// to 0.75 for Run 32. Heston's Run 33 test found 0.75 a little too
    /// lenient in the other direction, so Run 34 brings it back down a tad,
    /// to 0.68 — between Run 31's too-eager 0.6 and Run 32's 0.75: only a
    /// genuinely bright, near-white field earns the panel. Ordinary
    /// backdrops sit far below it; a white fanart field sits far above.
    private static var scrimLuminanceThreshold: Double { 0.68 }

    /// Debounced scrim settle (Run 31), on the backdrop's own clock: 650 ms of
    /// stillness, then judge the SAME image the backdrop settled on — resolved
    /// the same way it resolves it, and read out of the shared cache the
    /// backdrop's settle warms (a short wait covers its prefetch still being in
    /// flight). The verdict replaces the standing one only when it lands, so a
    /// bright-to-bright hop never blinks the panel; a failed read leaves the
    /// standing verdict alone, the way the backdrop keeps its previous layer.
    /// Run 50: the shared hold rose from 350 ms to 650 ms — this clock moves
    /// with the backdrop's, never separately, or the verdict could fire at the
    /// glide's end against an image the delayed backdrop has not loaded yet.
    /// Run 58 (P4): both clocks now choose the hold by row, together —
    /// a same-row settle (a left/right move) holds 120 ms; a row
    /// change, the first settle, and a nil row key hold 650 ms. The
    /// rule and the values are the backdrop's own
    /// (`FocusHeroBackdrop.settle`), so a verdict can never land on a
    /// different tier than the backdrop it judges; the bookkeeping is
    /// written here, beside the `infoScrimVisible` writes, and read
    /// nowhere else.
    private func settleScrim() async {
        let key = scrimSettleKey
        // Run 58 (P4): the backdrop's row rule — same row as the last
        // settle takes the short hold; anything else the long one. The
        // "none" path (tile focus: no panel stands) records the row
        // too, so a later item settle is judged against where the
        // scrim last stood.
        let row = rowKey
        guard key != "none" else {
            infoScrimVisible = false
            lastSettledRowKey = row
            return
        }
        let hold: Duration = row != nil && row == lastSettledRowKey
            ? .milliseconds(120) : .milliseconds(650)
        try? await Task.sleep(for: hold)
        guard !Task.isCancelled, scrimSettleKey == key else { return }
        lastSettledRowKey = row
        let service = dependencies.jellyfinImageService
        let url: URL?
        if let item {
            url = service.backdropURL(for: item, maxWidth: ImageWidth.fullBleed)
                ?? service.posterURL(for: item, maxWidth: 1280)
        } else if let catalog {
            url = catalog.backdropURL ?? catalog.posterURL
        } else {
            url = nil
        }
        guard let url else { infoScrimVisible = false; return }
        var image = ImageCache.shared.image(for: url)
        var waits = 0
        while image == nil, waits < 3, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
            image = ImageCache.shared.image(for: url)
            waits += 1
        }
        guard !Task.isCancelled, scrimSettleKey == key, let image else { return }
        infoScrimVisible = Self.regionIsBright(image)
    }

    /// Whether the backdrop's region behind the info block — its left portion
    /// and upper middle, the calm field the text reads over — is bright enough
    /// to wash out white text. The crop is drawn into a 16×16 context and
    /// averaged; the draw's interpolation does the downscaling, so no full-size
    /// copy is ever made.
    private static func regionIsBright(_ image: PlatformImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let bounds = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        let crop = CGRect(
            x: 0, y: Double(cg.height) * 0.04,
            width: Double(cg.width) * 0.55, height: Double(cg.height) * 0.42
        ).integral.intersection(bounds)
        guard !crop.isNull, let region = cg.cropping(to: crop) else { return false }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.interpolationQuality = .low
        context.draw(region, in: CGRect(x: 0, y: 0, width: side, height: side))
        var luminance = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            luminance += 0.2126 * Double(pixels[index]) / 255
                + 0.7152 * Double(pixels[index + 1]) / 255
                + 0.0722 * Double(pixels[index + 2]) / 255
        }
        return luminance / Double(side * side) > scrimLuminanceThreshold
    }

    private func infoBlock(for item: JellyfinItem) -> some View {
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        // Run 51: the OUTER spacing is 32, not the facts group's 14 — against
        // the scrim's −20 top outset it leaves the panel's top edge 12 pt
        // clear of the logo slot's bottom (see `scrimPanel`).
        // Run 58 (P1): the spacing is 24 — against the same outset the
        // panel's top edge stands 4 pt clear, and the 8 pt joins the
        // overview cap and the band trim in closing the episode block's
        // overlap of the focused row's heading.
        // Run 60 (S-B): the spacing is 16 and the facts group's is 8 —
        // the Run 60 plan audit repriced the episode block at 359 pt
        // (the subLine below is a .title3 line box, 56, not the ~40
        // the earlier stacks carried), and this tightening joins the
        // band clamp (640 → 630) and the hero top padding (116 → 114)
        // in the stack that clears it. Against the same outset the
        // panel's top edge now stands 4 pt into the logo slot's
        // bottom strip — empty slot space, or the lowest 4 pt of a
        // tall logo's ink; it cannot touch any text, the facts group
        // being below the panel's top edge by construction (see
        // `scrimPanel`).
        return VStack(alignment: .leading, spacing: 16) {
            logoOrTitle(for: item, policy: policy)
            // The facts group (Run 32): the episode line, the metadata row and
            // the overview in their own stack, the scrim's whole remit — the
            // logo stands above it, outside the panel, and the panel takes
            // this group's own width rather than the block's.
            VStack(alignment: .leading, spacing: 8) {
                if let subLine = subLine(for: item, policy: policy) {
                    // Run 60 (S-B): capped at one line — a long episode
                    // name left uncapped could wrap and add a whole
                    // second 56 pt .title3 line box to the block.
                    Text(subLine)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                }
                ItemMetadataRow(item: item, extras: metaExtras(for: item),
                                badges: qualityBadges(for: item))
                if let overview = overviewText(for: item), !overview.isEmpty,
                   !policy.isHidden(item, surface: .text) {
                    Text(overview)
                        .font(.body)
                        .foregroundStyle(.primary.opacity(0.92))
                        .lineLimit(overviewLineLimit)
                        .frame(maxWidth: 780, alignment: .leading)
                }
            }
            .background { scrimPanel }
        }
    }

    /// The quality chips (Run 29, Heston's ask): 4K, DV and IMAX for a library title,
    /// each shown only when the title's own data proves it — nothing is inferred from
    /// the title, the year or a sibling copy. Resolution rides the row payload (Width
    /// is in the field set) and is judged by the same `MediaBadgeResolver` the poster
    /// corners and detail pages use, so the hero can never disagree with either; DV
    /// needs the streams, which the badge store's enrichment or this block's own detail
    /// fetch supplies; IMAX is Heston's file-naming convention — the marker sits in the
    /// media source's name (or path), never in the stream data — so it reads the
    /// sources the detail fetch brings. Library items only, by construction: a Trakt
    /// entry never reaches this function, having no copy whose quality could be stated.
    private func qualityBadges(for item: JellyfinItem) -> [AnyView] {
        let facts = factsItem(for: item)
        let badges = dependencies.posterBadgeStore.badges(for: facts)
        var pills: [String] = []
        if badges.resolution == .uhd { pills.append("4K") }
        switch badges.dynamicRange {
        case .dolbyVision: pills.append("DV")
        case .dolbyVisionHDR10Plus: pills.append("DV HDR10+")
        default: break
        }
        if Self.isIMAX(facts) { pills.append("IMAX") }
        guard !pills.isEmpty else { return [] }
        return [AnyView(FormatBadgeRow(pills: pills))]
    }

    /// IMAX as Heston's library names it: the marker is in the file name, which Jellyfin
    /// reports as the media source's name (its path says the same, for folder copies).
    private static func isIMAX(_ item: JellyfinItem) -> Bool {
        item.mediaSources?.contains { source in
            ((source.name ?? "") + " " + (source.path ?? ""))
                .lowercased().contains("imax")
        } ?? false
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
    /// and the mark itself is capped — at most 150 pt tall and ~55 % of the 1920 pt screen
    /// wide, aspect preserved (Run 29 raised the Run 26 caps of 116 pt / ~45 % at Heston's
    /// ask, the Run 29 backdrop shift being what bought the text side its room) — so a wide
    /// mark (a Die Hard) can never sprawl across the hero the way an uncapped one did over
    /// the library cards. Whether THIS item owns a logo is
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
                        imageType: .logo, maxWidth: 1200, maxHeight: 500
                    ),
                    onLoadFailed: { if $0 { logoFailedFor = logoOwnerID } }
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 1056, maxHeight: 150, alignment: .leading)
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
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150, alignment: .bottomLeading)
    }

    // MARK: - Trakt catalog block (Run 29)

    /// The catalog entry's block, in the library block's shape: logo or title, a facts
    /// line, the overview. Everything reads off the entry itself — Trakt's payload, not
    /// a fetch — so it paints with the same immediacy as the library block, and elements
    /// the entry does not carry are simply left out. No quality chips: the entry is a
    /// title Heston does not own, so there is no copy to describe.
    private func catalogBlock(for entry: TraktListItem) -> some View {
        // Run 51: outer spacing 32, matching the library block — the same
        // logo-to-panel clearance (see `scrimPanel`). Run 58 (P1): 24,
        // matching the library block again, and the overview below takes
        // the same scale-conditional cap (`overviewLineLimit`). Run 60
        // (S-B): 16, and the facts group's 8 — matching the library
        // block again.
        VStack(alignment: .leading, spacing: 16) {
            catalogLogoOrTitle(for: entry)
            // The facts group (Run 32), in the library block's shape: the
            // facts line and the overview carry the scrim between them, the
            // logo outside it. An entry carrying neither has no group — and
            // no empty panel standing where its facts would be.
            if catalogMetaLine(for: entry) != nil || !(entry.overview ?? "").isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if let line = catalogMetaLine(for: entry) {
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                    }
                    if let overview = entry.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.body)
                            .foregroundStyle(.primary.opacity(0.92))
                            .lineLimit(overviewLineLimit)
                            .frame(maxWidth: 780, alignment: .leading)
                    }
                }
                .background { scrimPanel }
            }
        }
    }

    /// The entry's Trakt logo under the library logo's caps and slot, the text title
    /// when logos are off, the entry carries none, or its request failed once.
    @ViewBuilder
    private func catalogLogoOrTitle(for entry: TraktListItem) -> some View {
        let showsLogo = dependencies.appearancePreferences.showContentLogos
            && entry.logoURL != nil
            && catalogLogoFailedFor != entry.id
        ZStack(alignment: .bottomLeading) {
            if showsLogo, let logoURL = entry.logoURL {
                AsyncCachedImage(
                    url: logoURL,
                    onLoadFailed: { if $0 { catalogLogoFailedFor = entry.id } }
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 1056, maxHeight: 150, alignment: .leading)
                } placeholder: {
                    Color.clear
                }
            } else {
                Text(entry.title ?? "")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150, alignment: .bottomLeading)
    }

    /// Year · runtime · certification · ★ score, from the entry's own facts — the same
    /// facts in the same order the library row shows, as one dotted line.
    private func catalogMetaLine(for entry: TraktListItem) -> String? {
        var parts: [String] = []
        if let year = entry.year { parts.append(String(year)) }
        if let minutes = entry.runtimeMinutes, minutes > 0 {
            parts.append(minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m")
        }
        if let certification = entry.certification, !certification.isEmpty {
            parts.append(certification)
        }
        if let rating = entry.rating, rating > 0 {
            parts.append(String(format: "★ %.1f", rating))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    #endif
}
