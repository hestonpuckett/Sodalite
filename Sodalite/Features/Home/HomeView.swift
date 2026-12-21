import SwiftUI

struct HomeView: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: HomeViewModel?
    @State private var selectedItem: JellyfinItem?
    /// The hero's Play: the same detail page as a click on it, told to start playing once it is ready.
    @State private var heroPlayItem: JellyfinItem?
    /// A card menu's Play from Beginning rides the same route, told to start at zero.
    @State private var heroPlayFromBeginning = false
    @Environment(\.shellLeadingSlot) private var shellLeadingSlot
    @State private var selectedFilter: FilterDestination?
    /// A Trakt list entry the server does not have, opened on its Seerr page.
    @State private var selectedCatalogMedia: SeerrMedia?

    /// Spinner accent: HomeView's NavigationStack resets the inherited TabView tint to white, so re-apply the effective tint to match the Live TV spinner.
    private var spinnerTint: Color {
        dependencies.appearancePreferences.effectiveTint(
            isSupporter: dependencies.storeKitService.isSupporter
        )
    }

    /// Which content row holds focus; nil when focus leaves the rows (Up from the top row to the tab bar). Drives auto-scroll-to-top so the tab bar isn't clipped on arrival from below.
    @FocusState private var focusedRowIndex: Int?

    /// Debounce for the focus-left-rows → scroll-to-top, cancelled/respawned on focus change; without it transient nils between row transitions trigger spurious scroll-to-top snaps.
    @State private var scrollResetTask: Task<Void, Never>?

    /// Fork edit #8 (Run 48): the tvOS band scroll view's one scroll position, in the
    /// id-capable struct form. The band's own shell-bar driver claims it on the scroll
    /// view (see `BandDrivesShellBar` at the foot of this file); the row-pin handler
    /// scrolls it by section id, and the driver answers the shell's Menu
    /// scroll-to-top through it. Nothing in layout reads it and nothing observes it:
    /// the only writes are the row-pin's, the Menu answer's, and the system's own
    /// write-backs — the discipline that keeps it clear of the handler-written
    /// layout state that ate vertical presses in Runs 30–32. tvOS only in effect;
    /// declared unconditionally like `focusInRows`.
    @State private var bandScrollPosition = ScrollPosition(idType: String.self)
    /// Set by a card's hold: the focus leaving the top row next is its context menu, not the tab bar.
    @State private var focusLeavesForMenu = false

    /// Same latch for requestContentReload, and for the same reason: without it every reappear would
    /// reload the whole feed on a signal that was already answered.
    @State private var lastHandledContentReload = 0

    /// Presents the single-field sheet that fills the server's empty URL slot (iOS only; tvOS has
    /// no URL editor).
    @State private var showAddURLSheet = false
    /// The running poster prefetch; each row that lands replaces it instead of stacking another (BRW-203).
    @State private var prefetchTask: Task<Void, Never>?

    /// Fork edit #8 (tvOS focus hero): the row card that most recently took focus. The backdrop
    /// in the body and the info block in the hero zone read it; both views debounce it
    /// themselves, and both render nothing off tvOS.
    @State private var browseFocusItem: JellyfinItem?

    /// Fork edit #8 (Run 29): the Trakt catalog entry that most recently took focus, for the
    /// hero's catalog block and backdrop — a title the server does not have, presented from
    /// Trakt's own metadata. Mutually exclusive with `browseFocusItem` and
    /// `browseFocusArtwork`: every focus report sets one and clears the other two.
    @State private var browseFocusCatalog: TraktListItem?

    /// Fork edit #8 (Run 29): the landscape artwork of the browse tile that most recently
    /// took focus (a genre, provider or library tile), for the backdrop alone — those
    /// tiles have no title to describe, so no info block stands over their art.
    @State private var browseFocusArtwork: URL?

    /// A title card took focus: its hero stands, and the catalog/artwork heroes clear.
    private func noteBrowseFocus(_ item: JellyfinItem) {
        browseFocusItem = item
        browseFocusCatalog = nil
        browseFocusArtwork = nil
    }

    /// A Trakt catalog card took focus: its Trakt-metadata hero stands.
    private func noteCatalogFocus(_ entry: TraktListItem) {
        browseFocusItem = nil
        browseFocusCatalog = entry
        browseFocusArtwork = nil
    }

    /// A genre, provider or library tile took focus: its own artwork fills the backdrop
    /// (nil when the tile carries none, which clears the backdrop as before).
    private func noteTileFocus(artworkURL: URL?) {
        browseFocusItem = nil
        browseFocusCatalog = nil
        browseFocusArtwork = artworkURL
    }

    /// Fork edit #8 rework (tvOS one-row band): true while focus sits in the Home rows, so the
    /// page wears its hero shape — the carousel faded out of the hero zone, the info block
    /// standing there instead, and only the focused row visible in the band below. Debounced
    /// on the way out with the same 300 ms hold `FocusHeroInfo` keeps, so a row-to-row hop
    /// (which passes focus through nil for a beat) never flickers the layout between shapes.
    /// Only ever driven on tvOS; off tvOS it stays false and every row shows, as always.
    @State private var focusInRows = false
    @State private var focusInRowsTask: Task<Void, Never>?

    /// The tvOS band's height (Run 35): a constant computed in the layout pass
    /// from the card-scale preference alone — the same value for every row, so
    /// the band's frame and the hero zone above it never resize while the band
    /// scrolls. Runs 29–34 instead measured each row with a GeometryReader
    /// probe and sized the band to the focused row: the ScrollView's own frame
    /// then changed height mid-scroll whenever consecutive rows differed in
    /// height, and the probe preference writes forced extra layout passes
    /// mid-gesture — the structural suspect for the vertical jitter that
    /// survived Run 34 (whose glide removal changed nothing, exonerating the
    /// glide). At the standard card size the band keeps the Run 29 fallback
    /// height — 580 pt, tall enough for a poster row with its heading and
    /// captions, with air under shorter landscape rows; the hero zone takes
    /// whatever of the screen is left. At larger card scales the band grows
    /// linearly with the cards, clamped at 640 pt (660 in Run 57, 700
    /// through Run 56): Run 57's hero move-down took 40 pt off the clamp
    /// and gave it to the hero zone, so the top-anchored block's padding
    /// could rise far enough to clear the shell-bar pill (see the mount
    /// in `tvContentView`), and Run 58's P1 stack takes 20 more — the
    /// Run 58 plan audit found the ~312 figure the move-down was priced
    /// on was the movie block (an episode hero stands ~375 at three
    /// overview lines), and the corrected episode block needed the zone
    /// at 440 for its overview's last line to end clear of the focused
    /// row's heading. The trim is clamp-side only — the standard scale
    /// still returns 580 above, untouched — and the clamp's floors
    /// survive it: a focused section's slot bottom reaches 621 pt in
    /// band coordinates, 19 pt inside the 640 frame, and the next
    /// section's top (649) now stands below the frame's bottom edge
    /// entirely, so the Run 57 fraction fade reads no sliver at all at
    /// rest. An unusually tall row still cannot squeeze the hero zone
    /// off the screen — the zone keeps 440 pt at the larger scale.
    private var currentBandHeight: CGFloat {
        let scale = dependencies.appearancePreferences.cardScale
        guard scale > 1 else { return 580 }
        return min(580 * scale, 640)
    }

    /// The card whose show a menu asked to wipe; the alert below confirms before anything is sent.
    @State private var historyRemovalItem: JellyfinItem?
    /// Set when the server refused the removal: the viewer confirmed a destructive step, so a silent
    /// failure would read as done.
    @State private var historyRemovalError: String?

    /// True while something is presented over Home: a detail page or a filtered grid.
    private var isCovered: Bool { selectedItem != nil || selectedFilter != nil || selectedCatalogMedia != nil }

    @Environment(\.shellPageIsShown) private var pageIsShown

    /// Home is not the screen: covered, playing from a card, or (tvOS) another tab page on top.
    /// Every reload gate and the banner read this one value (audit BRW-201, BRW-R205).
    private var homeIsHidden: Bool {
        HomeVisibility.isHidden(covered: isCovered, heroPlayActive: heroPlayItem != nil, pageShown: pageIsShown,
                                playerPresented: playerCoverUp)
    }

    /// Any player modal over the app, whoever presented it (audit FR-BRW-1).
    @State private var playerCoverUp = PlayerModalPresence.isPlayerCoverUp

    private struct TraktRowsTrigger: Equatable {
        let lists: TraktListsSnapshot
        let connected: Bool
        let includesCatalog: Bool
        let hasViewModel: Bool
    }

    private var traktRowsTrigger: TraktRowsTrigger {
        TraktRowsTrigger(
            lists: dependencies.trakt.lists,
            connected: dependencies.trakt.isConnected,
            includesCatalog: SeerrSurfacePolicy.browsingEnabled(appState: appState,
                                                                appearance: dependencies.appearancePreferences),
            hasViewModel: viewModel != nil
        )
    }

    private func refreshTraktRows(_ trigger: TraktRowsTrigger) async {
        guard let vm = viewModel else { return }
        let trakt = dependencies.trakt
        guard trigger.connected, !(trigger.lists.watchlist.isEmpty && trigger.lists.lists.isEmpty) else {
            vm.traktRows = []
            return
        }
        guard let index = try? await trakt.libraryIndex() else { return }
        vm.traktRows = TraktHomeRows.build(snapshot: trigger.lists, index: index,
                                           includeCatalog: trigger.includesCatalog)
    }

    var body: some View {
        ThemeNavigationStack {
            Group {
                if let vm = viewModel {
                    if let state = blockingState(vm: vm) {
                        ServerUnreachableView(
                            state: state,
                            serverName: appState.activeServer?.name ?? "",
                            onAddExternalAddress: addExternalAddressAction(for: state),
                            onRetry: { await retry(vm: vm) },
                            onOpenDownloads: dependencies.downloadStore.items.isEmpty ? nil : { appState.requestedTab = .downloads }
                        )
                    } else if vm.isLoading {
                        ProgressView()
                            .tint(spinnerTint)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        contentView(vm: vm)
                    }
                } else {
                    ProgressView()
                        .tint(spinnerTint)
                }
            }
            // Fork edit #8 (tvOS focus hero): the focused row card's backdrop behind the whole
            // page, attached BEFORE the rail padding below so the art reaches back under the
            // rail like the banner's does. Both hero views render nothing off tvOS.
            // The backdrop ignores the safe area itself: since the tvOS layout became a
            // GeometryReader stack (which, unlike the scrolling page it replaced, respects
            // the container safe area on every edge), a backdrop sized to this root would
            // stop at the overscan margin and leave the window's black showing around the
            // picture — the black frame in Heston's Run 26 test. Ignoring the safe area on
            // the backdrop alone lets the ambient art paint edge to edge while the rows
            // themselves keep their overscan-safe insets.
            .background {
                // Run 42: the backdrop is routed on tvOS again, byte for byte
                // as before the bisect. Runs 40/41 took it out of the scroll
                // jitter: Run 40 (hero layout and backdrop both off) scrolled
                // smooth, and Run 41 (layout back on, backdrop still off)
                // jittered exactly as before — the backdrop's compositing is
                // exonerated, so the mount returns. The jitter's cause sat in
                // the band itself; see `tvContentView`. The library grids
                // keep their own backdrop mount in FilteredGridView,
                // untouched.
                FocusHeroBackdrop(item: browseFocusItem, catalog: browseFocusCatalog,
                                  artworkURL: browseFocusArtwork,
                                  rowKey: focusedRowIndex)
                    .ignoresSafeArea()
            }
            // Home runs full width under the sidebar rail and makes room for it here; the banner's
            // art reaches back under it (SidebarShell.fullBleedTabs). Starting at the screen edge
            // puts the page inside tvOS's 80 pt overscan margin, and the NavigationStack hands that
            // margin to this root view, which then sat 80 pt further in on top of the slot. Only
            // here does ignoring it take (measured in a harness: on the shell's side of the stack,
            // and as scroll content margins, it changed nothing).
            .padding(.leading, shellLeadingSlot)
            .ignoresSafeArea(.container, edges: shellLeadingSlot > 0 ? .leading : [])
            // The cards' Play (menu and remote button) takes the same autoplay route as the hero's.
            // Below the covers, so a detail page's own rows do not ask this host for a second one.
            .environment(\.playMediaItem, PlayMediaItemAction { item, fromBeginning in
                heroPlayFromBeginning = fromBeginning
                heroPlayItem = item
            })
            // Full-screen cover (over the tab bar) instead of a push: the bar is never hidden/removed, so it is never re-templated gray on return (tvOS 26). See detailCover.
            .detailCover(item: $selectedItem) { item in
                DetailRouterView(item: item)
            }
            .detailCover(item: $selectedCatalogMedia) { media in
                CatalogDetailView(media: media)
            }
            .detailCover(item: $heroPlayItem) { item in
                DetailRouterView(item: item, autoPlay: true, autoPlayFromBeginning: heroPlayFromBeginning)
            }
            .environment(\.cardMenuWillOpen) { focusLeavesForMenu = true }
            .detailCover(item: $selectedFilter) { filter in
                FilteredGridView(
                    title: filter.title,
                    query: filter.query,
                    smartProviderID: filter.smartProviderID,
                    smartProviderRegion: filter.smartProviderRegion,
                    cacheScope: filter.cacheScope,
                    sortScope: filter.sortScope,
                    hidesAudioPlaylists: filter.hidesAudioPlaylists,
                    sources: filter.sources
                )
                // A My Media tile from a combined Home's secondary browses that server (Sodalite#85).
                .environment(\.serverSession, filter.serverID.map { dependencies.sessionRegistry.session(forServerID: $0) })
            }
        }
        .onAppear {
            guard let userID = appState.activeUser?.id else { return }
            if viewModel == nil {
                viewModel = HomeViewModel(
                    libraryService: dependencies.jellyfinLibraryService,
                    imageService: dependencies.jellyfinImageService,
                    discoverService: dependencies.seerrDiscoverService,
                    userID: userID,
                    serverID: appState.activeServer?.id ?? userID,
                    sources: dependencies.homeSources(activeUserID: userID)
                )
                attachCallbacks(to: viewModel)
                viewModel?.isHidden = homeIsHidden
                Task { await viewModel?.loadContent() }
            } else {
                // Pick up new server-side content on the way back to the tab; the view model owns
                // the age that is worth a refetch, because the foreground observer below asks it
                // the same question.
                Task { await viewModel?.refreshIfStale(trigger: .tab) }
            }
        }
        // The app coming back to the foreground, which is the return `onAppear` does not cover: a
        // background round trip fires scenePhase transitions and nothing else (measured on tvOS
        // 26.5 and iOS 26.5). Without this, an Apple TV that slept with Sodalite open showed the
        // shelf from before it slept until the app was force quit (Sodalite#117).
        //
        // Not while something is presented over Home. The screen the user is actually on owns the
        // moment, and a fan-out landing on the shared request limiter next to a player that is
        // rebuilding its pipeline is the class of burst that starves a stream (Sodalite#12). The
        // observer below picks it up when the cover goes.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await viewModel?.refreshIfStale(trigger: .foreground, covered: homeIsHidden) }
        }
        .task(id: traktRowsTrigger) { await refreshTraktRows(traktRowsTrigger) }
        // Home becoming the screen again. A cover dismiss fires no `onAppear` either (measured,
        // iOS 26.5), so this is the other half of the same gate: what the user changed behind the
        // cover already arrives by notification, what passed in the meantime does not.
        // Also the way back to a kept tvOS tab page, where `onAppear` never fires again (BRW-204).
        .onChange(of: homeIsHidden) { _, hidden in
            viewModel?.isHidden = hidden
            guard !hidden else { return }
            Task { await viewModel?.refreshIfStale(trigger: .coverDismissed) }
        }
        .modifier(PlayerCoverTracker(isUp: $playerCoverUp))
        .onReceive(NotificationCenter.default.publisher(for: .homeConfigDidChange)) { _ in
            viewModel?.reloadConfig()
            if homeIsHidden {
                viewModel?.markDirty()
            } else {
                viewModel?.scheduleConfigReload()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .homeFavoritesDidChange)) { _ in
            // While something covers Home (detail/player), mark it stale instead of reloading now:
            // a fan-out landing on the shared limiter next to a player rebuilding its pipeline is the
            // class of burst that starves a stream (Sodalite#12, Audit 2026-09-25 BROWSE-1). The
            // `homeIsHidden` observer above does the one reload once Home is the screen again.
            Task { @MainActor in
                if homeIsHidden {
                    viewModel?.markDirty()
                } else {
                    await viewModel?.loadContent()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .homePlayedDidChange)) { _ in
            Task { @MainActor in
                if homeIsHidden {
                    viewModel?.markDirty()
                } else {
                    await viewModel?.loadContent()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .playbackProgressDidChange)) { note in
            // Patch the tile progress in place from the payload (race-free). While covered, that
            // patch is all this gets: the reload for structural changes (reorder, finished
            // drop-out) waits for the cover to actually go, instead of running once per auto-advance
            // right next to the player opening the next stream (Sodalite#12, Audit 2026-09-25
            // BROWSE-1). Not covered, reload now and re-apply so a stale cached re-fetch can't
            // regress the bar (issue #24).
            let itemID = note.userInfo?[PlaybackProgressKey.itemID] as? String
            let ticks = note.userInfo?[PlaybackProgressKey.positionTicks] as? Int64
            let seriesID = note.userInfo?[PlaybackProgressKey.seriesID] as? String
            let serverID = note.userInfo?[PlaybackProgressKey.serverID] as? String
            Task { @MainActor in
                // Watching a dropped show again is the way back for it.
                if let seriesID, let vm = viewModel {
                    DroppedSeriesStore.restore("\(serverID ?? vm.serverID)|\(seriesID)", scope: vm.homeScope)
                }
                if let itemID, let ticks {
                    viewModel?.applyPlaybackPosition(itemID: itemID, ticks: ticks)
                }
                if homeIsHidden {
                    viewModel?.markDirty()
                    return
                }
                // Coalesced: the offline progress sync and a binge both post in bursts (BRW-207).
                viewModel?.scheduleReload(applying: itemID.flatMap { id in ticks.map { (id, $0) } })
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryItemDidReplace)) { _ in
            // Continue Watching is holding the id the library just replaced; reload so the row points at
            // the new item instead of failing playback on the corpse. Posted with the player up, so
            // a reload waits for Home to be the screen again.
            Task { @MainActor in
                if homeIsHidden {
                    viewModel?.markDirty()
                } else {
                    await viewModel?.loadContent()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .homeItemDidDelete)) { _ in
            // Reload so the deleted item drops out immediately instead of lingering until the next stale refresh.
            Task { @MainActor in
                if homeIsHidden {
                    viewModel?.markDirty()
                } else {
                    await viewModel?.loadContent()
                }
            }
        }
        .onChange(of: appState.activeUser?.id) { _, newValue in
            // Profile switch: tear down the old VM so .onAppear rebuilds it with the new userID (else it keeps loading the previous profile's permissions/watch state).
            guard let userID = newValue else {
                viewModel = nil
                return
            }
            viewModel = HomeViewModel(
                libraryService: dependencies.jellyfinLibraryService,
                imageService: dependencies.jellyfinImageService,
                discoverService: dependencies.seerrDiscoverService,
                userID: userID,
                serverID: appState.activeServer?.id ?? userID,
                sources: dependencies.homeSources(activeUserID: userID)
            )
            attachCallbacks(to: viewModel)
            viewModel?.isHidden = homeIsHidden
            Task { await viewModel?.loadContent() }
        }
        // The participating servers changed (Combine servers switched, a server added or muted):
        // repaint from that set's cached feed, then fetch (Sodalite#85).
        .onChange(of: dependencies.sessionRegistry.participantsRevision) { _, _ in
            guard let userID = appState.activeUser?.id, let vm = viewModel else { return }
            let sources = dependencies.homeSources(activeUserID: userID)
            guard vm.acceptsSources(sources) else { return }
            Task { await vm.updateSources(sources) }
        }
        // No serverDidSwitch handler here: TabRootView is `.id(appState.activeServer?.id)`, so a
        // switch tears this whole view down and `.onAppear` above builds a fresh view model on the
        // destination identity, hydrated from its own cached feed (Audit 2026-09-25 BROWSE-3). A
        // handler here duplicated that first load and, on iOS where Settings stays a sheet over a
        // live Home, could fire against the outgoing view model before AppRouter's probe repointed
        // `activeServer`.
        // A cause outside Home has made its last failure obsolete (the Local Network permission came
        // back, Sodalite#92). Home is still showing the error it hit while that was off, and only a
        // reload can retire it.
        .task(id: appState.requestContentReload) {
            let signal = appState.requestContentReload
            guard signal > 0, signal != lastHandledContentReload else { return }
            lastHandledContentReload = signal
            defer {
                if Task.isCancelled, lastHandledContentReload == signal {
                    lastHandledContentReload = 0
                }
            }
            await viewModel?.loadContent()
        }
        // Pre-warm row artwork as rows land so first focus doesn't pay round-trip + decode. Keyed on the cross-row item-id set so it re-fires whenever row membership changes.
        .onChange(of: viewModel?.rows.flatMap({ $0.items.map(\.id) })) { _, _ in
            if let vm = viewModel { prefetchHomePosters(vm) }
        }
        // The fix for an off-network server, offered where the failure is (Sodalite#122).
        .addExternalAddressSheet(isPresented: $showAddURLSheet)
        .alert(
            "home.removeShowHistory.confirm.title",
            isPresented: Binding(
                get: { historyRemovalItem != nil },
                set: { if !$0 { historyRemovalItem = nil } }
            ),
            presenting: historyRemovalItem
        ) { item in
            Button("home.removeShowHistory.confirm.action", role: .destructive) { removeSeriesHistory(of: item) }
            Button("common.cancel", role: .cancel) {}
        } message: { item in
            Text("home.removeShowHistory.confirm.message \(item.seriesName ?? item.name)")
        }
        .alert(
            "home.removeShowHistory.failed.title",
            isPresented: Binding(
                get: { historyRemovalError != nil },
                set: { if !$0 { historyRemovalError = nil } }
            ),
            presenting: historyRemovalError
        ) { _ in
            Button("common.ok", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    /// Unplayed on the series is the server's own cascade: every episode loses its played mark,
    /// play count, last-played date and resume position, which is all the history Jellyfin keeps.
    private func removeSeriesHistory(of item: JellyfinItem) {
        guard let seriesID = item.seriesId else { return }
        let session = dependencies.sessionRegistry.session(for: item)
        Task {
            do {
                try await session.itemService.setPlayed(userID: session.userID, itemID: seriesID, isPlayed: false)
                NotificationCenter.default.post(name: .homePlayedDidChange, object: nil)
                TopShelfRefresher.invalidate()
            } catch {
                historyRemovalError = ErrorText.user(for: error)
            }
        }
    }

    /// What Home shows instead of content, or nil to keep loading or keep showing rows.
    ///
    /// The rule is `ServerReachability.blockingState`, shared with the library grid so one question
    /// keeps one answer. What belongs to Home is only the reading of "has content" below.
    private func blockingState(vm: HomeViewModel) -> ServerReachability? {
        // A feed painted from disk is not evidence that the server answered (Sodalite#117), so the
        // verdict still speaks over it. Otherwise a cached shelf would stand in front of the
        // sentence that explains why none of its posters can load.
        let hasContent = !vm.tagRows.isEmpty || (!vm.rows.isEmpty && !vm.isShowingCachedFeed)
        return appState.serverReachability.blockingState(
            hasContent: hasContent,
            loadFailedEntirely: vm.loadFailedEntirely
        )
    }

    /// The add-an-external-address action, where there is both a slot to fill and a sheet to fill
    /// it in.
    ///
    /// tvOS has no URL editor at all, so there it stays nil and the screen offers Retry alone: a
    /// button that leads nowhere is worse than no button. The sentence above it is true on both.
    private func addExternalAddressAction(for state: ServerReachability) -> (() -> Void)? {
        ServerUnreachableView.addExternalAddressAction(
            state: state,
            server: appState.activeServer,
            present: { showAddURLSheet = true }
        )
    }

    private func attachCallbacks(to vm: HomeViewModel?) {
        vm?.onUnauthorized = { [registry = dependencies.sessionRegistry] in registry.mute(serverID: $0) }
        vm?.nextAiringLookup = { @MainActor [appState, dependencies] tmdbID in
            guard appState.isSeerrConnected else { throw SeerrLookupUnavailable() }
            return try await dependencies.seerrMediaService.tvDetail(tmdbID: tmdbID).nextEpisodeToAir
        }
    }

    /// Retry re-probes before it re-fetches, else the reload would run against the same stale
    /// verdict and paint this screen straight back.
    ///
    /// Only the probe is awaited. It settles in seconds and it is what decides whether this screen
    /// stays; the fan-out behind it needs the full round of request timeouts to give up on a server
    /// that is still down, and a Retry button that spins for three minutes would be the very bug
    /// this screen exists to remove.
    private func retry(vm: HomeViewModel) async {
        await dependencies.retryAfterFailure()
        Task { await vm.loadContent() }
    }

    /// Sodalite#66. True for an item the veil would blur while the row is showing show-level art
    /// (Continue Watching on Backdrop or Thumb). Its chain then stays off the episode's own still,
    /// and the card shows the show art unblurred: a backdrop is marketing art, not a plot point.
    private func needsSpoilerSafeArtwork(
        _ item: JellyfinItem,
        cwImage: AppearancePreferences.ContinueWatchingImage
    ) -> Bool {
        guard cwImage != .still else { return false }
        return SpoilerReveal.isHidden(
            item, dependencies: dependencies, appState: appState, surface: .artwork
        )
    }

    /// Hand the head of each row's artwork to `ImageCache.prefetch` so first focus doesn't pay round-trip + decode. Only the head, and only up to half the cache: the whole page was several times the budget and evicted the cards on screen (Sodalite#212, see `HomePrefetchPlan`). Reuses `vm.imageURL` so prefetched URLs match exactly what the cards request.
    private func prefetchHomePosters(_ vm: HomeViewModel) {
        let rows: [[URL]] = vm.rows.map { row in
            let cwImage = row.type.usesBackdrop
                ? dependencies.appearancePreferences.continueWatchingImage
                : .still
            return row.items.prefix(HomePrefetchPlan.headPerRow).compactMap { item in
                let spoilerSafe = needsSpoilerSafeArtwork(item, cwImage: cwImage)
                return vm.imageURL(
                    for: item, rowType: row.type, cwImage: cwImage, spoilerSafe: spoilerSafe
                )
            }
        }
        let limit = ImageCache.prefetchLimit(costLimit: ImageCache.shared.costLimit)
        let urls = HomePrefetchPlan.urls(rows: rows, limit: limit)
        guard !urls.isEmpty else { return }
        let auth = ImageAuth.snapshot(dependencies.sessionRegistry)
        // The cancelled run releases its URL claims as it drains; waiting for it keeps the
        // replacement from skipping them (audit review R-BROWSE-1).
        let previous = prefetchTask
        previous?.cancel()
        prefetchTask = Task.detached(priority: .utility) {
            await previous?.value
            let warmed = await ImageCache.prefetch(urls, auth: auth)
            let evicted = ImageCache.shared.takeEvictionCount()
            if warmed > 0 || evicted > 0 {
                LogTap.shared.note(
                    "[ImageCache] home prefetch warmed \(warmed) of \(urls.count) (limit \(limit),"
                        + " budget \(ImageCache.shared.costLimit / 1_000_000) MB),"
                        + " resident \(ImageCache.shared.residentBytes / 1_000_000) MB,"
                        + " evicted \(evicted) since last"
                )
            }
        }
    }

    /// The banner, built in one place so the iOS layout and the tvOS hero zone below can
    /// never drift apart in what they hand it. tvOS passes its band state as part of
    /// `isCovered`, so a banner nobody can see stops paging (see tvContentView).
    private func heroCarousel(vm: HomeViewModel, isCovered covered: Bool) -> some View {
        HomeHeroCarousel(
            items: vm.heroItems,
            backdropURL: vm.heroBackdropURL(for:),
            tallBackdropURL: vm.heroTallBackdropURL(for:),
            posterURL: vm.heroPosterURL(for:),
            onOpen: { selectedItem = $0 },
            onPlay: {
                heroPlayFromBeginning = false
                heroPlayItem = $0
            },
            isCovered: covered
        )
    }

    /// Run 42: the tvOS hero layout, post-bisect. Run 40 (hero layout and
    /// backdrop both off) scrolled smooth; Run 41 (the layout back on in
    /// its Run 38 configuration, the backdrop still off) jittered exactly
    /// as before — so the backdrop is exonerated and its mount in `body`
    /// is restored, and the cause sat in the band itself. Run 41's video
    /// showed it with no backdrop in the frame: mid-hop, the same row
    /// twice at two heights — the band's per-row crossfade (the opacity
    /// gating that used to sit in `homeSections`) playing while the band
    /// scrolls, double-exposing the outgoing and incoming rows. Run 42
    /// removes the crossfade, not the motion: band rows render at full
    /// opacity at all times, the manual scrollTo glide stays as the
    /// band's only movement, and the resting peek the crossfade used to
    /// hide is masked instead (see the band mask in `tvContentView`).
    /// iOS renders exactly what it rendered before.
    private func contentView(vm: HomeViewModel) -> some View {
        #if os(tvOS)
        tvContentView(vm: vm)
        #else
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                // Invisible zero-height scroll-to-top anchor for when focus leaves the rows.
                Color.clear.frame(height: 0).id("top")
                heroCarousel(vm: vm, isCovered: homeIsHidden)
                LazyVStack(alignment: .leading, spacing: 40) {
                    homeSections(vm: vm)
                }
                .padding(.vertical, 40)
            }
            .drivesShellBar()
            .scrollsUnderShellChrome()
        }
        #endif
    }

    #if os(tvOS)
    /// Fork edit #8 rework: the tvOS Home layout in its hero shape — two storeys, never
    /// overlapping. The hero zone at the top holds the banner and the focus hero's info
    /// block in the same space: while the banner holds focus it stands there as it always
    /// has, with the first rows showing in the band beneath it as they always have; once
    /// focus moves into the rows, the banner fades out, the info block (logo, facts,
    /// overview, over the ambient backdrop) stands in the zone instead, and the band
    /// scrolls the focused row to its top, heading and all, under a fade mask that
    /// hides the rows below it (Run 42 — the rows themselves all render at full
    /// opacity; the crossfade that used to hide them double-exposed them against
    /// the scroll, see `bandFadeMask` — the frame mask through Run 55, replaced
    /// in Run 56; see the Run 56 paragraph at the end of this comment). The band is the page's own scroll view given a one-row window; the
    /// rows' focus and horizontal scrolling machinery is untouched. Their stack was a
    /// plain VStack through Run 43 - deliberately, so the next row down is always
    /// mounted for the focus engine to land on - and Run 44 made it a LazyVStack,
    /// which the device verdict split by direction: jitter gone scrolling down,
    /// still present scrolling up, no presses eaten. Run 45 tried to keep both
    /// halves with a placeholder-window VStack (exact-height placeholders beyond the
    /// focused row's neighbours) and regressed outright: scrolling down stalls a
    /// couple of rows in and visibility suffers, because swapping a section
    /// between its rendered and placeholder forms breaks the focus engine's
    /// continuity. Run 46 abandons windowing and restores the best-known
    /// configuration whole: Run 44's lazy band with the live hero (Run 43's
    /// freeze pin, a bisect scaffold, is removed - Run 43 proved the pin itself
    /// made no difference to the jitter, and the live hero was device-tested in
    /// Run 42). The one known remaining flaw is the up-scroll jitter in the
    /// lazy band: an up-hop lands on a row the lazy stack destroyed when it
    /// left the window, so the scroll goes to an estimated position and
    /// corrects when the row rebuilds. Run 47 attacks that estimate at its
    /// root: WWDC26 session 321 documents that a lazy stack prices the rows
    /// it has not placed at the AVERAGE height of the ones it has, and
    /// corrects the content offset as real rows arrive scrolling back up -
    /// exact only when every row stands the same height. The band's rows do
    /// not (poster 609, landscape 443, tiles 371 at the 1.3 card scale), so
    /// Run 47 frames every band section to one uniform slot height - the
    /// tallest value `bandSectionHeight` can return, derived from its own
    /// terms by `bandSlotHeight` - with the section's content top-aligned
    /// inside its slot. Every view the stack places is then the identical
    /// height, the average is exact, and there is nothing left to correct
    /// in either direction. At rest nothing changes: the focused row
    /// already sat at the band's top, and the fade mask still keys to the
    /// focused row's own height, so a shorter row simply leaves backdrop
    /// beneath it inside its slot. The one section never framed is
    /// `.discoverProviders` with no visible providers, which renders no
    /// view at all: its frame rides inside the same emptiness check that
    /// gates its row, so it keeps its Run 45 height of 0 rather than
    /// becoming a slot's worth of dead scroll travel that focus can never
    /// target. The mask, the scrollTo handler, the constant band height
    /// and everything else are Run 46's, untouched. Run 56 splits the frame
    /// mask's two jobs, which the Run 54 failure audit showed it had been
    /// doing as one: the BOUND and the FADE. The mask's mere presence on the
    /// scroll view bounded the band's whole rendering to the band's frame —
    /// which silently hid, for every run since the band went un-clipped in
    /// Run 30, that the row above the focused row physically sits in the hero
    /// zone's rectangle at every rest and paints there on every up-glide;
    /// Run 54's content-space mask had no frame-level bound, so the spill
    /// painted over the previous hero at full opacity. And the mask's
    /// gradient, keyed to the focused row's height measured from the band's
    /// top, ate the focused row's bottom by the rest offset — the landscape
    /// caption cutoff. Run 56: the bound is the scroll view's own default
    /// clipping (`.scrollClipDisabled()` is deleted — its only job in this
    /// codebase is focus-lift room, and the band's headroom absorbs the lift
    /// at every edge: 100 pt of chrome above the focused row's cards, the
    /// deepest card bottom plus its lift and shadow still ~110 pt short of
    /// the band's bottom at 1.3, row margins at the sides), and the fade is
    /// per-section, at the render layer: `BandBottomFade` sets each
    /// section's opacity from its own frame in the band's scroll space.
    /// Run 56 keyed that opacity to the section's top crossing the slot
    /// height, fading to clear over the 40 pt inter-row spacing — exact at
    /// both rest states, but the Run 56 symptom audit (S2) proved the
    /// leaving row could never be seen to fade under it: on an up-glide
    /// the departing section's top reaches that window only when at most
    /// 91 pt of it remains inside the band, so the row slid down whole and
    /// was clipped away. Run 57 re-keys the same effect to the section's
    /// VISIBLE FRACTION of its own natural frame (the modifier now sits
    /// inside the slot frame, on the section view itself): opacity is the
    /// fraction of the section's frame inside the band's viewport,
    /// remapped so a section a tenth visible or less counts as not
    /// present. A departing section now fades across its whole visible
    /// exit in either direction; the focused section at rest stands at
    /// fraction 1 (opacity 1); and the next section's rest sliver —
    /// none at all at 1.3 since Run 58's band trim (its top, at 649,
    /// stands below the 640 frame's bottom edge), 30 pt at 1.0 —
    /// sits under the tenth and reads as absent. No state, no geometry
    /// callbacks, nothing measured for rendering: the effect is a post-layout function of position alone.
    /// iOS keeps the single
    /// scrolling page above, byte for byte.
    private func tvContentView(vm: HomeViewModel) -> some View {
        // Fork edit #8 (Run 51): the hero info block is TOP-ANCHORED in its
        // zone — a fixed 24 pt top margin at every card scale, applied at the
        // mount below. Runs 34–50 centred the block vertically and then
        // lifted it (the Run 34 lift: 75 pt at the 1.3 card scale, computed
        // in the body pass from the standing preference). At 1.3 the band
        // grows to 700 and the zone shrinks to ~380 while the block stands
        // ~312, so centring left a ~43 pt margin and the lift pushed the
        // block ~32 pt PAST the zone's top edge — Heston's photo of the
        // title hard against the screen top. The anchor folds the lift in:
        // the raised position it was reaching for is now simply where the
        // block starts, the same at both scales, with no scale-dependent
        // arithmetic left to go negative — and still pure body-pass
        // geometry: no state, nothing written from a focus handler (the
        // Run 30–32 lesson stands). Panel foot at 1.3, as Run 51 left it:
        // 24 + ~312 + 18 bottom outset ≈ 354 against the 380 zone, ~26 pt
        // clear of the band; at the standard scale the foot cleared by
        // ~146 pt.
        // Run 57 (the move-down, at Heston's direction — the whole block
        // moves down; the logo keeps its full 150 pt slot, the shrink
        // having been rejected): the top margin rises 24 → 116 at BOTH
        // scales, and the 1.3 band clamp gives the zone 40 of the points
        // (700 → 660 in `currentBandHeight`), so the zone stands 420 at
        // 1.3. The shell-bar pill occupies screen y 46–114 at first-row
        // rest; the block's top — the logo slot's top, where a
        // slot-filling logo's ink starts — now stands at y 116, 2 pt
        // clear of the pill's bottom edge, at both scales (at 1.0 the
        // block has sat behind the pill since Run 51 too; the same
        // padding fixes it there). The cost lives below the block, per
        // the move-down audit: at 1.3 the panel foot (116 + ~312 + 18
        // ≈ 446) overhangs the 420 zone by ~26 pt into the band's top
        // strip — 12 pt of the stack's empty top padding and ~14 pt of
        // the first row's heading strip, which the band, the later
        // sibling, paints over — and stays 74 pt clear of the first
        // row's cards (band y 100). At 1.0 the foot (≈446) sits 54 pt
        // inside the 500 zone: no overhang at all. The padding is this
        // one mount value, so the library and Trakt catalog blocks —
        // both rendered inside this single `FocusHeroInfo` mount — move
        // down together by construction.
        // Run 58 (P1): the Run 58 plan audit repriced the block — the
        // ~312 was the MOVIE block; an episode hero's episode line
        // (subLine plus its spacing, ~52–70 pt) never entered it, so
        // the episode block stands ~375 at three overview lines and
        // its third line printed over the focused row's heading. The
        // closing stack: the overview capped at two lines at the large
        // scale only (FocusHero's `overviewLineLimit`), 20 more points
        // of band clamp (660 → 640 in `currentBandHeight`, zone 440),
        // and the blocks' outer spacing 32 → 24. At the audit's centre
        // estimates the episode block now stands ≈334: its last
        // overview line's box bottom lands at band y ≈10 — flush with
        // the focused heading's glyph-band top at a scrolled-to rest,
        // ~12 pt clear at first-row rest — and the panel foot (≈468)
        // stands ~72 pt clear of the first row's cards (band y 100).
        // The movie block (≈279) ends inside the zone outright.
        return ScrollViewReader { proxy in
            GeometryReader { geo in
                VStack(spacing: 0) {
                    ZStack {
                        heroCarousel(vm: vm, isCovered: homeIsHidden || focusInRows)
                            .opacity(focusInRows ? 0 : 1)
                            .animation(.easeInOut(duration: 0.35), value: focusInRows)
                        // The info block's frame is unconditional — it fills the hero
                        // zone whenever the zone has its row-mode height — and its one
                        // gate is `focusInRows`, the same state that shapes the band
                        // (proven on device in Run 26: the band took its hero shape
                        // while this block, then gated on its own pair of debounced
                        // states inside the carousel's ZStack, never painted).
                        FocusHeroInfo(item: browseFocusItem, catalog: browseFocusCatalog,
                                      isActive: focusInRows,
                                      rowKey: focusedRowIndex)
                            .padding(.leading, 48)
                            .padding(.top, 116)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(height: focusInRows ? max(0, geo.size.height - currentBandHeight) : nil)

                    ScrollView(.vertical, showsIndicators: false) {
                        // Invisible zero-height scroll-to-top anchor for when focus leaves the rows.
                        Color.clear.frame(height: 0).id("top")
                        LazyVStack(alignment: .leading, spacing: 40) {
                            homeSections(vm: vm, slotted: true)
                        }
                        // Run 48: the sections are the band position's scroll targets,
                        // so it can pin the focused row by its id (see the row-pin
                        // handler below and `bandScrollPosition`).
                        .scrollTargetLayout()
                        .padding(.top, 12)
                        .padding(.bottom, 48)
                    }
                    .frame(height: focusInRows ? currentBandHeight : nil)
                    .bandDrivesShellBar(position: $bandScrollPosition)
                    .scrollsUnderShellChrome()
                    // DIAGNOSTIC-ONLY — remove before any corrective build.
                    // A separate, observer-only focus observer for the
                    // band diagnostic build (see
                    // BandFocusDiagnosticRecorder at the foot of this
                    // file): it assigns nothing, calls nothing the three
                    // existing focusedRowIndex handlers own, and only
                    // reads the band position's current id plus a
                    // context built from values this body pass already
                    // computes.
                    .onChange(of: focusedRowIndex) { oldValue, newValue in
                        BandFocusDiagnosticRecorder.shared.recordFocus(
                            old: oldValue, new: newValue,
                            positionIDAtFocus: bandScrollPosition.viewID(type: String.self),
                            context: bandDiagnosticContext(vm: vm)
                        )
                    }
                    // Run 56: deliberately NO `.scrollClipDisabled()` and no
                    // mask on this scroll view. The scroll view's default
                    // clipping is the band's frame bound: content cannot
                    // paint outside the band's frame — in particular not up
                    // into the hero zone, where the row above the focused
                    // row physically sits at every rest (the Run 54 audit:
                    // un-clipped since Run 30, the spill was hidden only by
                    // the old frame mask's presence, and Run 54's removal of
                    // that mask exposed it). The modifier's standing job in
                    // this codebase is room for the focus lift and ring, and
                    // the band already holds that room inside its frame (see
                    // the Run 56 paragraph in `tvContentView`'s comment), so
                    // the bound costs the lift nothing. The bottom fade is
                    // no longer the scroll view's either: each section fades
                    // itself at the render layer (`BandBottomFade`, applied
                    // in `homeSections`).
                    // tvOS only: the move it answers is the focus engine handing Up to the tab bar. On the Mac
                    // the hero rebuilds its buttons on every page, focus left the first row each time, and
                    // the page jumped back to the top while someone was scrolling it.
                    .onChange(of: focusedRowIndex) { oldValue, newValue in
                        // Scroll to top only on a real top-row → tab-bar arrival, gated two ways:
                        // 1. oldValue == 0: the focus engine routes Up to the tab bar only from the top row; a row-N→nil (N>0) is a transient while focus passes between rows, not a tab-bar arrival.
                        // 2. 200ms debounce: even a legit row-0→tab-bar transition (and a down-scroll past row 0) passes through nil for a beat; 200ms outlasts those transients but still feels immediate.
                        scrollResetTask?.cancel()
                        // 3. A card's context menu takes focus off the row the same way; scrolling then
                        //    slid the page down under the lifted card, which read as the card jumping up.
                        if focusLeavesForMenu {
                            focusLeavesForMenu = false
                            if newValue == nil { return }
                        }
                        guard newValue == nil, oldValue == 0 else { return }
                        scrollResetTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(200))
                            guard !Task.isCancelled else { return }
                            withAnimation(.easeOut(duration: 0.25)) {
                                proxy.scrollTo("top", anchor: .top)
                            }
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.35), value: focusInRows)
                .onChange(of: focusedRowIndex) { _, newValue in
                    focusInRowsTask?.cancel()
                    if newValue != nil {
                        focusInRows = true
                    } else {
                        focusInRowsTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(300))
                            guard !Task.isCancelled else { return }
                            focusInRows = false
                        }
                    }
                }
                .onChange(of: focusedRowIndex) { _, newValue in
                    // Fork edit #8: a non-title row (genres, streaming providers,
                    // libraries) holds no Jellyfin item, so entering one drops the
                    // title and catalog heroes instead of leaving the previous title's
                    // hero standing frozen behind the tiles (Heston's Run 26 photo 2).
                    // Since Run 29 the tiles themselves report their own artwork for
                    // the backdrop, which this handler deliberately does not touch —
                    // it fires alongside the tile's focus report, in either order,
                    // and a tile carrying no artwork reports nil itself, which is
                    // what clears the backdrop for it. A title row's first focused
                    // card reports its item again on the way back, which restores
                    // that title's hero.
                    guard let newValue else { return }
                    let sections = vm.orderedSections()
                    guard sections.indices.contains(newValue) else { return }
                    switch sections[newValue] {
                    case .tags, .discoverProviders, .libraries:
                        browseFocusItem = nil
                        browseFocusCatalog = nil
                    default:
                        break
                    }
                }
            }
        }
        // The band reaches the screen's bottom edge; only the bottom safe area is
        // ignored, so the rows keep their overscan-safe side insets and the banner
        // keeps its top geometry.
        .ignoresSafeArea(.container, edges: .bottom)
        // Fork edit #8 (Run 29): the down-chevron at the screen's bottom edge — the
        // scroll hint that replaced the next-row peek. It stands while focus is in the
        // rows and a row exists below the focused one; on the last row there is nothing
        // to hint at and it goes. The detail pages' own fold marker, reused as-is.
        .overlay(alignment: .bottom) {
            ScrollHintChevron(isVisible: bandChevronVisible(vm: vm))
                .padding(.bottom, 12)
                // Fork edit #8 (Run 30): the 12 pt is measured from the screen's own
                // bottom edge, not the container's. The overlay's frame stops at the
                // container safe area, which left the chevron floating up over the
                // band's lower content (Heston's Run 29 test). Ignoring that safe
                // area on the chevron itself — the same move the backdrop makes to
                // paint edge to edge — drops it into the margin below the band's
                // posters, hard against the bottom edge.
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    /// Whether the band's down-chevron stands: focus in the rows, and not on the last
    /// section. (tvOS only — the state it reads is only ever driven there.)
    private func bandChevronVisible(vm: HomeViewModel) -> Bool {
        guard focusInRows, let focused = focusedRowIndex else { return false }
        return focused < vm.orderedSections().count - 1
    }

    /// Run 42: one band section's height, derived in the layout pass from the
    /// section data and the card-scale preference — no probes, no state,
    /// nothing written from a focus handler (the Runs 29–35 probe machinery
    /// is not coming back). Every term is a constant the row views themselves
    /// render with: the heading is a tvOS title3 (line height 56), the rows'
    /// own VStack spacing is 12, `RowScrollView` pays the tier's
    /// `rowVerticalPadding` (20) above and below its content, a media card
    /// under its image is the 8 pt gap plus its two caption lines (caption1
    /// 32, caption2 30, spaced 2), and the tile rows (genres, providers,
    /// libraries) draw the shared 16:9 tile, `LayoutMetrics.tileSize`. Card
    /// and tile heights scale with `cardScale` exactly as `MediaCard` and
    /// the tiles scale them. A section with no content in its scroller
    /// stands at the chrome alone; focus can never land on one, so that
    /// case is only here to keep the function total. The single exception
    /// is `.discoverProviders` with no visible providers, which renders no
    /// view at all — not even the chrome — and so returns 0 (see its case;
    /// Run 45 correction).
    private func bandSectionHeight(_ idx: Int, vm: HomeViewModel) -> CGFloat? {
        let sections = vm.orderedSections()
        guard sections.indices.contains(idx) else { return nil }
        // tvOS-only helper: the tier selector ignores the size class there.
        let metrics = LayoutMetrics.current(nil)
        let scale = dependencies.appearancePreferences.cardScale
        // Heading (56) + the row VStack's spacing (12) + the scroller's
        // vertical padding (20 above and below): every row's fixed chrome.
        let chrome: CGFloat = 56 + 12 + 2 * metrics.rowVerticalPadding
        // A media card below its image: the 8 pt gap plus caption (32), 2,
        // caption2 (30).
        let captionBlock: CGFloat = 8 + 32 + 2 + 30
        func mediaHeight(_ style: MediaCardStyle) -> CGFloat {
            chrome + metrics.size(for: style).height * scale + captionBlock
        }
        switch sections[idx] {
        case .media(let row) where row.type == .upcoming:
            // UpcomingRow's cards are the landscape card wearing the same
            // caption block as every other media card.
            return row.items.isEmpty ? chrome : mediaHeight(.landscape)
        case .media(let row):
            guard !row.items.isEmpty else { return chrome }
            // The same style expression `homeSections` hands the row itself.
            return mediaHeight(ArtworkShape.style(for: row.items, default: row.type.cardStyle))
        case .tags(let tagRow):
            return tagRow.tags.isEmpty
                ? chrome
                : chrome + metrics.tileSize(cardScale: scale).height
        case .discoverProviders:
            // Mirrors `homeSections`: zero-match providers are hidden, and a
            // row with none visible renders nothing at all — heading
            // included, since the whole row sits inside the same
            // `if !visibleProviders.isEmpty` — so its height is 0, not the
            // chrome. (Run 45 correction, Heston-approved: this case
            // returned the chrome through Run 44. The fade mask never
            // queries this section — focus cannot land on a section with
            // nothing focusable in it — so the correction is
            // behavior-neutral for Runs 42–44; Run 45's windowing is the
            // first consumer that asks every section for its height, and
            // there a placeholder must equal the rendered height exactly.)
            let visibleProviders = CatalogProviders.networks.filter { provider in
                let count = vm.providerItemCounts[provider.id]
                return count == nil || count! > 0
            }
            return visibleProviders.isEmpty
                ? 0
                : chrome + metrics.tileSize(cardScale: scale).height
        case .trakt(let row):
            guard !row.entries.isEmpty else { return chrome }
            // TraktHomeRow's cards are poster cards with the same caption
            // block — except a catalog `SeerrMediaCard` whose entry carries
            // no year drops its caption2 line entirely (the card renders
            // that line only when a year exists), so a row with no owned
            // card and no year anywhere stands one line (30 + 2) shorter.
            let fullHeight = mediaHeight(.poster)
            let hasFullHeightCard = row.entries.contains { entry in
                switch entry {
                case .owned:
                    return true
                case .catalog(_, let media):
                    return media.displayYear != nil
                }
            }
            return hasFullHeightCard ? fullHeight : fullHeight - (30 + 2)
        case .libraries(let libraries):
            return libraries.isEmpty
                ? chrome
                : chrome + metrics.tileSize(cardScale: scale).height
        }
    }

    // DIAGNOSTIC-ONLY — remove before any corrective build.
    /// The band diagnostic recorder's context, built from values the
    /// body pass already computes — read-only arithmetic over the
    /// ordered sections, run on focus changes only. Per section it
    /// carries the slot frame and the natural height
    /// (`bandSectionHeight`'s own terms), the focus frame
    /// `BandFocusSection` declares since Run 59 (the slot frame, for
    /// every rendered section), the horizontal scroller's content
    /// height as the band renders it (Run 58's 12 pt top padding on
    /// landscape rows, the tier's full padding elsewhere; the card
    /// view from `bandSectionHeight`'s terms), and the card-top the
    /// centred-content model predicts inside the slot (the Run 60
    /// plan audit's S-C model: the scroller is the section's one
    /// greedy child, so its content centres in the height the slot
    /// leaves it).
    private func bandDiagnosticContext(vm: HomeViewModel) -> BandFocusDiagnosticContext {
        let sections = vm.orderedSections()
        let metrics = LayoutMetrics.current(nil)
        let scale = dependencies.appearancePreferences.cardScale
        let slot = bandSlotHeight(vm: vm)
        // bandSectionHeight's fixed chrome: the heading (56), the row
        // VStack's spacing (12), and the scroller's vertical padding
        // twice over.
        let chrome: CGFloat = 56 + 12 + 2 * metrics.rowVerticalPadding
        let described: [BandFocusDiagnosticSection] = sections.indices.map { idx in
            let natural = bandSectionHeight(idx, vm: vm) ?? 0
            guard natural > 0 else {
                // The one section that renders no view at all (empty
                // .discoverProviders): every frame is 0.
                return BandFocusDiagnosticSection(
                    index: idx, id: sections[idx].id, frameHeight: 0,
                    naturalHeight: 0, focusFrameHeight: 0,
                    scrollerContentHeight: 0, predictedCardTop: 0)
            }
            // The card view's own height, from bandSectionHeight's
            // terms: everything above the fixed chrome.
            let cardView = max(0, natural - chrome)
            // The scroller's top padding as the band renders it:
            // Run 58's 12 on landscape rows (UpcomingRow always;
            // HorizontalMediaRow when its style resolves landscape),
            // the tier's full padding everywhere else.
            let topPadding: CGFloat
            switch sections[idx] {
            case .media(let row) where row.type == .upcoming:
                topPadding = 12
            case .media(let row):
                topPadding = ArtworkShape.style(for: row.items, default: row.type.cardStyle) == .landscape
                    ? 12 : metrics.rowVerticalPadding
            default:
                topPadding = metrics.rowVerticalPadding
            }
            let content = topPadding + cardView + metrics.rowVerticalPadding
            // The centred-content prediction: heading (56) and spacing
            // (12) are fixed at the section's top; the scroller takes
            // the slot's remaining height and centres its content in
            // it, so the card stands half the slack below the
            // scroller's top edge.
            let slack = max(0, slot - 56 - 12 - content)
            let cardTop = 56 + 12 + topPadding + slack / 2
            return BandFocusDiagnosticSection(
                index: idx, id: sections[idx].id, frameHeight: slot,
                naturalHeight: natural, focusFrameHeight: slot,
                scrollerContentHeight: content, predictedCardTop: cardTop)
        }
        return BandFocusDiagnosticContext(
            cardScale: scale, bandHeight: currentBandHeight,
            slotHeight: slot,
            noticePresent: !vm.unreachableServerNames.isEmpty,
            sections: described)
    }
    #endif

    /// Run 47: the one uniform height every band section is framed to (see
    /// `tvContentView`). Derived from `bandSectionHeight`'s own terms, not
    /// new numbers: the tallest value that function can return for any
    /// section kind is a poster media row - chrome plus the poster card
    /// plus the caption block - because the poster is the tallest card in
    /// `LayoutMetrics`, the tile rows reuse the shorter landscape height,
    /// and a full-height Trakt row is the poster term itself. The live
    /// maximum over the sections on the page, as `bandSectionHeight`
    /// measures them, is folded in so the slot can never sit below a
    /// section actually present. Off tvOS there is no band, `slotted` is
    /// never set, and this is never consulted, so it returns 0.
    private func bandSlotHeight(vm: HomeViewModel) -> CGFloat {
        #if os(tvOS)
        let metrics = LayoutMetrics.current(nil)
        let scale = dependencies.appearancePreferences.cardScale
        // The same terms `bandSectionHeight` builds from: the fixed
        // chrome (heading 56, the row VStack's spacing 12, the scroller's
        // vertical padding twice over) and the caption block under a
        // media card (the 8 pt gap, caption 32, 2, caption2 30).
        let chrome: CGFloat = 56 + 12 + 2 * metrics.rowVerticalPadding
        let captionBlock: CGFloat = 8 + 32 + 2 + 30
        let tallestKind = chrome + metrics.size(for: .poster).height * scale + captionBlock
        let tallestPresent = vm.orderedSections().indices
            .compactMap { bandSectionHeight($0, vm: vm) }.max() ?? 0
        return max(tallestKind, tallestPresent)
        #else
        return 0
        #endif
    }

    /// The Home sections (the unreachable-servers line, then every row), shared by the
    /// iOS scrolling page and the tvOS band so the two can never drift apart in what
    /// they show. In the band each row also carries its section id, which the band
    /// scrolls to the top when the row takes focus. (Run 42: the rows render at full
    /// opacity everywhere — the band's per-row opacity gating is gone; the band's
    /// fade mask in `tvContentView` is what hides the unfocused rows now. Run 47: the
    /// tvOS band passes `slotted`, and each section below then carries one extra
    /// `.frame` line pinning it to the uniform slot height from `bandSlotHeight`;
    /// with `slotted` off the frame's height is nil and constrains nothing, so the
    /// iOS page's rows keep their natural heights exactly as before.)
    @ViewBuilder
    private func homeSections(vm: HomeViewModel, slotted: Bool = false) -> some View {
        // Run 47: the uniform slot height, computed once for the whole pass
        // when the tvOS band asks for it; nil - and never computed - on the
        // iOS page, whose rows keep their natural heights.
        let slotHeight: CGFloat? = slotted ? bandSlotHeight(vm: vm) : nil
        if !vm.unreachableServerNames.isEmpty {
            CombinedHomeNotice(serverNames: vm.unreachableServerNames)
                .opacity(focusInRows ? 0 : 1)
                .animation(.easeInOut(duration: 0.3), value: focusInRows)
        }
        ForEach(Array(vm.orderedSections().enumerated()), id: \.element.id) { idx, section in
        switch section {
        case .media(let row) where row.type == .upcoming:
            UpcomingRow(
                items: row.items,
                imageURLProvider: { vm.imageURL(for: $0, rowType: row.type) },
                onItemSelected: { item in
                    if item.type == .movie {
                        selectedItem = item
                        return
                    }
                    // The episode has no page of its own yet, so the card opens its show.
                    guard let seriesID = item.seriesId else { return }
                    var series = JellyfinItem(seriesStub: seriesID, name: item.seriesName ?? "")
                    series.serverID = item.serverID
                    selectedItem = series
                },
                itemLabel: { vm.serverLabel(forItem: $0, in: row) },
                verbatimTitle: vm.customTitle(forRow: row.id),
                // Run 58 (P2): the band's landscape rows take the tighter
                // scroller top padding; the iOS page (slotted false)
                // keeps the tier's full 20, as does every other host.
                scrollerTopPadding: slotted ? 12 : nil,
                onItemFocused: { noteBrowseFocus($0) }
            )
            .focused($focusedRowIndex, equals: idx)
            .id(section.id)
            .bandBottomFade(enabled: slotted, isActive: focusInRows)
            .frame(height: slotHeight, alignment: .top)
            .bandFocusSection(enabled: slotted)

        case .media(let row):
            let cwImage = row.type.usesBackdrop
                ? dependencies.appearancePreferences.continueWatchingImage
                : .still
            let rowStyle = ArtworkShape.style(for: row.items, default: row.type.cardStyle)
            HorizontalMediaRow(
                title: row.type.localizedTitle,
                verbatimTitle: vm.customTitle(forRow: row.id)
                    ?? (row.isCollectionShelf
                    ? [row.libraryName ?? "", vm.serverLabel(forRow: row)].compactMap { $0 }.joined(separator: " · ")
                    : row.type == .libraryLatest
                    ? String(
                        format: String(
                            localized: "home.libraryLatest.format",
                            defaultValue: "Latest in %@"
                        ),
                        [row.libraryName ?? "", vm.serverLabel(forRow: row)].compactMap { $0 }.joined(separator: " · ")
                    )
                    : nil),
                items: row.items,
                imageURLProvider: {
                    vm.imageURL(
                        for: $0,
                        rowType: row.type,
                        cwImage: cwImage,
                        spoilerSafe: needsSpoilerSafeArtwork($0, cwImage: cwImage)
                    )
                },
                fallbackURLProvider: cwImage == .thumb
                    ? {
                        vm.fallbackImageURL(
                            for: $0,
                            cwImage: cwImage,
                            spoilerSafe: needsSpoilerSafeArtwork($0, cwImage: cwImage)
                        )
                    }
                    : nil,
                onItemSelected: { selectedItem = $0 },
                cardStyle: rowStyle,
                showsSeriesArtwork: cwImage != .still,
                itemLabel: { vm.serverLabel(forItem: $0, in: row) },
                onShowAll: showAllFilter(for: row).map { filter in { selectedFilter = filter } },
                // Run 58 (P2): landscape rows only — poster and square
                // rows keep the full top padding, as does the iOS page.
                scrollerTopPadding: slotted && rowStyle == .landscape ? 12 : nil,
                onItemFocused: { noteBrowseFocus($0) }
            )
            .environment(\.dropSeries, row.type == .continueWatching || row.type == .nextUp
                ? DropSeriesAction { item in
                    DroppedSeriesStore.drop(item, fallbackServerID: vm.serverID, scope: vm.homeScope)
                    withAnimation(.easeInOut(duration: 0.25)) { vm.removeDroppedSeries() }
                }
                : nil)
            .environment(\.removeSeriesHistory, row.type == .continueWatching || row.type == .nextUp
                ? DropSeriesAction { historyRemovalItem = $0 }
                : nil)
            .focused($focusedRowIndex, equals: idx)
            .id(section.id)
            .bandBottomFade(enabled: slotted, isActive: focusInRows)
            .frame(height: slotHeight, alignment: .top)
            .bandFocusSection(enabled: slotted)

        case .tags(let tagRow):
            TagRow(
                title: tagRow.type.localizedTitle,
                verbatimTitle: vm.customTitle(forRow: tagRow.id),
                tags: tagRow.tags,
                onTagSelected: { tagData in
                    selectedFilter = makeFilter(for: tagData, type: tagRow.type)
                },
                onTagFocused: { noteTileFocus(artworkURL: $0.heroBackdropURL ?? $0.backdropURL) }
            )
            .focused($focusedRowIndex, equals: idx)
            .id(section.id)
            .bandBottomFade(enabled: slotted, isActive: focusInRows)
            .frame(height: slotHeight, alignment: .top)
            .bandFocusSection(enabled: slotted)

        case .discoverProviders:
            // Hide zero-match tiles. nil count = not yet computed, so first-run shows everything until the background precompute fills the dict and empties fade out.
            let visibleProviders = CatalogProviders.networks.filter { provider in
                let count = vm.providerItemCounts[provider.id]
                return count == nil || count! > 0
            }
            if !visibleProviders.isEmpty {
                CatalogProviderRow(
                    titleKey: HomeRowType.discoverProviders.localizedTitle,
                    verbatimTitle: vm.customTitle(forRow: HomeRowType.discoverProviders.rawValue),
                    providers: visibleProviders,
                    onSelect: { provider in
                        selectedFilter = makeJellyfinFilter(for: provider)
                    },
                    backdropFor: { provider in
                        vm.providerBackdrops[provider.id]
                    },
                    onProviderFocused: { provider in
                        noteTileFocus(artworkURL: vm.providerHeroBackdrops[provider.id]
                            ?? vm.providerBackdrops[provider.id])
                    }
                )
                .focused($focusedRowIndex, equals: idx)
                .id(section.id)
                .bandBottomFade(enabled: slotted, isActive: focusInRows)
                .frame(height: slotHeight, alignment: .top)
                .bandFocusSection(enabled: slotted)
                }

        case .trakt(let row):
            TraktHomeRow(
                row: row.type == .traktWatchlist
                    ? TraktHomeRowData(
                        type: row.type,
                        id: row.id,
                        listName: vm.customTitle(forRow: row.type.rawValue),
                        entries: row.entries
                    )
                    : row,
                imageURLProvider: { vm.imageURL(for: $0, rowType: row.type) },
                onItemSelected: { selectedItem = $0 },
                onCatalogSelected: { selectedCatalogMedia = $0 },
                onItemFocused: { noteBrowseFocus($0) },
                onCatalogFocused: { noteCatalogFocus($0) }
            )
            .focused($focusedRowIndex, equals: idx)
            .id(section.id)
            .bandBottomFade(enabled: slotted, isActive: focusInRows)
            .frame(height: slotHeight, alignment: .top)
            .bandFocusSection(enabled: slotted)

        case .libraries(let libraries):
            LibraryRow(
                titleKey: HomeRowType.myMedia.localizedTitle,
                verbatimTitle: vm.customTitle(forRow: HomeRowType.myMedia.rawValue),
                libraries: libraries,
                label: { vm.serverLabel(forLibrary: $0) },
                onSelect: { library in
                    selectedFilter = makeLibraryFilter(for: library)
                },
                onLibraryFocused: { library in
                    noteTileFocus(artworkURL: dependencies.jellyfinImageService
                        .libraryArtworkURL(for: library, maxWidth: ImageWidth.fullBleed))
                }
            )
            .focused($focusedRowIndex, equals: idx)
            .id(section.id)
            .bandBottomFade(enabled: slotted, isActive: focusInRows)
            .frame(height: slotHeight, alignment: .top)
            .bandFocusSection(enabled: slotted)
        }
        }
    }

    /// Pairs a tile key with the session; nil before a user is resolved, which leaves the grid uncached rather than caching under a guess.
    private func cacheScope(_ key: String) -> FilterCacheScope? {
        appState.cacheIdentity.map { FilterCacheScope(key: key, identity: $0) }
    }

    /// A genre or provider tile's cache slot: the combined one when servers are combined, so the
    /// grid and the precompute that pre-warms it agree on one slot (Sodalite#85).
    private func homeTileScope(_ key: String) -> FilterCacheScope? {
        guard let vm = viewModel, vm.sources.count > 1 else { return cacheScope(key) }
        return FilterCacheScope(key: key, identity: vm.feedIdentity)
    }

    private var combinedSources: [HomeSource]? {
        guard let sources = viewModel?.sources, sources.count > 1 else { return nil }
        return sources
    }

    private func makeJellyfinFilter(for provider: CatalogProvider) -> FilterDestination {
        // A provider tile filters the LOCAL library by Studio (pipe-joined aliases catch "Disney+" and "Walt Disney Pictures"), augmented by the smart-provider TMDB watch-provider hint so studio-tag-less titles surface (Modern Family on Disney+, Bluey via Ludo Studio).
        let region = Locale.current.region?.identifier ?? "US"
        return FilterDestination(
            title: provider.name,
            query: ItemQuery(
                includeItemTypes: [.movie, .series],
                sortBy: "SortName",
                sortOrder: "Ascending",
                limit: 200,
                studioNames: provider.jellyfinStudioNames,
                // Card fields only, and the same set the provider precompute writes into this
                // tile's FilterCache entry: the grid and its pre-warmed cache must hold the same
                // shape of item, else a tap swaps one for the other (Sodalite#68).
                fields: JellyfinEndpoint.homeRowFields
            ),
            smartProviderID: provider.tmdbWatchProviderID,
            smartProviderRegion: region,
            cacheScope: homeTileScope(FilterCacheKey.Home.provider(id: provider.id, region: region)),
            sources: combinedSources
        )
    }

    /// The full list behind a capped "All Movies" / "All Series" row; nil while the row is not full,
    /// since it then already shows everything there is.
    private func showAllFilter(for row: HomeRowData) -> FilterDestination? {
        if row.isCollectionShelf { return collectionShelfFilter(for: row) }
        guard row.type == .allMovies || row.type == .allSeries,
              row.items.count >= HomeMerger.limit(for: row.type, mergedContinueWatching: false) else { return nil }
        return allItemsFilter(row.type == .allMovies ? .movie : .series)
    }

    /// Every movie or every series on every combined server, alphabetical. The grid behind both the
    /// rows' Show All and My Media's "All" tiles (Sodalite#240), so the two share one cache slot and
    /// one remembered sort.
    private func allItemsFilter(_ type: ItemType) -> FilterDestination {
        let rowType: HomeRowType = type == .movie ? .allMovies : .allSeries
        return FilterDestination(
            title: String(localized: type == .movie ? "home.allMovies" : "home.allSeries"),
            query: ItemQuery(
                includeItemTypes: [type],
                sortBy: "SortName",
                sortOrder: "Ascending",
                limit: 50,
                fields: JellyfinEndpoint.homeRowFields
            ),
            cacheScope: homeTileScope(FilterCacheKey.Home.row(rowType.rawValue)),
            sortScope: sortScopeID.map { LibrarySortScope.homeRow(rowType.rawValue, scope: $0) },
            sources: combinedSources
        )
    }

    /// A shelf that filled its fetch has more folders behind it: the whole library, in the same
    /// one-level, server-ordered shape the row asked for.
    private func collectionShelfFilter(for row: HomeRowData) -> FilterDestination? {
        guard let libraryID = row.libraryID,
              row.items.count >= HomeViewModel.collectionShelfQuery(libraryID: libraryID).limit ?? 0
        else { return nil }
        let library = JellyfinLibrary(
            id: libraryID, name: row.libraryName ?? "", collectionType: "boxsets", imageTags: nil, serverID: row.serverID
        )
        return FilterDestination(
            title: library.name,
            query: HomeViewModel.collectionShelfQuery(libraryID: libraryID, limit: 50),
            cacheScope: FilterCacheScope(
                key: FilterCacheKey.Home.row(row.id),
                identity: viewModel?.gridIdentity(forLibrary: library) ?? appState.cacheIdentity
                    ?? CacheIdentity(serverID: "", userID: "")
            ),
            serverID: viewModel?.sources.first(where: { $0.serverID == row.serverID && !$0.isActive })?.serverID
        )
    }

    private func makeFilter(for tag: TagCardData, type: HomeRowType) -> FilterDestination {
        FilterDestination(
            title: tag.name,
            query: ItemQuery(
                includeItemTypes: [.movie, .series],
                sortBy: "SortName",
                sortOrder: "Ascending",
                limit: 50,
                genres: [tag.name],
                // Mirrors precomputeGenreCaches, which pre-warms this exact cache key.
                fields: JellyfinEndpoint.homeRowFields
            ),
            // Without a cache scope FilteredGridView.init falls to the empty-state branch with isLoading=true on every visit (the brief flash on opening a genre tile). Tag name is a stable enough key, once the session is in the scope: "Action" is the same name on every server.
            cacheScope: homeTileScope(FilterCacheKey.Home.genre(name: tag.name)),
            sortScope: sortScopeID.map { LibrarySortScope.genre(name: tag.name, scope: $0) },
            sources: combinedSources
        )
    }

    private func makeLibraryFilter(for library: JellyfinLibrary) -> FilterDestination {
        if let type = MyMediaLibraries.aggregateType(library) { return allItemsFilter(type) }
        let grouping = HomeRowConfig.collectionGrouping(scope: appState.profileKey?.storageScope ?? "")
        let query = MyMediaLibraries.gridQuery(
            for: library, grouping: grouping,
            scopesCollections: MyMediaLibraries.scopesCollections(library, among: viewModel?.myMediaLibraries ?? [])
        )
        return FilterDestination(
            title: library.name,
            query: query,
            cacheScope: FilterCacheScope(
                key: FilterCacheKey.Home.library(id: library.id, grouping: grouping),
                identity: viewModel?.gridIdentity(forLibrary: library) ?? appState.cacheIdentity
                    ?? CacheIdentity(serverID: "", userID: "")
            ),
            sortScope: sortScopeID.map { LibrarySortScope.library(id: library.id, scope: $0) },
            hidesAudioPlaylists: MyMediaLibraries.hidesAudioPlaylists(library.libraryType),
            serverID: viewModel?.sources.first(where: { $0.serverID == library.serverID && !$0.isActive })?.serverID
        )
    }

    /// Profile scope the sort choice is filed under; nil only before a session exists, which is also
    /// when no tile can be tapped.
    private var sortScopeID: String? {
        appState.profileKey?.storageScope
    }
}

struct FilterDestination: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let query: ItemQuery
    /// TMDB watch-provider id augmenting the studio filter with Jellyseerr's live "streaming now" list, picking up studio-tag-less titles (Modern Family on Disney+, Suits on Netflix). nil runs only the studio match.
    var smartProviderID: Int?
    /// ISO 3166-1 alpha-2 region for smartProviderID; TMDB watch-provider data is region-specific (Disney+ DE != US), defaults to Locale.current.
    var smartProviderRegion: String?
    /// Where FilteredGridView caches this tile's results: the key, independent of smartProviderID so broadcast-only tiles (ABC/NBC/CBS) still cache and feed the empty-tile-hide pass, plus the session that fetched them. nil leaves the tile uncached.
    var cacheScope: FilterCacheScope?
    /// Where the grid's sort choice is stored (Sodalite#78); nil leaves the tile on Title A-Z without a control.
    var sortScope: LibrarySortScope?
    /// Playlists view only: drop the audio playlists the type filter cannot separate (see FilteredGridView).
    var hidesAudioPlaylists = false
    /// The secondary server a combined Home's library tile belongs to; nil browses the active one.
    var serverID: String? = nil
    /// A combined Home's servers for a genre or provider tile; the grid pages through all of them.
    var sources: [HomeSource]? = nil

    // Identity is the per-instance id; the sources carry services, which have no equality.
    static func == (lhs: FilterDestination, rhs: FilterDestination) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}


/// One quiet line above the shelf naming the servers that did not answer this round (Sodalite#85).
private struct CombinedHomeNotice: View {
    let serverNames: [String]

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }

    var body: some View {
        Text(String(
            format: String(localized: "home.serverUnreachable.format", defaultValue: "%@ is not reachable right now"),
            serverNames.formatted(.list(type: .and))
        ))
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.leading, metrics.rowLeading(shellPaysLeading: shellPaysLeading))
        .padding(.trailing, metrics.rowInset)
    }
}

/// Keeps `HomeView.playerCoverUp` current from the player presence notification (audit FR-BRW-1).
private struct PlayerCoverTracker: ViewModifier {
    @Binding var isUp: Bool

    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: .playerModalPresenceDidChange)) { _ in
            isUp = PlayerModalPresence.isPlayerCoverUp
            // The modal chain can still list the player in its didDisappear; look once more.
            if isUp {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    isUp = PlayerModalPresence.isPlayerCoverUp
                }
            }
        }
    }
}

#if os(tvOS)
/// Fork edit #8 (Run 48): the Home band's own shell-bar driver — a band-local
/// stand-in for the shared `DrivesShellBar` (TopBarShell.swift), doing the same
/// three duties for this one scroll view, except that the scroll position it
/// claims is the band's own id-capable one (`HomeView.bandScrollPosition`)
/// instead of a private edge-anchored one. A scroll view can be governed by
/// only one scroll position, and the row-pin now scrolls by section id, so the
/// band can no longer borrow the shared modifier: its private position would
/// either silently override the pin's or be overridden by it, and its Menu
/// scroll-to-top — which the band's own scroll-reset does not cover (that one
/// fires only on a top-row exit; a Menu press from a deeper row leaves
/// `focusedRowIndex` N → nil) — would be lost with it. So the band carries the
/// duties itself, replicated line for line from `DrivesShellBar`:
///
/// - the `.scrollPosition` claim, now on the caller's binding;
/// - the geometry report to the shell: the clamped content offset, computed
///   and clamped exactly as there, handed to the same `shellBarScroll`
///   environment value the shared modifier reads;
/// - the Menu scroll-to-top: the same `shellBarScrollToTop` environment
///   signal, answered with the same `scrollTo(edge: .top)` inside the same
///   0.25 easeOut.
///
/// The shared modifier is untouched and still serves every other page,
/// including the iOS Home page above. Nothing here reads the position for
/// layout, and the position's only writes are the row-pin's, this Menu
/// answer's, and the system's own write-backs.
private struct BandDrivesShellBar: ViewModifier {
    @Environment(\.shellBarScroll) private var shellBarScroll
    @Environment(\.shellBarScrollToTop) private var scrollToTop
    @Binding var position: ScrollPosition

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            // Clamped here as well, so the action stops firing once the bar is fully up.
            // DIAGNOSTIC-ONLY — remove before any corrective build:
            // the transform returns a sample struct so the diagnostic
            // recorder can retain the unclamped geometry alongside the
            // shell value. The shell still receives exactly the value
            // the standing expression computes, from the same
            // expression; the recorder call after it writes no view
            // state (the recorder is a plain reference type that no
            // view observes).
            .onScrollGeometryChange(for: BandScrollGeometrySample.self) { geometry in
                let raw = geometry.contentOffset.y + geometry.contentInsets.top
                return BandScrollGeometrySample(
                    shellOffset: min(max(raw, 0), TopBarMetrics.travel),
                    rawScrolledDistance: (raw * 10).rounded() / 10,
                    contentOffsetY: (geometry.contentOffset.y * 10).rounded() / 10,
                    contentInsetTop: (geometry.contentInsets.top * 10).rounded() / 10
                )
            } action: { _, sample in
                shellBarScroll?.report(sample.shellOffset)
                BandFocusDiagnosticRecorder.shared.recordGeometry(
                    sample, positionID: position.viewID(type: String.self))
            }
            .onChange(of: scrollToTop) {
                withAnimation(.easeOut(duration: 0.25)) {
                    position.scrollTo(edge: .top)
                }
            }
    }
}

extension View {
    /// Marks the Home band's scroll view as the one the top bar rides with,
    /// claiming the band's own scroll position for it (Run 48). The band-local
    /// counterpart of `drivesShellBar()`; see `BandDrivesShellBar`.
    func bandDrivesShellBar(position: Binding<ScrollPosition>) -> some View {
        modifier(BandDrivesShellBar(position: position))
    }
}

// DIAGNOSTIC-ONLY — remove before any corrective build.
// The band focus / scroll-settle diagnostic (the parked diagnostic
// spec, rebased to Run 59 by the Run 60 plan audit): a non-observable
// recorder that logs the band's focus transitions and settled scroll
// geometry to LogTap, so the entry mis-rest, the heading clip and
// the heading-to-card gap can be measured on device instead of
// theorised about. The recorder is a plain reference type with no
// observable or view state of any kind; nothing in any view body
// reads anything it holds, so nothing it does can invalidate a view,
// feed a layout pass, or alter a focus or scroll decision. Its only
// outputs are LogTap lines, and its only async act is the snapshot
// task below, which writes nothing but PLATEAU / SETTLE lines.
private struct BandScrollGeometrySample: Equatable {
    /// The clamped value `BandDrivesShellBar` hands the shell bar —
    /// the standing expression, unchanged.
    let shellOffset: CGFloat
    /// contentOffset.y + contentInsets.top, unclamped, rounded to
    /// 0.1 pt in the transform so sub-tenth layout noise does not
    /// manufacture samples.
    let rawScrolledDistance: CGFloat
    let contentOffsetY: CGFloat
    let contentInsetTop: CGFloat
}

private struct BandFocusDiagnosticSection: Equatable {
    let index: Int
    /// HomeSection.id — the same string the band's scroll position
    /// uses as the section's view id.
    let id: String
    /// The slot height, or 0 for the one section that renders no
    /// view (empty .discoverProviders).
    let frameHeight: CGFloat
    /// bandSectionHeight's value for the section.
    let naturalHeight: CGFloat
    /// The frame BandFocusSection declares since Run 59: the slot
    /// frame, for every rendered section.
    let focusFrameHeight: CGFloat
    /// The horizontal scroller's content height as the band renders
    /// it (its vertical padding plus the card view).
    let scrollerContentHeight: CGFloat
    /// The card-top the centred-content model predicts for this
    /// section, in section coordinates (Run 60 plan audit, S-C).
    let predictedCardTop: CGFloat
}

private struct BandFocusDiagnosticContext: Equatable {
    let cardScale: CGFloat
    let bandHeight: CGFloat
    let slotHeight: CGFloat
    /// CombinedHomeNotice in the stack: its height is in no table,
    /// so expected tops are not computable while it stands.
    let noticePresent: Bool
    let sections: [BandFocusDiagnosticSection]

    /// The stack's pitch: the slot height plus the LazyVStack's
    /// 40 pt spacing.
    var pitch: CGFloat { slotHeight + 40 }

    /// The content-space top of the section at `index`: the stack's
    /// 12 pt top padding plus every earlier section's frame and
    /// spacing. Nil while the notice stands (see `noticePresent`).
    func expectedTop(of index: Int) -> CGFloat? {
        guard !noticePresent, sections.indices.contains(index) else { return nil }
        var top: CGFloat = 12
        for section in sections where section.index < index {
            top += section.frameHeight + 40
        }
        return top
    }
}

@MainActor
private final class BandFocusDiagnosticRecorder {
    static let shared = BandFocusDiagnosticRecorder()
    private init() {}

    private var seq = 0
    private var epoch = 0
    private var epochOpen = false
    private var lastContext: BandFocusDiagnosticContext?
    private var emittedContext: BandFocusDiagnosticContext?
    private var lastFocusValue: Int?
    private var focusPath: [String] = []
    private var focusPathTruncated = false
    private var latestSample: BandScrollGeometrySample?
    private var latestPositionID: String?
    private var positionIDPath: [String] = []
    private var sampleCount = 0
    private var lastActivity: TimeInterval = 0
    private var plateauEmitted = false
    private var snapshotTask: Task<Void, Never>?

    private func mono() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func fmt(_ value: CGFloat) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(format: "%.1f", rounded)
    }

    private func fmt(_ value: CGFloat?) -> String {
        guard let value else { return "nil" }
        return fmt(value)
    }

    private func note(_ body: String) {
        seq += 1
        LogTap.shared.note("[BandDiag] v=1 \(body) seq=\(seq) mono=\(String(format: "%.3f", mono()))")
    }

    private func emitConfig(_ context: BandFocusDiagnosticContext) {
        let sections = context.sections.map { section in
            "\(section.index){id=\(section.id.debugDescription),frame=\(fmt(section.frameHeight)),natural=\(fmt(section.naturalHeight)),focus=\(fmt(section.focusFrameHeight)),content=\(fmt(section.scrollerContentHeight)),cardTop=\(fmt(section.predictedCardTop))}"
        }.joined(separator: "; ")
        note("kind=CONFIG scale=\(fmt(context.cardScale)) band=\(fmt(context.bandHeight)) slot=\(fmt(context.slotHeight)) pitch=\(fmt(context.pitch)) topPad=12 notice=\(context.noticePresent) sections=\"\(sections)\"")
    }

    /// One app-visible focus transition, from the diagnostic observer
    /// in tvContentView. Observer only: it assigns nothing outside
    /// this recorder.
    func recordFocus(old: Int?, new: Int?,
                     positionIDAtFocus: String?,
                     context: BandFocusDiagnosticContext) {
        lastContext = context
        if emittedContext != context {
            emittedContext = context
            emitConfig(context)
        }
        noteActivity()
        if focusPath.count < 32 {
            focusPath.append("\(old.map { String($0) } ?? "nil")>\(new.map { String($0) } ?? "nil")")
        } else {
            focusPathTruncated = true
        }
        lastFocusValue = new
        if let positionIDAtFocus { notePositionID(positionIDAtFocus) }
        let oldID = old.flatMap { idx -> String? in
            context.sections.indices.contains(idx) ? context.sections[idx].id : nil
        }
        let newID = new.flatMap { idx -> String? in
            context.sections.indices.contains(idx) ? context.sections[idx].id : nil
        }
        note("kind=FOCUS epoch=\(epoch) old=\(old.map { String($0) } ?? "nil") new=\(new.map { String($0) } ?? "nil") oldID=\(oldID.map { $0.debugDescription } ?? "nil") newID=\(newID.map { $0.debugDescription } ?? "nil") posIDAtFocus=\(positionIDAtFocus.map { $0.debugDescription } ?? "nil")")
    }

    /// One geometry sample, from BandDrivesShellBar's existing
    /// callback. Retains only: the latest sample, the latest observed
    /// position id, the epoch's id path and sample count. Emits
    /// nothing.
    func recordGeometry(_ sample: BandScrollGeometrySample, positionID: String?) {
        let geometryChanged = latestSample.map {
            $0.rawScrolledDistance != sample.rawScrolledDistance
                || $0.contentOffsetY != sample.contentOffsetY
                || $0.contentInsetTop != sample.contentInsetTop
        } ?? true
        latestSample = sample
        if geometryChanged { noteActivity() }
        if let positionID, notePositionID(positionID) { noteActivity() }
        if epochOpen { sampleCount += 1 }
    }

    @discardableResult
    private func notePositionID(_ id: String) -> Bool {
        guard id != latestPositionID else { return false }
        latestPositionID = id
        if epochOpen, positionIDPath.last != id {
            positionIDPath.append(id)
            if positionIDPath.count > 16 {
                positionIDPath.removeFirst(positionIDPath.count - 16)
            }
        }
        return true
    }

    private func noteActivity() {
        if !epochOpen {
            epoch += 1
            epochOpen = true
            focusPath = []
            focusPathTruncated = false
            positionIDPath = latestPositionID.map { [$0] } ?? []
            sampleCount = 0
            plateauEmitted = false
            startSnapshotTask()
        }
        lastActivity = mono()
    }

    private func startSnapshotTask() {
        guard snapshotTask == nil else { return }
        snapshotTask = Task { @MainActor in
            while epochOpen {
                try? await Task.sleep(for: .milliseconds(100))
                guard epochOpen else { break }
                let quiet = mono() - lastActivity
                if quiet < 0.250 { plateauEmitted = false }
                if quiet >= 0.250, !plateauEmitted {
                    plateauEmitted = true
                    emitSnapshot(kind: "PLATEAU", quiet: quiet)
                }
                if quiet >= 0.900 {
                    emitSnapshot(kind: "SETTLE", quiet: quiet)
                    epochOpen = false
                }
            }
            snapshotTask = nil
        }
    }

    private func emitSnapshot(kind: String, quiet: TimeInterval) {
        var expected: CGFloat?
        var delta: CGFloat?
        var sectionTop: CGFloat?
        var headingClip: CGFloat?
        var nextTop: CGFloat?
        var nextOpacity: CGFloat?
        if let context = lastContext, let sample = latestSample, let focus = lastFocusValue {
            expected = context.expectedTop(of: focus)
            if let expected {
                let d = expected - sample.rawScrolledDistance
                delta = d
                // The focused section's top in band coordinates:
                // 0 at the band's top edge, negative above it.
                sectionTop = sample.rawScrolledDistance - expected
                headingClip = min(max(d, 0), 56)
                // The next rendered section below the focused one,
                // and its BandBottomFade opacity under the shipped
                // visible-fraction derivation: the fraction of its
                // rendered frame inside the band, remapped over the
                // fade's tenth (Run 57's formula; Run 60 plan audit).
                if let next = context.sections.first(where: { $0.index > focus && $0.frameHeight > 0 }),
                   let nextExpected = context.expectedTop(of: next.index) {
                    let top = nextExpected - sample.rawScrolledDistance
                    nextTop = top
                    let visible = max(0, min(top + next.frameHeight, context.bandHeight) - max(top, 0))
                    let fraction = next.frameHeight > 0 ? visible / next.frameHeight : 0
                    nextOpacity = min(max((fraction - 0.10) / (1 - 0.10), 0), 1)
                }
            }
        }
        let path = focusPath.joined(separator: ", ")
        note("kind=\(kind) epoch=\(epoch) focus=\(lastFocusValue.map { String($0) } ?? "nil") focusPath=\"\(path)\"\(focusPathTruncated ? " pathTruncated=true" : "") posID=\(latestPositionID.map { $0.debugDescription } ?? "nil") posIDPath=\"\(positionIDPath.joined(separator: ">"))\" rawD=\(fmt(latestSample?.rawScrolledDistance)) contentOffsetY=\(fmt(latestSample?.contentOffsetY)) insetTop=\(fmt(latestSample?.contentInsetTop)) expectedD=\(fmt(expected)) delta=\(fmt(delta)) sectionTop=\(fmt(sectionTop)) headingClip=\(fmt(headingClip)) nextTop=\(fmt(nextTop)) nextOpacity=\(fmt(nextOpacity)) samples=\(sampleCount) quietMs=\(Int((quiet * 1000).rounded()))")
    }
}
#endif

/// Fork edit #8 (Run 57; placement reconciled in Run 59): a focus
/// section for each band section — the second of Run 57's three fixes,
/// aimed at the Run 56 symptom audit's S1 (the first landscape row's
/// heading clipped at the band's top edge until a left/right press) and
/// S3 (a down-press from that row skipping a whole row).
///
/// `.focusSection()` is Apple's documented remedy for both halves of
/// that pair: the focus engine scrolls a focus section into view AS A
/// UNIT as focus enters it — the heading included, where the bare engine
/// guarantees only the focused card's reveal, and the heading is a
/// non-focusable sibling 88 pt above the card (audit S1) — and it
/// directs directional focus INTO the group, delivering it to the
/// nearest focusable descendant in the direction of travel, instead of
/// resolving the move purely geometrically past the group (audit S3;
/// the rows' own `focusSectionCompat()` on their scrollers, upstream's
/// Sodalite#80 fix, guards the same failure one level down, inside the
/// row — this is the section-level group above it, heading and row
/// together).
///
/// The placement is the point — and it changed in Run 59. Run 57
/// applied the modifier to the section view itself, INSIDE the uniform
/// slot frame (before the `.frame` in each `homeSections` chain), so
/// the focus section's frame was the section's natural frame — heading
/// plus row at the section kind's own height — and NOT the 609/510 pt
/// slot. The Run 58 plan audit (§P3) found the asymmetry that
/// placement created: for poster sections the two frames coincide
/// (609 = 609, a geometric no-op, and no poster entry was ever
/// flagged), but for landscape and tile sections the focus section
/// declared a 442.6/370.6 pt frame inside the placed 609 pt slot,
/// while the band's scroll targets are the PLACED slot views
/// (`.scrollTargetLayout()`) — on those hops the engine held two
/// frames for one section, the audit's leading candidate for the
/// residual landscape entry hitch (P3) that survived Run 57. Run 59
/// moves the modifier AFTER the `.frame` in each chain, so the focus
/// section's frame IS the placed slot frame, identical to the frame
/// the scroll target uses for the same section — one frame per
/// section, for every kind. The band's fade keeps the natural frame:
/// `BandBottomFade` still sits inside the slot on the section view
/// itself, exactly where Run 57 put it; only this modifier moved.
/// Slots, section order, and focus handlers are all exactly as they
/// were.
///
/// Gated exactly as the band's fade is: `enabled` is the sections'
/// `slotted` flag, which only the tvOS band passes, so the iOS page's
/// sections never carry it; and the modifier applies
/// `focusSectionCompat()`, the codebase's own tvOS-only shim, so the
/// platform gate holds even where the flag would not. It changes no
/// layout, writes no state, and runs no handler — it only declares a
/// focus environment over a frame that already exists.
private struct BandFocusSection: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.focusSectionCompat()
        } else {
            content
        }
    }
}

extension View {
    /// Applies the band's per-section focus section (Run 57); see
    /// `BandFocusSection`.
    func bandFocusSection(enabled: Bool) -> some View {
        modifier(BandFocusSection(enabled: enabled))
    }
}

/// Fork edit #8 (Run 56; re-keyed Run 57): the tvOS band's per-section
/// bottom fade — the FADE half of the split that replaced the Run 42–55
/// frame mask (the BOUND half is the band scroll view's own default
/// clipping; see `tvContentView`).
///
/// Each band section sets its own opacity at the render layer, as a pure
/// function of how much of it stands inside the band: the section's
/// VISIBLE FRACTION — the part of its own frame inside the scroll view's
/// viewport, over its frame height — remapped so a fraction at or below
/// `invisibleFraction` counts as not present at all. The modifier is
/// applied to the section view itself, INSIDE the uniform slot frame, so
/// the frame it reads is the section's natural frame (heading plus row,
/// at the section kind's own height), never the slot's: a landscape
/// section's fraction is taken over its 442.6 pt of content, not over
/// the 609 pt slot whose dead tail the section never paints.
///
/// Run 56 keyed the opacity to the section's TOP crossing the slot
/// height, fading to clear over the 40 pt spacing. That satisfied both
/// rest states exactly (focused section solid, next section clear), but
/// the Run 56 symptom audit (S2) proved it could never be SEEN to fade
/// a departing row: on an up-glide the leaving section's top traverses
/// the window only when at most 91 pt of it (51 at the window's end)
/// remains inside the band — its bulk has already left at full opacity
/// and been clipped away, so the row "just disappears." The fraction
/// keying traverses the whole of a section's visible exit instead, in
/// either direction: as the section slides out — through the bottom on
/// an up-glide, through the top on a down-glide — its visible part
/// shrinks over its full height of travel and the opacity follows it
/// down; an entering section fades in symmetrically. At the rest states
/// the guarantees are the ones Run 56 chose, reached by the fraction
/// instead of the window: the focused section stands wholly inside the
/// band (fraction 1, opacity 1, any section kind, either card scale),
/// and the next section's sliver inside the frame — none at all at
/// 1.3 since Run 58's band trim (its top stands at 649, below the
/// 640 frame's bottom edge; fraction 0), 30 pt at 1.0 (at most 0.10,
/// the tiles row) — sits at or under
/// `invisibleFraction` and remaps to exactly 0: the no-peek rule, by
/// construction rather than by measuring where the scroll came to
/// rest. The honest cost, named in the S2 audit: a section in transit
/// is partially transparent AS A UNIT — no per-section opacity can
/// reproduce the old mask's per-pixel dissolve.
///
/// The effect runs after layout and reads only layout: no state is
/// written, no geometry is reported anywhere, no timer samples anything
/// (the Runs 30–32 and 52 machinery stays banned). It is deliberately
/// NOT keyed to focus: a section's opacity follows its position through
/// the glide itself, in the same rendering pass as the scroll, so there
/// is no second animation to double-expose against it (the Run 41/42
/// lesson).
///
/// Outside the band the modifier is inert twice over: `enabled` is the
/// sections' `slotted` flag, which only the tvOS band passes, so the
/// iOS page's sections never carry the effect; and in the band's banner
/// shape (`isActive` false — focus not yet in the rows) every section
/// renders at full opacity, exactly as it did under the frame mask's
/// plain-black outside shape.
private struct BandBottomFade: ViewModifier {
    let enabled: Bool
    let isActive: Bool

    /// The visible fraction at or below which a section counts as not
    /// present: the largest rest sliver any section kind shows inside
    /// the band is the 1.0 tiles row's 30 pt of 310 (0.097), so a tenth
    /// puts every kind's sliver at exactly 0 while a section that is
    /// genuinely arriving crosses the line almost at once. The remap
    /// (fraction − this) / (1 − this) keeps the fade continuous — the
    /// opacity reaches 0 exactly as the fraction reaches the line,
    /// rather than snapping there.
    private static var invisibleFraction: CGFloat { 0.10 }

    func body(content: Content) -> some View {
        if enabled {
            content.visualEffect { content, proxy in
                // The section's frame and the scroll view's bounds, both
                // in the scroll view's own coordinate space, so the
                // space's origin (the content offset) cancels out of
                // the viewport-relative edges.
                let frame = proxy.frame(in: .scrollView(axis: .vertical))
                let bounds = proxy.bounds(of: .scrollView(axis: .vertical))
                let origin = bounds?.minY ?? 0
                let viewportHeight = bounds?.height ?? frame.height
                let minY = frame.minY - origin
                let maxY = frame.maxY - origin
                let visible = max(0, min(maxY, viewportHeight) - max(minY, 0))
                let fraction = frame.height > 0 ? visible / frame.height : 0
                let opacity = isActive
                    ? min(max((fraction - Self.invisibleFraction) / (1 - Self.invisibleFraction), 0), 1)
                    : 1.0
                return content.opacity(opacity)
            }
        } else {
            content
        }
    }
}

extension View {
    /// Applies the band's per-section bottom fade (Run 56; re-keyed to
    /// the visible fraction in Run 57); see `BandBottomFade`.
    func bandBottomFade(enabled: Bool, isActive: Bool) -> some View {
        modifier(BandBottomFade(enabled: enabled, isActive: isActive))
    }
}
