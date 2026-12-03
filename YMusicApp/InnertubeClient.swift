import Foundation

// Innertube (YouTube Music) client using the public WEB_REMIX / ANDROID keys
// that ship in the official web/Android clients. No user account is used.
enum Innertube {
    static let musicKey = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
    static let webKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"

    static var musicContext: [String: Any] {
        ["context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20240724.00.00", "hl": "ja", "gl": "JP"],
                     "user": ["lockedSafetyMode": false]],
         "playbackContext": ["contentPlaybackContext": ["vis": 0, "splay": false, " lactMilliseconds": "-1", "signatureTimestamp": 20073]],
         "racyCheckOk": true, "contentCheckOk": true]
    }

    static func post(path: String, key: String, body: [String: Any]) async throws -> [String: Any] {
        let url = URL(string: "https://music.youtube.com/youtubei/v1/\(path)?key=\(key)&prettyPrint=false")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "Innertube", code: (resp as? HTTPURLResponse)?.statusCode ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: "Innertube HTTP error"])
        }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    static func search(query: String) async throws -> [Song] {
        var body = musicContext
        body["query"] = query
        body["params"] = "EgWKAQIIAWoKEAoQAxAEEAUQCg%3D%3D" // songs filter
        let json = try await post(path: "search", key: musicKey, body: body)
        return Self.parseSongs(from: json)
    }

    static func homeRecommendations() async throws -> [Song] {
        var body = musicContext
        body["browseId"] = "FEmusic_home"
        let json = try await post(path: "browse", key: musicKey, body: body)
        var songs = Self.parseSongs(from: json)
        if songs.isEmpty {
            // Fallback: a popular query so the home tab is never blank offline of browse changes
            songs = (try? await search(query: "人気曲 2024")) ?? []
        }
        return songs
    }

    /// Resolve a playable audio stream URL via the player endpoint.
    /// Tries ANDROID then WEB_REMIX clients; returns nil when only ciphered
    /// formats are offered (iOS cannot decode signatureCipher without the
    /// player JS), which the UI reports honestly.
    static func streamURL(videoId: String) async throws -> URL? {
        let clients: [(String, [String: Any], String)] = [
            ("ANDROID", ["clientName": "ANDROID", "clientVersion": "19.29.37", "androidSdkVersion": 30, "hl": "ja", "gl": "JP"], webKey),
            ("WEB_REMIX", ["clientName": "WEB_REMIX", "clientVersion": "1.20240724.00.00", "hl": "ja", "gl": "JP"], musicKey),
            ("IOS", ["clientName": "IOS", "clientVersion": "19.29.1", "deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "17.5.1.21F90", "hl": "ja", "gl": "JP"], webKey),
        ]
        for (_, client, key) in clients {
            let body: [String: Any] = ["context": ["client": client], "videoId": videoId,
                                       "playbackContext": ["contentPlaybackContext": ["signatureTimestamp": 20073]],
                                       "racyCheckOk": true, "contentCheckOk": true]
            guard let json = try? await post(path: "player", key: key, body: body),
                  let streaming = json["streamingData"] as? [String: Any] else { continue }
            let formats = (streaming["adaptiveFormats"] as? [[String: Any]] ?? []) + (streaming["formats"] as? [[String: Any]] ?? [])
            let audio = formats.filter { ($0["mimeType"] as? String ?? "").hasPrefix("audio") }
                .sorted { (($0["bitrate"] as? Int) ?? 0) > (($1["bitrate"] as? Int) ?? 0) }
            if let urlStr = audio.first(where: { $0["url"] is String })?["url"] as? String, let u = URL(string: urlStr) { return u }
        }
        return nil
    }

    // MARK: - Loose JSON parsing: walk the tree collecting musicResponsiveListItemRenderer / musicTwoRowItemRenderer shapes
    static func parseSongs(from json: Any) -> [Song] {
        var out: [Song] = []
        var seen = Set<String>()
        func text(_ node: Any?) -> String {
            guard let d = node as? [String: Any] else { return "" }
            if let s = d["simpleText"] as? String { return s }
            if let runs = d["runs"] as? [[String: Any]] { return runs.compactMap { $0["text"] as? String }.joined() }
            return ""
        }
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any] ?? dict["musicTwoRowItemRenderer"] as? [String: Any] {
                    if let song = songFromItem(item, text: text), !seen.contains(song.id) {
                        seen.insert(song.id); out.append(song)
                    }
                }
                for v in dict.values { walk(v) }
            } else if let arr = node as? [Any] {
                for v in arr { walk(v) }
            }
        }
        func songFromItem(_ item: [String: Any], text: ([String: Any]?) -> String) -> Song? {
            // videoId: navigationEndpoint.watchEndpoint.videoId, or playlistItemData.videoId
            var videoId = ""
            if let pd = item["playlistItemData"] as? [String: Any], let v = pd["videoId"] as? String { videoId = v }
            if videoId.isEmpty, let nav = item["navigationEndpoint"] as? [String: Any],
               let watch = nav["watchEndpoint"] as? [String: Any], let v = watch["videoId"] as? String { videoId = v }
            if videoId.isEmpty, let menu = item["menu"] as? [String: Any] { _ = menu }
            guard !videoId.isEmpty else { return nil }
            var title = ""; var artist = ""; var duration = ""
            if let cols = item["flexColumns"] as? [[String: Any]], !cols.isEmpty {
                for (idx, col) in cols.enumerated() {
                    guard let renderer = col["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
                          let t = renderer["text"] as? [String: Any] else { continue }
                    let value = text(t)
                    if idx == 0 { title = value }
                    else if idx == 1 {
                        // byline runs separated by " • ": artist • album • duration
                        let parts = value.components(separatedBy: " • ")
                        artist = parts.first ?? value
                        for p in parts where p.contains(":") && p.count <= 6 { duration = p }
                    }
                }
            }
            if title.isEmpty, let t = item["title"] as? [String: Any] { title = text(t) }
            if artist.isEmpty, let st = item["subtitle"] as? [String: Any] { artist = text(st).components(separatedBy: " • ").first ?? "" }
            guard !title.isEmpty else { return nil }
            var thumb = ""
            if let th = item["thumbnail"] as? [String: Any] {
                let candidates = ((th["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
                    ?? (th["thumbnails"] as? [[String: Any]])
                thumb = (candidates?.last?["url"] as? String) ?? ""
            }
            if thumb.isEmpty, let th = item["thumbnailRenderer"] as? [String: Any] {
                let arr = ((th["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
                thumb = (arr?.last?["url"] as? String) ?? ""
            }
            return Song(id: videoId, title: title, artist: artist, durationText: duration, thumbnailURL: thumb)
        }
        walk(json)
        return out
    }
}
