import Foundation

// Playing along with a recording: which one a song is linked to, when each line is sung in it, and a steady clock made
// from the player's own. Matching lines and keeping times are ported from the web app's core/recording.js, core.js and
// rounds.js (Louie 5.22.5).

// MARK: The link

private let songPathRe = Rx(#"/song/(?:[^/]+/)?(\d+)/?$"#)
private let digitsRe = Rx(#"^\d{1,20}$"#)

/// The Apple Music song a link leads to, or "" when it leads anywhere else.
public func appleTrackId(_ url: String) -> String {
    guard let u = URLComponents(string: url), u.scheme == "https", let host = u.host?.lowercased(),
          ["music.apple.com", "itunes.apple.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return "" }
    if let i = u.queryItems?.first(where: { $0.name == "i" })?.value, digitsRe.test(i) { return i }
    guard let id = songPathRe.first(u.path)?.group(1), digitsRe.test(id) else { return "" }
    return id
}

/// A recording the player can pick.
public struct Track: Equatable, Identifiable {
    public var id: String
    public var title: String
    public var artist: String
    public var album: String
    public var seconds: Double
    public var url: String
    public var art: String
    /// Apple's 30 seconds of it, to hear before choosing.
    public var sample: URL?
    public init(id: String, title: String, artist: String, album: String = "", seconds: Double, url: String = "", art: String = "", sample: URL? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.album = album; self.seconds = seconds
        self.url = url; self.art = art; self.sample = sample
    }
}

/// The recordings that are this song, closest in length first, with live takes and covers after the studio one.
/// When none carries the song's name they are all kept, as the search gave them.
public func rankTracks(_ list: [Track], title: String, artist: String, seconds: Double) -> [Track] {
    let all = list.filter { digitsRe.test($0.id) }
    let as_ = all.map { LyricsVersion(id: $0.id, track: $0.title, artist: $0.artist, album: $0.album, seconds: $0.seconds, words: "x", timed: false) }
    var order = pickVersions(as_, title: title, artist: artist, seconds: seconds)
    if order.isEmpty { order = pickVersions(as_, title: plainTitle(title), artist: firstArtist(artist), seconds: seconds) }
    if order.isEmpty { return all }
    return order.compactMap { v in all.first { $0.id == v.id } }
}

public extension Json {
    /// The song's recording in Apple Music, or "" when it has none.
    var recordingId: String { appleTrackId(self["listen"]?["url"]?.stringValue ?? "") }
    /// The player chose Louie's own beat for this song, though it has a recording.
    var ownBeat: Bool { self["backing"]?.stringValue == "band" }
}

/// Links a song to a recording. Times and corrections that belonged to another recording go; the words and chords stay.
/// The song takes the recording's length unless the player set one. A link to somewhere else, such as YouTube, is set
/// aside in `listenWas`.
public func linkRecording(_ song: inout [String: Json], _ t: Track, settings: Json) {
    guard digitsRe.test(t.id) else { return }
    if Json.object(song).recordingId != t.id { song["timed"] = nil; song["syncs"] = nil }
    if let old = song["listen"], Json.object(song).recordingId.isEmpty { song["listenWas"] = old }
    var l: [String: Json] = ["url": .string(appleTrackId(t.url) == t.id ? t.url : "https://music.apple.com/us/song/\(t.id)"), "service": .string("Apple Music")]
    if !t.title.isEmpty { l["title"] = .string(jsSlice(t.title, 0, 200)) }
    if !t.artist.isEmpty { l["artist"] = .string(jsSlice(t.artist, 0, 200)) }
    if t.art.hasPrefix("https://") { l["art"] = .string(t.art) }
    song["listen"] = .object(l)
    song["backing"] = nil
    setRecordingLength(&song, t.seconds, settings: settings)
}

/// Keeps a recording's length with its link.
public func setRecordingLength(_ song: inout [String: Json], _ seconds: Double, settings: Json) {
    guard seconds.isFinite, seconds > 0, var l = song["listen"]?.objectValue else { return }
    l["length"] = .number(jsRound(seconds))
    song["listen"] = .object(l)
    let now = song["duration"]?.numberValue
    let start = settings["startLength"]?.numberValue ?? 0
    let unset = song["durationSet"]?.boolValue != true && (now == nil || now == (start > 0 ? start : 210))
    if unset { song["duration"] = .number(min(900, max(60, jsRound(seconds)))) }
}

/// Takes the recording off a song. The words and chords stay.
public func unlinkRecording(_ song: inout [String: Json]) {
    for k in ["timed", "syncs", "backing"] { song[k] = nil }
    song["listen"] = song["listenWas"]
    song["listenWas"] = nil
}

// MARK: When each line is sung

/// A fingerprint of a song's text, the same as the web app's.
public func bodyKey(_ body: String) -> String {
    var h: UInt32 = 5381
    for c in body.unicodeScalars { h = (h &* 33) ^ UInt32(c.utf16.first ?? 0) }
    return String(h, radix: 36)
}

/// The sheet's lines of words, each with its row.
func lineTexts(_ blocks: [Block]) -> [(row: Int, text: String)] {
    blocks.enumerated().compactMap { i, b in
        switch b {
        case .lyric, .pair: let t = rowText(b); return t.isEmpty ? nil : (i, t)
        default: return nil
        }
    }
}

/// A fingerprint of which words are on which row. Moving a chord leaves it as it was.
public func linesKey(_ blocks: [Block]) -> String { bodyKey(lineTexts(blocks).map { "\($0.row) \($0.text)" }.joined(separator: "\n")) }

private let markRe = Rx("[\u{300}-\u{36F}]")
private let quoteRe = Rx("['\u{2019}]")
private let gapRe = Rx("[^a-z0-9]+")

private func lrcWords(_ t: String) -> Set<String> {
    let flat = markRe.replaceAll(t.lowercased().decomposedStringWithCompatibilityMapping) { _ in "" }
    return Set(jsWords(gapRe.replaceAll(quoteRe.replaceAll(flat) { _ in "" }) { _ in " " }))
}

/// Pairs the sheet's lines with the timed ones, in order, so repeated choruses land on their own repeats. A pair shares
/// at least half its words. Gives each row, its second, and which timed line it was.
func matchLines(_ sheet: [(row: Int, text: String)], _ timed: [LrcLine]) -> [(row: Int, seconds: Double, line: Int)] {
    let a = sheet.map { lrcWords($0.text) }
    let b = timed.map { lrcWords($0.words) }
    let n = a.count, m = b.count
    if n == 0 || m == 0 { return [] }
    let like = a.map { x in b.map { y in x.isEmpty || y.isEmpty ? 0 : 2 * Double(x.intersection(y).count) / Double(x.count + y.count) } }
    var d = [[Double]](repeating: [Double](repeating: 0, count: m + 1), count: n + 1)
    for i in 1...n { for j in 1...m {
        let s = like[i - 1][j - 1]
        d[i][j] = max(d[i - 1][j], d[i][j - 1], s >= 0.5 ? d[i - 1][j - 1] + s : -1)
    } }
    var out: [(row: Int, seconds: Double, line: Int)] = []
    var i = n, j = m
    while i > 0 && j > 0 {
        let s = like[i - 1][j - 1]
        if s >= 0.5 && d[i][j] == d[i - 1][j - 1] + s {
            out.append((sheet[i - 1].row, jsRound(timed[j - 1].seconds * 10) / 10, j - 1))
            i -= 1; j -= 1
        } else if d[i][j] == d[i - 1][j] { i -= 1 } else { j -= 1 }
    }
    return out.reversed()
}

/// The times to keep with a song: only its lines' numbers and seconds, never the words. Fewer than four lines matching
/// means it is probably another version, so "none" is kept instead, and it isn't asked for again until the words change.
public func lineTimes(body: String, lyrics: String?, id: Int?) -> Json {
    let blocks = parseBlocks(body)
    let key: [String: Json] = ["h": .string(bodyKey(body)), "k": .string(linesKey(blocks))]
    // anyone can add to a lyric library, so what it sends has a limit
    let rows = lyrics.map { Array(parseLrc(String($0.prefix(60_000))).prefix(400)) } ?? []
    let pairs = matchLines(Array(lineTexts(blocks).prefix(400)), rows)
    var at: [Json] = []
    var words: [String: Json] = [:]
    var last = 0.0
    for p in pairs where p.seconds > last && p.seconds < 36_000 {
        last = p.seconds
        at.append(.array([.num(p.row), .number(p.seconds)]))
        let w = (rows[p.line].wordTimes ?? []).prefix(40).map { jsRound($0 * 100) / 100 }
        if w.count >= 2, w.allSatisfy({ $0.isFinite && $0 < 36_000 }), zip(w, w.dropFirst()).allSatisfy({ $0 <= $1 }) { words[String(p.row)] = .array(w.map { .number($0) }) }
    }
    guard at.count >= 4 else { return .object(key.merging(["none": .num(1)]) { $1 }) }
    var out = key
    out["at"] = .array(at)
    if let id { out["id"] = .num(id) }
    if !words.isEmpty { out["w"] = .object(words) }
    return .object(out)
}

/// Whether a song's kept line times still belong to its words.
public func timesFit(_ song: Json) -> Bool {
    guard let t = song["timed"], let body = song["body"]?.stringValue else { return false }
    if t["h"]?.stringValue == bodyKey(body) { return true }
    return t["k"]?.stringValue.map { $0 == linesKey(parseBlocks(body)) } ?? false
}

/// The pace of a song played with its recording. Times that belong to other words are left out.
public func recordingPace(_ song: Json, settings: Json) -> SongPace {
    var s = song.objectValue ?? [:]
    if !timesFit(song) { s["timed"] = nil }
    var p = SongPace(song: .object(s), settings: settings, withRecording: true)
    p.rate = 1
    p.loop?.build = false
    return p
}

/// Whether the song is practiced slower than the recording. Louie's own beat plays it then.
public func practicedSlow(_ song: Json, settings: Json) -> Bool {
    let p = SongPace(song: song, settings: settings)
    return p.rate < 1 || p.loop?.build == true
}

// MARK: The clock

/// A steady clock made from a player's. A player's clock moves in steps, runs a little early or late, and can jump by a
/// part of a second. This one runs by itself and is pulled toward the player's by at most a tenth of the time that has
/// passed, so the page never stutters or goes back. Only a gap of more than a second, such as a skip, is taken at once.
public struct RecordingClock {
    private var at: Double?
    private var second = 0.0
    private var heard: Double?
    private var heardAt = 0.0
    public init() {}

    /// The second to show at `now` (milliseconds). `raw` is the player's own second. Nil while the player is stuck, such
    /// as when the internet is slow: the page waits.
    public mutating func read(_ raw: Double, now: Double) -> Double? {
        guard raw.isFinite else { return nil }
        if raw != heard { heard = raw; heardAt = now }
        guard let was = at else { at = now; second = raw; return raw }
        let dt = max(0, (now - was) / 1000)
        at = now
        if now - heardAt > 700 { return nil }
        let guess = second + dt
        let off = raw - guess
        second = abs(off) > 1 ? raw : guess + max(-0.1 * dt, min(0.1 * dt, off * min(1, dt / 0.5)))
        return second
    }

    /// The recording has ended a moment before the page has: carry on by itself.
    public mutating func runOn(now: Double) -> Double {
        second += max(0, (now - (at ?? now)) / 1000)
        at = now
        return second
    }
}

/// What a player's clock did while it was watched, for the timing check.
public struct ClockReport: Equatable {
    /// Seconds the recording moved for each second that passed.
    public var pace: Double
    /// How far the player's clock strayed from a steady one, in milliseconds: the usual, and the most.
    public var usual: Double
    public var most: Double
    /// Times it jumped by more than 50 milliseconds.
    public var jumps: Int
}

/// `seen` is what the player's clock said (`second`) at each moment of the phone's (`at`, seconds).
public func clockReport(_ seen: [(at: Double, second: Double)]) -> ClockReport? {
    guard let a = seen.first, let z = seen.last, seen.count >= 10, z.at - a.at > 1 else { return nil }
    let n = Double(seen.count)
    let mx = seen.reduce(0) { $0 + $1.at } / n, my = seen.reduce(0) { $0 + $1.second } / n
    let sxx = seen.reduce(0) { $0 + ($1.at - mx) * ($1.at - mx) }
    let pace = seen.reduce(0) { $0 + ($1.at - mx) * ($1.second - my) } / sxx
    let off = seen.map { abs($0.second - my - pace * ($0.at - mx)) * 1000 }.sorted()
    let jumps = zip(seen, seen.dropFirst()).filter { p, q in abs((q.second - p.second) - pace * (q.at - p.at)) > 0.05 }.count
    return ClockReport(pace: pace, usual: off[off.count / 2], most: off.last ?? 0, jumps: jumps)
}

/// How late the player taps after each click: the middle, and the usual spread, in seconds. A tap counts for the click
/// it is nearest. Nil when fewer than half the clicks were tapped.
public func tapDelay(clicks: [Double], taps: [Double]) -> (middle: Double, spread: Double)? {
    let gap = zip(clicks, clicks.dropFirst()).map { $1 - $0 }.min() ?? 0
    let late = clicks.compactMap { c in taps.map { $0 - c }.filter { abs($0) < gap / 2 }.min { abs($0) < abs($1) } }
    guard late.count * 2 >= clicks.count, !late.isEmpty else { return nil }
    return middleAndSpread(late)
}
