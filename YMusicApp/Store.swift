import Foundation

@MainActor
final class LibraryStore: ObservableObject {
    @Published var favorites: [Song] = [] { didSet { save(favorites, key: "favorites") } }
    @Published var playlists: [Playlist] = [] { didSet { save(playlists, key: "playlists") } }
    @Published var history: [Song] = [] { didSet { save(history, key: "history") } }
    @Published var downloaded: [Song] = [] { didSet { save(downloaded, key: "downloaded") } }
    @Published var knownSongs: [String: Song] = [:] { didSet { save(knownSongs, key: "knownSongs") } }

    init() {
        favorites = load("favorites") ?? []
        playlists = load("playlists") ?? []
        history = load("history") ?? []
        downloaded = load("downloaded") ?? []
        knownSongs = load("knownSongs") ?? [:]
    }
    private func save<T: Codable>(_ value: T, key: String) {
        if let d = try? JSONEncoder().encode(value) { UserDefaults.standard.set(d, forKey: "ymusic.\(key)") }
    }
    private func load<T: Codable>(_ key: String) -> T? {
        guard let d = UserDefaults.standard.data(forKey: "ymusic.\(key)") else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
    func remember(_ song: Song) { knownSongs[song.id] = song }
    func isFavorite(_ song: Song) -> Bool { favorites.contains { $0.id == song.id } }
    func toggleFavorite(_ song: Song) {
        remember(song)
        if isFavorite(song) { favorites.removeAll { $0.id == song.id } } else { favorites.insert(song, at: 0) }
    }
    func addHistory(_ song: Song) {
        remember(song)
        history.removeAll { $0.id == song.id }
        history.insert(song, at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
    }
    static var downloadsDir: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    func localURL(for song: Song) -> URL? {
        guard let name = (downloaded.first { $0.id == song.id }?.localFileName) ?? song.localFileName else { return nil }
        let u = Self.downloadsDir.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    func markDownloaded(_ song: Song, fileName: String) {
        var s = song; s.localFileName = fileName
        downloaded.removeAll { $0.id == song.id }; downloaded.insert(s, at: 0); remember(s)
    }
    func removeDownload(_ song: Song) {
        if let u = localURL(for: song) { try? FileManager.default.removeItem(at: u) }
        downloaded.removeAll { $0.id == song.id }
    }
}
