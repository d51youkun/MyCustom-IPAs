import Foundation

struct Song: Codable, Identifiable, Equatable, Hashable {
    var id: String // videoId
    var title: String
    var artist: String
    var album: String = ""
    var durationText: String = ""
    var thumbnailURL: String = ""
    var localFileName: String? = nil
    var bestThumbnail: String {
        thumbnailURL.replacingOccurrences(of: "w60-h60", with: "w540-h540")
            .replacingOccurrences(of: "w120-h120", with: "w540-h540")
    }
}

struct Playlist: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var songIds: [String] = []
}
