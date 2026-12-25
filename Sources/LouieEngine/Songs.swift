import Foundation

// A song as it is shown and listed: the chords to draw, sorting, searching and counting plays.
// Ported from the web app's app.js, core.js and core/chords.js (Louie 5.22.5).

private let keyRe = Rx("^([A-G][#b]?)(.*)$")

/// The key after moving a song by some half steps.
public func transposeKey(_ key: String, _ steps: Int) -> String {
    guard !key.isEmpty, steps != 0, let m = keyRe.first(key) else { return key }
    return transposeChord(m.group(1) ?? "", steps, prefersFlats(key, steps)) + (m.group(2) ?? "")
}

/// A song's sheet, ready to draw: moved to the player's key, with the chart's capo taken off when asked, and with the
/// easier chords swapped in when they are on.
public struct SongSheet {
    public let blocks: [Block]
    /// The key it sounds in; empty when it can't be told.
    public let key: String
    /// The capo of the easier version, or 0.
    public let capo: Int
    public let isTab: Bool
    private var move = 0
    private var flats = false
    private var subs: [String: String] = [:]

    public init(_ song: Json) {
        let body = song["body"]?.stringValue ?? ""
        isTab = song["format"]?.stringValue == "tab"
        if isTab {
            blocks = parseBlocks(body)
            key = ""
            capo = 0
            return
        }
        let steps = max(-11, min(11, song["transpose"]?.intValue ?? 0))
        let easier = song["easier"]?["on"]?.boolValue == true ? song["easier"] : nil
        let easyCapo = max(0, min(11, easier?["capo"]?.intValue ?? 0))
        let stored = song["key"]?.stringValue ?? ""
        let base = stored.isEmpty ? guessKey(body) : stored
        let off = song["capoOff"]?.boolValue == true ? bodyCapo(body) : 0
        move = steps - easyCapo + off
        flats = prefersFlats(base, steps - easyCapo)
        var out = parseBlocks(body, move, flats)
        let swaps = (easier?["subs"]?.objectValue ?? [:]).compactMapValues { $0.stringValue }
        subs = swaps
        if !swaps.isEmpty { out = out.map { swapChords($0, swaps) } }
        blocks = out
        key = transposeKey(base, steps)
        capo = easyCapo
    }

    /// A chord of the song's own text, as the sheet shows it: moved to the key, and made easier when that is on.
    public func shown(_ chord: String) -> String {
        guard !isTab else { return chord }
        let label = xposeToken(chord, move, flats)
        guard !subs.isEmpty else { return label }
        guard dashChords(label) != nil else {
            if case .chords(let c) = swapChords(.chords([label]), subs), let easy = c.first { return easy }
            return label
        }
        // chords joined by dashes are made easier one by one, as the sheet does
        var out = ""
        var part = ""
        func add() { if case .chords(let c) = swapChords(.chords([part]), subs), let easy = c.first { out += easy } else { out += part }; part = "" }
        for c in label { if c == "-" || c == "\u{2013}" { add(); out.append(c) } else { part.append(c) } }
        add()
        return out
    }

    /// The chords the sheet uses, each once, in order.
    public var chords: [String] {
        var out: [String] = []
        for c in chordsOnSheet(blocks) where !out.contains(c.name) { out.append(c.name) }
        return out
    }
}

private func swapChords(_ block: Block, _ subs: [String: String]) -> Block {
    func swap(_ label: String) -> String {
        guard let first = jsWords(label).first else { return label }
        var name = first
        if jsStartsWith(name, "(") { name = jsSlice(name, 1) }
        if jsEndsWith(name, ")") { name = jsSlice(name, 0, -1) }
        guard let to = subs[name], let at = label.range(of: name) else { return label }
        return label.replacingCharacters(in: at, with: to)
    }
    func parts(_ p: [WordPart]) -> [WordPart] {
        p.map { x in
            var y = x
            y.chord = swap(x.chord)
            return y
        }
    }
    switch block {
    case .chords(let items): return .chords(items.map(swap))
    case .pair(let items):
        return .pair(items.map {
            switch $0 {
            case .space: return .space
            case .lead(let p): return .lead(parts(p))
            case .word(let p): return .word(parts(p))
            }
        })
    default: return block
    }
}

/// The words of a row as one line of text, without its chords.
public func rowText(_ block: Block) -> String {
    switch block {
    case .blank: return ""
    case .section(let t), .lyric(let t): return jsTrim(joinWS(t))
    case .tab(let lines): return lines.joined(separator: "\n")
    case .chords(let items): return items.joined(separator: " ")
    case .pair(let items):
        return jsTrim(joinWS(items.map { item in
            switch item {
            case .space: return " "
            case .lead(let p), .word(let p): return p.map { $0.text }.joined()
            }
        }.joined()))
    }
}

// MARK: Listing

public func playCount(_ song: Json) -> Int {
    if let n = song["playLog"]?["total"]?.numberValue { return safeInt(max(0, n)) }
    return song["plays"]?.arrayValue?.count ?? 0
}

/// When the song was last opened or played, in milliseconds; 0 for never.
public func lastPlayed(_ song: Json) -> Double {
    let plays = (song["plays"]?.arrayValue ?? []).compactMap { $0.numberValue }
    return max(song["opened"]?.numberValue ?? 0, song["playLog"]?["last"]?.numberValue ?? 0, plays.max() ?? 0)
}

/// The name an artist files under: "The" at the front doesn't count.
public func artistSortName(_ song: Json) -> String {
    let a = song["artist"]?.stringValue ?? ""
    let lower = a.lowercased()
    guard lower.hasPrefix("the"), let next = a.dropFirst(3).first, next.isWhitespace else { return jsTrim(a) }
    return jsTrim(String(a.dropFirst(3)))
}

private func before(_ a: String, _ b: String) -> Bool? {
    let c = a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
    if c == .orderedSame { return a == b ? nil : a < b }
    return c == .orderedAscending
}

/// Sorts songs by "title", "artist", "recent" or "most". Songs with no artist come last by artist.
public func sortSongs(_ songs: [Json], _ mode: String) -> [Json] {
    func title(_ s: Json) -> String { s["title"]?.stringValue ?? "" }
    let rows = songs.enumerated().map { (i: $0, song: $1, title: title($1), artist: artistSortName($1), last: lastPlayed($1), plays: playCount($1)) }
    return rows.sorted { a, b in
        switch mode {
        case "recent": if a.last != b.last { return a.last > b.last }
        case "most": if a.plays != b.plays { return a.plays > b.plays }
        case "artist":
            if a.artist.isEmpty != b.artist.isEmpty { return b.artist.isEmpty }
            if let r = before(a.artist, b.artist) { return r }
        default: break
        }
        return before(a.title, b.title) ?? (a.i < b.i)
    }.map { $0.song }
}

/// Songs whose title or artist holds the words, then songs that sing them, each with the line that matched.
/// `sungLines` answers a song's lines from its words; pass one that remembers them to search a big library quickly.
public func searchSongs(_ songs: [Json], _ query: String, sungLines: (String) -> [String] = sungLines) -> [(song: Json, line: String?)] {
    let q = jsTrim(joinWS(query)).lowercased()
    if q.isEmpty { return songs.map { ($0, nil) } }
    var named: [(song: Json, line: String?)] = []
    var sung: [(song: Json, line: String?)] = []
    for s in songs {
        let name = (s["title"]?.stringValue ?? "") + " " + (s["artist"]?.stringValue ?? "")
        if name.lowercased().contains(q) { named.append((s, nil)); continue }
        guard jsLen(q) >= 3, let body = s["body"]?.stringValue else { continue }
        if let line = sungLines(body).first(where: { $0.lowercased().contains(q) }) { sung.append((s, line)) }
    }
    return named + sung
}

/// The lines of a song that are sung, without their chords.
public func sungLines(_ body: String) -> [String] {
    parseBlocks(body).compactMap { b in
        switch b {
        case .pair, .lyric: return rowText(b)
        default: return nil
        }
    }
}

/// The song with one more play, now.
public func recordPlay(_ song: Json, _ clock: Clock) -> Json {
    guard case .object(var o) = song else { return song }
    let old = o["plays"]?.arrayValue ?? []
    o["plays"] = nil
    o["playLog"] = compactPlays(old + [.number(clock.now)], o["playLog"], clock)
    return .object(o)
}

/// A new song from pasted words and chords.
public func newSong(id: String, title: String, artist: String, body: String, settings: Json, created: String) -> Json {
    let info = detectPaste(body)
    let t = jsTrim(joinWS(title))
    let length = settings["startLength"]?.numberValue ?? 0
    return cleanSong(.object([
        "id": .string(id), "created": .string(created), "favorite": .bool(false),
        "title": .string(t.isEmpty ? "Untitled" : t), "artist": .string(jsTrim(joinWS(artist))),
        "body": .string(body), "format": .string(info.format), "key": .string(info.key),
        "speed": settings["startSpeed"] ?? .num(45), "duration": .number(length > 0 ? length : 210), "size": .number(0.5)
    ])) ?? .null
}
