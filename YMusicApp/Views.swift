import SwiftUI

struct SongRow: View {
    let song: Song
    @EnvironmentObject var player: PlayerService
    @EnvironmentObject var library: LibraryStore
    var queue: [Song] = []
    @State private var downloadMsg: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: song.thumbnailURL)) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.3) }
                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title).lineLimit(2).font(.subheadline).bold()
                Text(song.artist).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !song.durationText.isEmpty { Text(song.durationText).font(.caption).foregroundStyle(.secondary) }
            if library.isFavorite(song) { Image(systemName: "heart.fill").foregroundStyle(accentRed).font(.caption) }
            if library.localURL(for: song) != nil { Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green).font(.caption) }
        }
        .contentShape(Rectangle())
        .onTapGesture { Task { await player.play(song: song, queue: queue.isEmpty ? [song] : queue) } }
        .contextMenu {
            Button { library.toggleFavorite(song) } label: { Label(library.isFavorite(song) ? "お気に入り解除" : "お気に入り", systemImage: "heart") }
            Button { Task { downloadMsg = await player.download(song: song) } } label: { Label("ダウンロード", systemImage: "arrow.down.circle") }
            ForEach(library.playlists) { pl in
                Button { addToPlaylist(pl, song: song) } label: { Label("「\(pl.name)」に追加", systemImage: "list.bullet") }
            }
            if let u = URL(string: "https://music.youtube.com/watch?v=\(song.id)") {
                Link(destination: u) { Label("YouTube Musicで開く", systemImage: "safari") }
            }
        }
        .alert("ダウンロード", isPresented: Binding(get: { downloadMsg != nil }, set: { if !$0 { downloadMsg = nil } })) {
            Button("OK") { downloadMsg = nil }
        } message: { Text(downloadMsg ?? "") }
    }
    private func addToPlaylist(_ pl: Playlist, song: Song) {
        if let idx = library.playlists.firstIndex(where: { $0.id == pl.id }) {
            library.remember(song)
            if !library.playlists[idx].songIds.contains(song.id) { library.playlists[idx].songIds.append(song.id) }
        }
    }
}

struct HomeView: View {
    @State private var songs: [Song] = []
    @State private var loading = true
    @State private var error: String? = nil
    var body: some View {
        NavigationStack {
            Group {
                if loading { ProgressView("読み込み中…") }
                else if let error { VStack(spacing: 12) { Text(error).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center); Button("再試行") { Task { await load() } } } .padding() }
                else {
                    List(songs) { song in SongRow(song: song, queue: songs).listRowBackground(Color.clear) }
                        .listStyle(.plain).refreshable { await load() }
                }
            }
            .navigationTitle("YMusic")
        }
        .task { if songs.isEmpty { await load() } }
    }
    private func load() async {
        loading = true; error = nil
        do { songs = try await Innertube.homeRecommendations(); if songs.isEmpty { error = "おすすめを取得できませんでした。検索タブをお試しください。" } }
        catch { self.error = "取得失敗: \(error.localizedDescription)" }
        loading = false
    }
}

struct SearchView: View {
    @State private var query = ""
    @State private var results: [Song] = []
    @State private var loading = false
    @State private var message: String? = nil
    var body: some View {
        NavigationStack {
            VStack {
                HStack {
                    TextField("曲名・アーティスト名", text: $query).textFieldStyle(.roundedBorder).onSubmit { Task { await run() } }
                    Button("検索") { Task { await run() } }.buttonStyle(.borderedProminent).tint(accentRed)
                }.padding()
                if loading { ProgressView(); Spacer() }
                else if let message { Text(message).font(.caption).foregroundStyle(.secondary).padding(); Spacer() }
                else { List(results) { song in SongRow(song: song, queue: results).listRowBackground(Color.clear) }.listStyle(.plain) }
            }
            .navigationTitle("検索")
        }
    }
    private func run() async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        loading = true; message = nil
        do { results = try await Innertube.search(query: query); if results.isEmpty { message = "結果が見つかりませんでした" } }
        catch { message = "検索失敗: \(error.localizedDescription)" }
        loading = false
    }
}

struct LibraryView: View {
    @EnvironmentObject var library: LibraryStore
    @State private var newPlaylistName = ""
    var body: some View {
        NavigationStack {
            List {
                Section("お気に入り") {
                    if library.favorites.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
                    ForEach(library.favorites) { SongRow(song: $0, queue: library.favorites) }
                }
                Section("プレイリスト") {
                    HStack {
                        TextField("新しいプレイリスト名", text: $newPlaylistName)
                        Button("作成") {
                            let name = newPlaylistName.trimmingCharacters(in: .whitespaces)
                            if !name.isEmpty { library.playlists.append(Playlist(name: name)); newPlaylistName = "" }
                        }.disabled(newPlaylistName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(library.playlists) { pl in
                        NavigationLink(pl.name) {
                            List {
                                ForEach(pl.songIds.compactMap { library.knownSongs[$0] }, id: \.id) { SongRow(song: $0, queue: pl.songIds.compactMap { library.knownSongs[$0] }) }
                            }.navigationTitle(pl.name)
                        }
                    }.onDelete { idx in library.playlists.remove(atOffsets: idx) }
                }
                Section("ダウンロード済み") {
                    if library.downloaded.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
                    ForEach(library.downloaded) { SongRow(song: $0, queue: library.downloaded) }
                        .onDelete { idx in for i in idx { library.removeDownload(library.downloaded[i]) } }
                }
                Section("再生履歴") {
                    if library.history.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
                    ForEach(library.history) { SongRow(song: $0, queue: library.history) }
                }
            }
            .navigationTitle("ライブラリ")
        }
    }
}

struct MiniPlayerView: View {
    @EnvironmentObject var player: PlayerService
    let onTap: () -> Void
    var body: some View {
        if let song = player.current {
            HStack(spacing: 10) {
                AsyncImage(url: URL(string: song.thumbnailURL)) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.3) }
                    .frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).lineLimit(1).font(.caption).bold()
                    Text(song.artist).lineLimit(1).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if player.isLoading { ProgressView() }
                Button { player.isPlaying ? player.pause() : player.resume() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3)
                }
                Button { player.playNext() } label: { Image(systemName: "forward.fill") }
            }
            .padding(10).background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 10).onTapGesture { onTap() }
        }
    }
}

struct PlayerView: View {
    @EnvironmentObject var player: PlayerService
    @EnvironmentObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 20) {
            Capsule().fill(.gray.opacity(0.4)).frame(width: 40, height: 5).padding(.top, 10)
            if let song = player.current {
                AsyncImage(url: URL(string: song.bestThumbnail)) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.25) }
                    .frame(width: 300, height: 300).clipShape(RoundedRectangle(cornerRadius: 20)).shadow(radius: 12)
                VStack(spacing: 6) {
                    Text(song.title).font(.title3).bold().multilineTextAlignment(.center).lineLimit(3)
                    Text(song.artist).foregroundStyle(.secondary)
                }.padding(.horizontal)
                VStack {
                    Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1))
                        .tint(accentRed)
                    HStack { Text(format(player.currentTime)); Spacer(); Text(format(player.duration)) }.font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 28)
                HStack(spacing: 36) {
                    Button { player.playPrevious() } label: { Image(systemName: "backward.fill").font(.title2) }
                    Button { player.isPlaying ? player.pause() : player.resume() } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 64)).foregroundStyle(accentRed)
                    }
                    Button { player.playNext() } label: { Image(systemName: "forward.fill").font(.title2) }
                }
                HStack(spacing: 28) {
                    Button { library.toggleFavorite(song) } label: {
                        Image(systemName: library.isFavorite(song) ? "heart.fill" : "heart").foregroundStyle(accentRed)
                    }
                    Button { Task { _ = await player.download(song: song) } } label: { Image(systemName: "arrow.down.circle") }
                    if let u = URL(string: "https://music.youtube.com/watch?v=\(song.id)") {
                        Link(destination: u) { Image(systemName: "safari") }
                    }
                }.font(.title3)
                Spacer()
            } else {
                Spacer(); Text("再生中の曲はありません").foregroundStyle(.secondary); Spacer()
            }
        }
        .presentationDetents([.large])
    }
    private func format(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
    }
}
