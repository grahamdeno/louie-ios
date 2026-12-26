import Foundation
import Security
import LouieEngine

/// Why a lookup stopped, in words for the player.
enum LookupProblem: LocalizedError, Equatable {
    case offline, badKey, notAllowed, noCredit, searchOff, busy, limit, notFound, unclear, refused, failed(Int)
    var errorDescription: String? {
        switch self {
        case .offline: return "Louie couldn't reach the internet. Check the connection and try again."
        case .badKey: return "Anthropic didn't recognize the key. Copy it again from the Anthropic Console. It starts with sk-ant-."
        case .notAllowed: return "The key isn't allowed to do this. Check its permissions in the Anthropic Console."
        case .noCredit: return "Your Anthropic account is out of credit. Add some under Billing in the Anthropic Console."
        case .searchOff: return "Web search is turned off for this key. Turn it on in the Anthropic Console under Settings, Capabilities."
        case .busy: return "Anthropic is busy right now. Try again in a few minutes."
        case .limit: return "The key has reached its limit. Wait a minute, or check Limits in the Anthropic Console."
        case .notFound: return "Louie couldn't find chords he trusts for that song. Check the spelling, or add the artist."
        case .unclear: return "Louie couldn't make sense of the chords that came back. Try again."
        case .refused: return "The chord search was turned down for that song. Try again, or add the chords yourself."
        case .failed(let n): return "The chord search failed (error \(n)). Try again."
        }
    }
}

/// Sends a request. Tests answer it themselves.
protocol Web: Sendable {
    func send(_ r: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The internet. It keeps no cookies or copies, and follows no redirect, so a key never goes to another address.
final class Internet: NSObject, Web, URLSessionTaskDelegate {
    private let session: URLSession

    override init() {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpShouldSetCookies = false
        c.timeoutIntervalForResource = 400
        session = URLSession(configuration: c)
        super.init()
    }

    func send(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (d, h) = try await session.data(for: r, delegate: self)
            guard let http = h as? HTTPURLResponse else { throw LookupProblem.offline }
            return (d, http)
        } catch let e as URLError {
            throw e.code == .cancelled ? CancellationError() : LookupProblem.offline
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}

// MARK: The player's key

/// The player's own Anthropic key. It lives in this phone's keychain: never in the library, a backup or another device.
struct KeyBox {
    var service = "com.grahamdeno.louie.anthropic"
    private var place: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "key"] }

    var key: String? {
        var q = place
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    func save(_ key: String) -> Bool {
        let value: [String: Any] = [kSecValueData as String: Data(key.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let changed = SecItemUpdate(place as CFDictionary, value as CFDictionary)
        if changed == errSecItemNotFound { return SecItemAdd(place.merging(value) { $1 } as CFDictionary, nil) == errSecSuccess }
        return changed == errSecSuccess
    }

    func remove() { SecItemDelete(place as CFDictionary) }

    /// The key in what was pasted, without words before or after it. Nil when there is none.
    static func find(in text: String) -> String? {
        text.split { $0.isWhitespace || "\"'`,;<>".contains($0) }.map(String.init)
            .compactMap { p in p.range(of: "sk-ant-").map { String(p[$0.lowerBound...]) } }
            .first { $0.count >= 20 && $0.count <= 400 && $0.utf8.allSatisfy { $0 > 32 && $0 < 127 } }
    }
}

// MARK: Lyrics

/// Words with one space between them, and no spaces or blank lines at the ends.
func tidyWords(_ t: String) -> String {
    t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        .map { $0.split { $0.isWhitespace }.joined(separator: " ") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Where a song's words come from. Louie knows a lyric library only through this, so it can be changed in one place.
protocol LyricsSource: Sendable {
    /// Its short name, saved with a song.
    var id: String { get }
    var name: String { get }
    var page: URL { get }
    /// Every version it has that could be this song. Empty when it has none.
    func find(title: String, artist: String, album: String, seconds: Double) async throws -> [LyricsVersion]
    /// When each line is sung in one recording.
    func times(title: String, artist: String, seconds: Double) async throws -> TimedLyrics
}

enum Lyrics {
    /// The one lyric library Louie asks. Set this to nil to have players paste their own words.
    static func source(_ web: Web) -> LyricsSource? { LRCLIB(web: web) }
}

/// lrclib.net, a free library that players fill themselves. Asked in widening steps until one has the song.
struct LRCLIB: LyricsSource {
    let web: Web
    var pause: @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    let id = "lrclib"
    let name = "LRCLIB"
    let page = URL(string: "https://lrclib.net")!

    func find(title: String, artist: String, album: String, seconds: Double) async throws -> [LyricsVersion] {
        let t = plainTitle(title), a = firstArtist(artist)
        var steps: [[(String, String)]] = [[("q", "\(title) \(artist)".trimmingCharacters(in: .whitespaces))]]
        if !artist.isEmpty { steps.append([("track_name", title), ("artist_name", artist)]) }
        if !t.isEmpty && (t != title || a != artist) { steps.append([("track_name", t)] + (a.isEmpty ? [] : [("artist_name", a)])) }
        if !t.isEmpty { steps.append([("track_name", t)]) }
        if !t.isEmpty && (t != title || a != artist) { steps.append([("q", "\(t) \(a)".trimmingCharacters(in: .whitespaces))]) }
        var problem: Error?
        var answered = false
        for (i, s) in steps.enumerated() {
            do {
                let all = try await search(s)
                answered = true
                let tidy = i >= (artist.isEmpty ? 1 : 2)
                if !pickVersions(all, title: tidy ? t : title, artist: tidy ? a : artist, seconds: seconds).isEmpty { return all }
            } catch let e as LookupProblem {
                problem = e
                if e == .offline { break }
            }
        }
        // "none" is only said when it was really asked
        if !answered, let p = problem { throw p }
        return []
    }

    private func search(_ q: [(String, String)]) async throws -> [LyricsVersion] {
        guard let list = try await ask("search", q) else { return [] }
        guard let all = list.arrayValue else { throw LookupProblem.failed(200) }
        return all.prefix(100).compactMap(Self.version)
    }

    /// Asks one of the library's pages. Nil when it has nothing there.
    func ask(_ page: String, _ q: [(String, String)]) async throws -> Json? {
        var u = URLComponents(string: "https://lrclib.net/api/\(page)")!
        u.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) }
        // a plus sign in a title would be read as a space
        u.percentEncodedQuery = u.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: u.url!)
        r.timeoutInterval = 20
        for turn in 0..<3 {
            try Task.checkCancellation()
            let (d, h) = try await web.send(r)
            if h.statusCode == 404 { return nil }
            if h.statusCode == 429 || h.statusCode >= 500, turn < 2 {
                let wait = Double(h.value(forHTTPHeaderField: "retry-after") ?? "") ?? 1.5
                try await pause(min(4, max(0.5, wait)))
                continue
            }
            guard h.statusCode == 200, d.count < 8_000_000, let j = try? Json.parse(String(decoding: d, as: UTF8.self)) else { throw LookupProblem.failed(h.statusCode) }
            return j
        }
        return nil
    }

    static func version(_ j: Json) -> LyricsVersion? {
        let raw = j["plainLyrics"]?.stringValue ?? ""
        guard j["instrumental"] != .bool(true), raw.utf8.count < 20_000, let id = j["id"]?.intValue else { return nil }
        // anyone can add to the library, so names and lines have a limit
        let words = tidyWords(raw)
        guard !words.isEmpty, !words.split(separator: "\n").contains(where: { $0.utf8.count > 600 }) else { return nil }
        func name(_ k: String) -> String { String((j[k]?.stringValue ?? "").prefix(200)) }
        let s = j["duration"]?.numberValue ?? 0
        return LyricsVersion(id: String(id), track: name("trackName"), artist: name("artistName"), album: name("albumName"),
                             seconds: s.isFinite ? min(max(0, s), 36_000) : 0, words: words, timed: j["syncedLyrics"]?.stringValue?.isEmpty == false)
    }
}
