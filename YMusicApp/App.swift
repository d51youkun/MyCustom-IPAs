import SwiftUI

@main
struct YMusicApp: App {
    @StateObject private var library = LibraryStore()
    @StateObject private var player = PlayerService()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .onAppear { player.library = library }
        }
    }
}

let accentRed = Color(red: 1.0, green: 0.16, blue: 0.22)

struct RootView: View {
    @EnvironmentObject var player: PlayerService
    @State private var showPlayer = false
    var body: some View {
        ZStack(alignment: .bottom) {
            TabView {
                HomeView().tabItem { Label("ホーム", systemImage: "house.fill") }
                SearchView().tabItem { Label("検索", systemImage: "magnifyingglass") }
                LibraryView().tabItem { Label("ライブラリ", systemImage: "music.note.list") }
            }
            .tint(accentRed)
            if player.current != nil {
                MiniPlayerView { showPlayer = true }
                    .padding(.bottom, 52)
            }
        }
        .sheet(isPresented: $showPlayer) { PlayerView() }
        .alert("お知らせ", isPresented: Binding(get: { player.lastError != nil }, set: { if !$0 { player.lastError = nil } })) {
            Button("OK") { player.lastError = nil }
        } message: { Text(player.lastError ?? "") }
    }
}
