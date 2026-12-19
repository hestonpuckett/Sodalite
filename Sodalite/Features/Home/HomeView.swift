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

    /// The tvOS band's fallback height: tall enough for the tallest row at the standard
    /// card size (a poster row runs ~490 pt with its heading and captions), with air under
    /// shorter landscape rows. The hero zone takes whatever of the screen is left. Used
    /// until the focused row has been measured; `settledBandHeight` does the real work.
    private static var bandHeight: CGFloat { 580 }

    /// What the band adds under the focused row: the 40 pt inter-row spacing alone, so the
    /// band fits the focused row exactly (Run 29 took the next row's peek back out at
    /// Heston's ask — Runs 26–28 carried a slice of the next row at the band's foot as
    /// the scroll hint, latterly 95 pt; the hint is now the down-chevron at the screen's
    /// bottom edge, see `bandChevronVisible`).
    private static var bandPeekAllowance: CGFloat { 40 }

    /// Fork edit #8 (Run 31): how much of the large-card hero lift `heroInfoLift`
    /// hands back. Run 30 lifted the info block by the focused row's whole card
    /// growth (~99 pt for a poster row at the 1.3 scale); on Heston's TV the block
    /// then sat a touch high, so the lift keeps the growth minus these 24 pt
    /// (~75 pt for a poster row), render-only as before.
    private static var largePosterLiftTrim: CGFloat { 24 }

    /// Fork edit #8: each band section's measured height, by section index, probed by the
    /// sections themselves (see `bandHeightProbe`). Lets the band size to the focused row
    /// plus the peek allowance whatever that row's card shape is, instead of one fixed
    /// height that leaves tall air under short rows and none under poster rows.
    @State private var bandRowHeights: [Int: CGFloat] = [:]

    /// Fork edit #8 (Run 30): the row focus last actually held, as opposed to
    /// `focusedRowIndex`, which passes through nil on every row-to-row hop. The band's
    /// opacity, its chevron and its height chase this instead. Reading the raw focus
    /// state, a hop flashed every row to full opacity for a beat — the opacity helper
    /// returns 1 when no row is focused, and the band's scroll view is unclipped, so
    /// the whole stack painted across the screen — and swung the band's height to the
    /// incoming row's in the same transaction as the scroll that revealed it, two
    /// eased motions over the same 0.35 s fighting over the row's on-screen position.
    /// On the TV both read as the same fault: jitter while scrolling, posters washing
    /// over the hero.
    @State private var bandFocusIndex: Int?

    /// The band height the layout actually wears. Run 30 moved it on a 300 ms timer
    /// after focus rested, gliding 0.35 s — and on the TV that broke the next
    /// down-press (Run 31): the glide resizes this frame and, through it, the hero
    /// zone's complementary frame, so for ~650 ms after every landing the layout is
    /// still moving when the viewer presses Down again, and the press is spent
    /// against geometry in motion; only the second, later press, delivered once
    /// everything is stable, moves focus. Since Run 31 the height is set to the
    /// incoming row's target synchronously in the focus-change handler, unanimated
    /// — final before the scroll that reveals the row begins, so the scroll still
    /// runs against a fixed frame (Run 30's goal) and nothing moves afterwards.
    /// `scheduleBandHeightSettle` survives only as the late-measurement correction.
    /// Sits at the fallback height until focus first lands.
    @State private var settledBandHeight: CGFloat = HomeView.bandHeight
    @State private var bandHeightSettleTask: Task<Void, Never>?

    /// The band's height for a row: its measured height plus the peek allowance,
    /// clamped so an unusually tall or short row can never squeeze the hero zone off
    /// the screen. Falls back to the fixed height until the row has been measured.
    private func bandHeightTarget(for idx: Int) -> CGFloat {
        guard let height = bandRowHeights[idx] else { return Self.bandHeight }
        return min(max(height + Self.bandPeekAllowance, 360), 700)
    }

    /// The late-measurement correction (Run 31): when a row's first probe lands —
    /// or a card-scale change in Settings re-measures it — while focus is resting
    /// on that row, the band may still be wearing the fallback height the focus
    /// handler had to use. Once the row has been measured and focus has rested on
    /// it for 300 ms (the same hold `focusInRows` keeps on the way out), snap —
    /// deliberately unanimated, the Run 30 glide being what ate the next press —
    /// to the row's true target. A hop to another row cancels the pending
    /// correction; the hop's own handler sets the height itself.
    private func scheduleBandHeightSettle(for idx: Int) {
        bandHeightSettleTask?.cancel()
        bandHeightSettleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let target = bandHeightTarget(for: idx)
            guard target != settledBandHeight else { return }
            settledBandHeight = target
        }
    }

    /// Collects the band sections' probed heights (see `bandRowHeights`).
    private struct BandRowHeightKey: PreferenceKey {
        static var defaultValue: [Int: CGFloat] = [:]
        static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    /// A clear probe sized to a band section, reporting the section's height upward.
    private func bandHeightProbe(_ idx: Int) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(key: BandRowHeightKey.self, value: [idx: proxy.size.height])
        }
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
                FocusHeroBackdrop(item: browseFocusItem, catalog: browseFocusCatalog,
                                  artworkURL: browseFocusArtwork)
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
    /// overview, over the ambient backdrop) stands in the zone instead, every row but the
    /// focused one fades out of the band, and the band scrolls the focused row to its top,
    /// heading and all. The band is the page's own scroll view given a one-row window; the
    /// rows' focus and horizontal scrolling machinery is untouched, and their stack is a
    /// plain VStack here so the next row down is always mounted for the focus engine to
    /// land on. iOS keeps the single scrolling page above, byte for byte.
    private func tvContentView(vm: HomeViewModel) -> some View {
        ScrollViewReader { proxy in
            GeometryReader { geo in
                VStack(spacing: 0) {
                    ZStack {
                        heroCarousel(vm: vm, isCovered: homeIsHidden || focusInRows)
                            .opacity(focusInRows ? 0 : 1)
                            .animation(.easeInOut(duration: 0.3), value: focusInRows)
                        // The info block's frame is unconditional — it fills the hero
                        // zone whenever the zone has its row-mode height — and its one
                        // gate is `focusInRows`, the same state that shapes the band
                        // (proven on device in Run 26: the band took its hero shape
                        // while this block, then gated on its own pair of debounced
                        // states inside the carousel's ZStack, never painted).
                        FocusHeroInfo(item: browseFocusItem, catalog: browseFocusCatalog,
                                      isActive: focusInRows)
                            .padding(.leading, 48)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            // Fork edit #8 (Run 30): with large cards on, the band
                            // grows by the focused row's card growth and the hero
                            // zone shrinks by the same amount, which drops the
                            // centred block toward the band by half of it — and in
                            // Heston's Run 29 test the posters still reached the
                            // description. The block lifts by the whole growth
                            // (see `heroInfoLift`), render-only, so nothing feeds
                            // back into the band's measurement.
                            .offset(y: -heroInfoLift(vm: vm))
                            .animation(.easeInOut(duration: 0.3), value: heroInfoLift(vm: vm))
                    }
                    .frame(height: focusInRows ? max(0, geo.size.height - settledBandHeight) : nil)

                    ScrollView(.vertical, showsIndicators: false) {
                        // Invisible zero-height scroll-to-top anchor for when focus leaves the rows.
                        Color.clear.frame(height: 0).id("top")
                        VStack(alignment: .leading, spacing: 40) {
                            homeSections(vm: vm)
                        }
                        .padding(.top, 12)
                        .padding(.bottom, 48)
                    }
                    .frame(height: focusInRows ? settledBandHeight : nil)
                    .onPreferenceChange(BandRowHeightKey.self) { heights in
                        bandRowHeights = heights
                        // A measurement landing for the row focus is resting on —
                        // its first probe, or a card-scale change made in Settings —
                        // re-settles the band to the row's true height. Mid-hop the
                        // raw focus state disagrees with the band's memory, which is
                        // what keeps this from firing while scrolling.
                        if let settled = bandFocusIndex, focusedRowIndex == settled {
                            scheduleBandHeightSettle(for: settled)
                        }
                    }
                    .drivesShellBar()
                    .scrollsUnderShellChrome()
                    // The rows clip themselves, so nothing spills over the band's edges.
                    .scrollClipDisabled()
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
                    .onChange(of: focusedRowIndex) { _, newValue in
                        // The band shows one row: bring the newly focused one to the band's
                        // top, so its heading and cards sit in the band together instead of
                        // wherever the reveal scroll happened to leave them.
                        guard let newValue else { return }
                        let sections = vm.orderedSections()
                        guard sections.indices.contains(newValue) else { return }
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(sections[newValue].id, anchor: .top)
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.35), value: focusInRows)
                // No animation keyed on `focusedRowIndex` any more (Run 30): it used
                // to glide the band height's follow-the-row resize, which put that
                // resize in the same transaction as the scroll revealing the row —
                // the jitter. Run 30 moved the resize to a settle after focus
                // rested; Run 31 moves it back into the focus change itself, but
                // unanimated — see `settledBandHeight` for why both animated
                // variants cost a press or a judder.
                .onChange(of: focusedRowIndex) { _, newValue in
                    // Fork edit #8 (Run 30): feed the band's focus memory. Only a
                    // row actually landed on counts — the nil a hop passes
                    // through, and the nil of focus leaving for the tab bar, both
                    // leave the band's shape untouched.
                    // Run 31: the band also takes the incoming row's height HERE,
                    // synchronously and unanimated, cancelling any pending
                    // late-measurement correction. The frame the scroll below
                    // animates against is therefore already final, and no layout
                    // motion follows the landing for the next press to be spent
                    // against — Run 30's deferred glide (300 ms hold + 0.35 s
                    // ease) kept both frames resizing for ~650 ms after every
                    // landing and ate the first down-press whole.
                    guard let newValue else { return }
                    bandFocusIndex = newValue
                    bandHeightSettleTask?.cancel()
                    settledBandHeight = bandHeightTarget(for: newValue)
                }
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
    /// section. Reads the band's focus memory rather than the raw focus state, so the
    /// nil a row-to-row hop passes through never blinks it out mid-scroll. (tvOS
    /// only — the state it reads is only ever driven there.)
    private func bandChevronVisible(vm: HomeViewModel) -> Bool {
        guard focusInRows, let focused = bandFocusIndex else { return false }
        return focused < vm.orderedSections().count - 1
    }

    /// Fork edit #8 (Run 30): how far the hero info block lifts when large cards are
    /// on — the focused row's card growth over its normal size, which is exactly the
    /// amount the band grew (and so the amount the hero zone shrank) when the setting
    /// scaled that row's cards: a poster row's cards grow 330 × 0.3 ≈ 99 pt, a
    /// landscape row's or a browse tile row's 202 × 0.3 ≈ 61 pt, a square row's
    /// 220 × 0.3 = 66 pt. The base heights are `LayoutMetrics`' own — the constants
    /// the cards are drawn at before `cardScale` — and the band's measured height for
    /// the row moves by the same figure, so the lift tracks the measurement rather
    /// than a guessed constant. With the setting off the scale is 1 and the lift is
    /// 0. The block is centred in the zone, so half the growth was coming out of the
    /// clearance under the description; lifting by the whole growth restores that
    /// clearance and banks the other half against the band's unclipped scroll.
    /// Run 31 hands 24 pt of the lift back (`largePosterLiftTrim`): the whole
    /// growth left the block sitting a touch high on Heston's TV.
    private func heroInfoLift(vm: HomeViewModel) -> CGFloat {
        let scale = dependencies.appearancePreferences.cardScale
        guard scale > 1, let idx = bandFocusIndex ?? focusedRowIndex else { return 0 }
        let sections = vm.orderedSections()
        guard sections.indices.contains(idx) else { return 0 }
        let cardBaseHeight: CGFloat
        switch sections[idx] {
        case .media(let row):
            cardBaseHeight = LayoutMetrics.tv
                .size(for: ArtworkShape.style(for: row.items, default: row.type.cardStyle)).height
        case .trakt(_):
            // Trakt rows draw poster cards (MediaCard in .poster, SeerrMediaCard).
            cardBaseHeight = LayoutMetrics.tv.posterSize.height
        case .tags(_), .discoverProviders, .libraries(_):
            // The browse tiles draw at the landscape size, scaled whole.
            cardBaseHeight = LayoutMetrics.tv.landscapeSize.height
        }
        return max(0, cardBaseHeight * (scale - 1) - Self.largePosterLiftTrim)
    }
    #endif

    /// Fork edit #8 rework: a Home row's opacity in the tvOS band — while the band is in
    /// its hero shape, the focused row is visible and the rest fade out around it. (Runs
    /// 26–28 also kept the row below visible, for the peek at the band's foot; Run 29
    /// removed the peek for the chevron, so the row below fades with the rest.)
    /// `focusInRows` is only ever driven on tvOS, so off tvOS (and before focus first
    /// lands) this is always 1 and every row shows, exactly as it always has.
    /// Run 30: the comparison reads the band's focus memory, not the raw focus state —
    /// the raw state passes through nil on every hop, and the nil used to read as "no
    /// row focused" and flash every row back to full opacity for a beat mid-scroll.
    private func bandRowOpacity(_ idx: Int) -> Double {
        guard focusInRows, let focused = bandFocusIndex else { return 1 }
        return idx == focused ? 1 : 0
    }

    /// The Home sections (the unreachable-servers line, then every row), shared by the
    /// iOS scrolling page and the tvOS band so the two can never drift apart in what
    /// they show. In the band each row also carries its section id (the band scrolls it
    /// to the top when it takes focus) and its band opacity.
    @ViewBuilder
    private func homeSections(vm: HomeViewModel) -> some View {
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
                onItemFocused: { noteBrowseFocus($0) }
            )
            .focused($focusedRowIndex, equals: idx)
            .id(section.id)
            .opacity(bandRowOpacity(idx))
            .animation(.easeInOut(duration: 0.3), value: bandRowOpacity(idx))
            .background { bandHeightProbe(idx) }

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
            .opacity(bandRowOpacity(idx))
            .animation(.easeInOut(duration: 0.3), value: bandRowOpacity(idx))
            .background { bandHeightProbe(idx) }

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
            .opacity(bandRowOpacity(idx))
            .animation(.easeInOut(duration: 0.3), value: bandRowOpacity(idx))
            .background { bandHeightProbe(idx) }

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
                .opacity(bandRowOpacity(idx))
                .animation(.easeInOut(duration: 0.3), value: bandRowOpacity(idx))
                .background { bandHeightProbe(idx) }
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
            .opacity(bandRowOpacity(idx))
            .animation(.easeInOut(duration: 0.3), value: bandRowOpacity(idx))
            .background { bandHeightProbe(idx) }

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
            .opacity(bandRowOpacity(idx))
            .animation(.easeInOut(duration: 0.3), value: bandRowOpacity(idx))
            .background { bandHeightProbe(idx) }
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
