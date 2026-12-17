import Foundation

/// One title on the watchlist or a personal list, as much as a card needs.
nonisolated struct TraktListItem: Codable, Sendable, Hashable, Identifiable {
    enum Kind: String, Codable, Sendable { case movie, show }
    let kind: Kind
    let ids: TraktIDs
    let title: String?
    let year: Int?
    let posterURL: URL?
    /// The hero facts for a title the server does not have (fork edit #8, Run 29): Trakt's own
    /// fanart, logo and the `extended=full` text, decoded from the same list payload as the
    /// poster. All optional and absent from snapshots cached before they were read, which
    /// decode as nil and simply leave the hero on its poster fallback until the next refresh.
    let backdropURL: URL?
    let logoURL: URL?
    let overview: String?
    let runtimeMinutes: Int?
    let rating: Double?
    let certification: String?

    var id: String { "\(kind.rawValue)-\(TraktKey.keys(ids).first ?? title ?? "?")" }

    init(kind: Kind, ids: TraktIDs, title: String?, year: Int?, posterURL: URL?,
         backdropURL: URL? = nil, logoURL: URL? = nil, overview: String? = nil,
         runtimeMinutes: Int? = nil, rating: Double? = nil, certification: String? = nil) {
        self.kind = kind
        self.ids = ids
        self.title = title
        self.year = year
        self.posterURL = posterURL
        self.backdropURL = backdropURL
        self.logoURL = logoURL
        self.overview = overview
        self.runtimeMinutes = runtimeMinutes
        self.rating = rating
        self.certification = certification
    }

    init?(_ entry: TraktListEntry) {
        if let movie = entry.movie {
            self.kind = .movie
            self.ids = movie.ids
            self.title = movie.title
            self.year = movie.year
            self.posterURL = movie.images?.posterURL
            self.backdropURL = movie.images?.backdropURL
            self.logoURL = movie.images?.logoURL
            self.overview = movie.overview
            self.runtimeMinutes = movie.runtime
            self.rating = movie.rating
            self.certification = movie.certification
        } else if let show = entry.show {
            self.kind = .show
            self.ids = show.ids
            self.title = show.title
            self.year = show.year
            self.posterURL = show.images?.posterURL
            self.backdropURL = show.images?.backdropURL
            self.logoURL = show.images?.logoURL
            self.overview = show.overview
            self.runtimeMinutes = show.runtime
            self.rating = show.rating
            self.certification = show.certification
        } else {
            return nil
        }
    }
}

nonisolated struct TraktListsSnapshot: Codable, Sendable, Equatable {
    struct List: Codable, Sendable, Equatable, Identifiable {
        let id: Int
        let name: String
        let items: [TraktListItem]
    }
    var watchlist: [TraktListItem] = []
    var lists: [List] = []

    func isOnWatchlist(_ ids: TraktIDs) -> Bool {
        let keys = Set(TraktKey.keys(ids))
        return watchlist.contains { !keys.isDisjoint(with: TraktKey.keys($0.ids)) }
    }
}

/// Per-profile files under Caches: the watchlist and lists for the Home rows, and the watched
/// snapshot the sync compares against. Caches, because it comes back from Trakt, apart from what
/// Sodalite pushed (`pushed`): losing that resends rejected entries once. The sync windows are not
/// here but in the keychain session, so a purge never turns a sync into a first one.
enum TraktCacheStore {
    private static func directory(_ profile: ProfileKey) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let safe = profile.storageScope.replacingOccurrences(of: ":", with: "_")
        return caches.appendingPathComponent("trakt", isDirectory: true).appendingPathComponent(safe, isDirectory: true)
    }

    static func load<T: Decodable>(_ type: T.Type, name: String, profile: ProfileKey) -> T? {
        guard let url = directory(profile)?.appendingPathComponent(name),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, name: String, profile: ProfileKey) {
        guard let dir = directory(profile), let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
    }

    static func removeAll(_ profile: ProfileKey) {
        guard let dir = directory(profile) else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    static let lists = "lists.json"
    /// Per show: the `last_watched_at` the progress was read at, and its watched seasons.
    static let showProgress = "show-progress.json"
    /// v2: a v1 snapshot was built from the seasonless /sync/watched answer and holds no Trakt
    /// episodes, so it must not count as a previous sync. A new name makes the next sync read Trakt in
    /// full; it keeps the since and push windows of the session cursors.
    static let watched = "watched-v2.json"
}
