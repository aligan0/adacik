import Foundation

/// Time-synced lyrics parsed from LRC text.
struct Lyrics: Equatable {
    struct Line: Equatable {
        let time: Double
        let text: String
    }

    let lines: [Line]

    /// Index of the line being sung at `t` seconds (last line whose time <= t).
    func index(at t: Double) -> Int? {
        guard let first = lines.first, t >= first.time else { return nil }
        var lo = 0, hi = lines.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lines[mid].time <= t { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    static func parseLRC(_ text: String) -> Lyrics? {
        guard let tag = try? NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#) else { return nil }
        var lines: [Line] = []
        for raw in text.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = tag.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let lyric = ns.substring(from: last.range.location + last.range.length)
                .trimmingCharacters(in: .whitespaces)
            for m in matches {
                let minutes = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let seconds = Double(ns.substring(with: m.range(at: 2))) ?? 0
                lines.append(Line(time: minutes * 60 + seconds, text: lyric.isEmpty ? "♪" : lyric))
            }
        }
        lines.sort { $0.time < $1.time }
        return lines.isEmpty ? nil : Lyrics(lines: lines)
    }
}

/// Fetches synced lyrics from LRCLIB (https://lrclib.net), a free public lyrics database.
@MainActor
final class LyricsProvider {
    static let shared = LyricsProvider()
    private var cache: [String: Lyrics?] = [:]
    // Ephemeral: lyrics are only held in memory, never written to a disk cache.
    private let session = URLSession(configuration: .ephemeral)
    /// LRCLIB asks clients to back off on HTTP 429; no requests are sent before this time.
    private var pauseUntil = Date.distantPast
    /// Set when a request failed for a temporary reason, so the empty result is not cached.
    private var transientFailure = false
    private static let userAgent: String = {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        return "Adacik/\(v) (open-source macOS app)"
    }()

    func lyrics(title: String, artist: String, album: String, duration: Double) async -> Lyrics? {
        let key = "\(artist)|\(title)|\(Int(duration))"
        if let cached = cache[key] { return cached }
        if Date() < pauseUntil { return nil }
        transientFailure = false

        var result: Lyrics?
        if let exact = await getExact(title: title, artist: artist, album: album, duration: duration) {
            result = exact
        } else {
            result = await search(title: title, artist: artist, duration: duration)
        }
        if cache.count > 200 { cache.removeAll() }
        if result != nil || !transientFailure { cache[key] = result }
        return result
    }

    private func getExact(title: String, artist: String, album: String, duration: Double) async -> Lyrics? {
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "album_name", value: album),
            URLQueryItem(name: "duration", value: String(Int(duration.rounded()))),
        ]
        guard let url = c.url, let obj = await fetchJSON(url) as? [String: Any],
              let synced = obj["syncedLyrics"] as? String else { return nil }
        return Lyrics.parseLRC(synced)
    }

    private func search(title: String, artist: String, duration: Double) async -> Lyrics? {
        // Spotify joins featured artists with ", ": search with the main one.
        let mainArtist = artist.components(separatedBy: ", ").first ?? artist
        var c = URLComponents(string: "https://lrclib.net/api/search")!
        c.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: mainArtist),
        ]
        guard let url = c.url, let list = await fetchJSON(url) as? [[String: Any]] else { return nil }
        let synced = list.filter { ($0["syncedLyrics"] as? String)?.isEmpty == false }
        let best = synced.first { abs((($0["duration"] as? Double) ?? 0) - duration) < 4 } ?? synced.first
        return (best?["syncedLyrics"] as? String).flatMap(Lyrics.parseLRC)
    }

    private func fetchJSON(_ url: URL) async -> Any? {
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse else { transientFailure = true; return nil }
        if http.statusCode == 429 {
            let wait = (http.value(forHTTPHeaderField: "Retry-After")).flatMap(Double.init) ?? 60
            pauseUntil = Date().addingTimeInterval(min(max(wait, 10), 3600))
            transientFailure = true
            return nil
        }
        if http.statusCode >= 500 { transientFailure = true }
        guard http.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
}
