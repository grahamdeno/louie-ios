import Foundation

// The library: checking a backup before it replaces the player's songs, upgrading old saves, choosing which
// saved copy to open, and the play history. Ported from the web app's core.js and core/game.js (Louie 5.22.5).
//
// The library is read and written as `Json`. A field the engine does not know is kept and written back unchanged.

// MARK: Small helpers

func isObj(_ j: Json?) -> Bool { if case .object = j { return true }; return false }
func isArr(_ j: Json?) -> Bool { if case .array = j { return true }; return false }

/// JavaScript truthiness of a value.
func truthy(_ j: Json?) -> Bool {
    switch j {
    case .none, .some(.null): return false
    case .some(.bool(let b)): return b
    case .some(.number(let d)): return !(d == 0 || d.isNaN)
    case .some(.string(let s)): return !s.isEmpty
    default: return true
    }
}

/// JavaScript `+value`.
func jsPlus(_ j: Json?) -> Double {
    switch j {
    case .none: return Double.nan
    case .some(.null): return 0
    case .some(.bool(let b)): return b ? 1 : 0
    case .some(.number(let d)): return d
    case .some(.string(let s)):
        let t = jsTrim(s)
        return t.isEmpty ? 0 : (Double(t) ?? Double.nan)
    default: return Double.nan
    }
}

/// `Math.max(0, Math.min(max, Math.floor(+v || 0)))`
func clampInt(_ j: Json?, _ max: Double) -> Double {
    var v = jsPlus(j)
    if v.isNaN { v = 0 }
    return Swift.max(0, Swift.min(max, v.rounded(.down)))
}

func jsToString(_ j: Json?) -> String {
    switch j {
    case .none: return "undefined"
    case .some(.null): return "null"
    case .some(.bool(let b)): return b ? "true" : "false"
    case .some(.number(let d)): return jsNumberString(d)
    case .some(.string(let s)): return s
    case .some(.array): return ""
    default: return "[object Object]"
    }
}

/// String order the way JavaScript compares: by UTF-16 unit.
func jsLess(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf16)
    let y = Array(b.utf16)
    let n = min(x.count, y.count)
    for i in 0..<n where x[i] != y[i] { return x[i] < y[i] }
    return x.count < y.count
}

func jsGreaterOrEqual(_ a: String, _ b: String) -> Bool { !jsLess(a, b) }

func fit(_ v: Double, _ lo: Double, _ hi: Double) -> Double { Swift.min(hi, Swift.max(lo, v)) }

private let httpsRe = Rx(#"^https:\/\/"#)
private let dayRe = Rx(#"^\d{4}-\d\d-\d\d$"#)
private let tintRe = Rx(#"^[0-9a-f]{6}$"#, ignoreCase: true)
private let coverRe = Rx(#"^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$"#)
private let coverMax = 4e6
private let nameJunkRe = Rx(#"[\u0000-\u001f<>]"#)

public let trashDays = 30.0
public let backupSizes = 2.0

// MARK: Settings

public let defaultSettings: [String: Json] = [
    "playerName": .string(""), "theme": .string("auto"), "transpose": .num(0), "diagrams": .bool(false),
    "focus": .string("always"), "speedMode": .string("length"), "startSpeed": .num(45), "startLength": .num(210),
    "countIn": .bool(true), "tunerMode": .string("acoustic"), "tunerGuided": .bool(true), "a4": .num(440),
    "unlockAll": .bool(false), "micExplained": .bool(false), "nudge": .bool(true),
    "lastBackup": .null, "backupSnooze": .null, "tipsSeen": .bool(false), "v": .num(6)
]

private func typeName(_ j: Json) -> String {
    switch j {
    case .string: return "string"
    case .number: return "number"
    case .bool: return "boolean"
    default: return "object"
    }
}

func blankLibrary() -> Json {
    .object(["songs": .array([]), "sets": .array([]), "trash": .array([]), "settings": .object(defaultSettings)])
}

// MARK: Names and ids

/// The player's name: plain text, one line, no angle brackets, at most 30 characters.
public func cleanName(_ v: Json?) -> String {
    let raw = truthy(v) ? jsToString(v) : ""
    let noJunk = nameJunkRe.replaceAll(raw) { _ in "" }
    return jsSlice(jsTrim(joinWS(noJunk)), 0, 30)
}

// MARK: Songs and sets

private let songTypes: [(String, String)] = [
    ("title", "string"), ("artist", "string"), ("key", "string"), ("body", "string"), ("format", "string"),
    ("tuning", "string"), ("backing", "string"), ("recRate", "number"), ("practice", "object"), ("drums", "object"),
    ("created", "string"), ("gotAt", "string"), ("transpose", "number"), ("size", "number"), ("speed", "number"),
    ("duration", "number"), ("recLength", "number"), ("bpm", "number"), ("favorite", "boolean"), ("capoOff", "boolean"),
    ("easier", "object"), ("groove", "object"), ("loop", "object"), ("listen", "object"), ("playLog", "object"),
    ("tone", "object"), ("syncs", "array"), ("timed", "object")
]

private func isInteger(_ j: Json?) -> Bool {
    if case .number(let d)? = j { return d.isFinite && d == d.rounded() }
    return false
}

/// Checks one song from a backup. Nil when it has no id or no words.
public func cleanSong(_ raw: Json?) -> Json? {
    guard case .object(var s)? = raw else { return nil }
    if case .number(let n)? = s["id"] { s["id"] = .string(jsNumberString(n)) }
    guard case .string(let id)? = s["id"], !id.isEmpty else { return nil }
    if s["body"] == nil, case .string(let t)? = s["tab"] { s["body"] = .string(t); s["tab"] = nil }
    for (k, type) in songTypes {
        guard let v = s[k] else { continue }
        var ok: Bool
        switch type {
        case "array": ok = isArr(v)
        case "object": ok = isObj(v)
        case "number": if case .number(let d) = v { ok = d.isFinite } else { ok = false }
        default: ok = typeName(v) == type
        }
        if !ok { s[k] = nil }
    }
    guard case .string(_)? = s["body"] else { return nil }
    if case .string(let t)? = s["title"], !jsTrim(t).isEmpty {} else { s["title"] = .string("Untitled") }
    if let f = s["format"]?.stringValue, f == "chords" || f == "tab" {} else { s["format"] = nil }
    if let t = s["tuning"]?.stringValue, !t.isEmpty, tunings[t] == nil { s["tuning"] = nil }
    if let b = s["backing"], b != .string("band") { s["backing"] = nil }
    if let sp = s["spots"], !["placed", "guess", "mine"].contains(sp.stringValue ?? "\u{0}") { s["spots"] = nil }
    if s["spotsTried"] != nil, !positiveFinite(s["spotsTried"]) { s["spotsTried"] = nil }
    if let w = s["wordsMissing"], w != .bool(true) { s["wordsMissing"] = nil }
    if s["wordsTried"] != nil, !positiveFinite(s["wordsTried"]) { s["wordsTried"] = nil }
    if s["spotsV"] != nil, !(isInteger(s["spotsV"]) && (s["spotsV"]?.numberValue ?? 0) > 0) { s["spotsV"] = nil }
    for k in ["playAs", "tpMel", "tpEar", "tpHardSeen"] { s[k] = nil }

    // Practice mode: the recording's own speed became the practice speed.
    if let rr = s["recRate"] {
        let rate = s["practice"]?["rate"]?.numberValue ?? 0
        if !(rate > 0) {
            var p = s["practice"]?.objectValue ?? [:]
            p["rate"] = rr
            s["practice"] = .object(p)
        }
        s["recRate"] = nil
    }
    if let p = s["practice"]?.objectValue {
        var pr: [String: Json] = [:]
        if let on = p["on"], case .bool(_) = on { pr["on"] = on }
        if let r = p["rate"]?.numberValue, r.isFinite, r < 1 { pr["rate"] = .number(jsRound(fit(r, 0.5, 1) * 100) / 100) }
        s["practice"] = pr.isEmpty ? nil : .object(pr)
    }
    if s["syncs"] != nil {
        let cleaned = cleanSyncs(s["syncs"])
        s["syncs"] = cleaned.isEmpty ? nil : .array(cleaned.map { .array($0.map { .number($0) }) })
    }
    if let t = s["transpose"]?.numberValue { s["transpose"] = .number(fit(jsRound(t), -5, 6)) }
    if let z = s["size"]?.numberValue { s["size"] = .number(fit(z, 0.5, 1.6)) }
    if let d = s["duration"]?.numberValue { s["duration"] = .number(fit(d, 10, 3600)) }
    if let v = s["speed"]?.numberValue { s["speed"] = .number(fit(v, 1, 200)) }
    if let b = s["bpm"]?.numberValue { s["bpm"] = .number(fit(jsRound(b), 30, 260)) }
    if var l = s["listen"]?.objectValue {
        if !httpsRe.test(l["url"].map { jsToString($0) } ?? "") {
            s["listen"] = nil
        } else {
            if let art = l["art"], !httpsRe.test(jsToString(art)) { l["art"] = nil }
            if case .string(let g)? = l["genre"] { l["genre"] = .string(jsSlice(g, 0, 40)) } else { l["genre"] = nil }
            if case .string(let c)? = l["composer"] { l["composer"] = .string(jsSlice(c, 0, 80)) } else { l["composer"] = nil }
            if let y = l["year"]?.numberValue, isInteger(l["year"]), y >= 1900, y <= 2100 {} else { l["year"] = nil }
            if !tintRe.test(truthy(l["tint"]) ? jsToString(l["tint"]) : "") { l["tint"] = nil }
            s["listen"] = .object(l)
        }
    }
    if let art = s["art"], !httpsRe.test(jsToString(art)) { s["art"] = nil }
    if let loop = s["loop"], truthy(loop) {
        if !(isInteger(loop["a"]) && isInteger(loop["b"])) { s["loop"] = nil }
    }
    return .object(s)
}

private func positiveFinite(_ j: Json?) -> Bool {
    if case .number(let d)? = j { return d.isFinite && d > 0 }
    return false
}

/// Checks one set from a backup. Nil when it has no id.
public func cleanSet(_ raw: Json?) -> Json? {
    guard case .object(var x)? = raw else { return nil }
    if case .number(let n)? = x["id"] { x["id"] = .string(jsNumberString(n)) }
    guard case .string(let id)? = x["id"], !id.isEmpty else { return nil }
    if case .string(let n)? = x["name"], !jsTrim(n).isEmpty {} else { x["name"] = .string("Set") }
    var ids: [Json] = []
    for v in x["songIds"]?.arrayValue ?? [] {
        switch v {
        case .number(let n): ids.append(.string(jsNumberString(n)))
        case .string: ids.append(v)
        default: break
        }
    }
    x["songIds"] = .array(ids)
    if let cover = x["cover"] {
        let type = cover["type"]?.stringValue ?? ""
        if !(isObj(cover) && ["songs", "art", "photo"].contains(type)) { x["cover"] = nil }
    }
    return .object(x)
}

// MARK: Progress sections the engine reads

public let meGenres = ["rock", "punk", "metal", "blues", "country", "folk", "jazz", "classical", "indie", "funk", "reggae", "pop"]
public let meWho = ["m", "w"]

public func cleanMe(_ raw: Json?) -> Json? {
    guard isObj(raw), truthy(raw?["genre"]) else { return nil }
    let genre = raw?["genre"]?.stringValue ?? ""
    let who = raw?["who"]?.stringValue ?? ""
    return .object([
        "genre": .string(meGenres.contains(genre) ? genre : "rock"),
        "who": .string(meWho.contains(who) ? who : "m"),
        "lefty": .bool(raw?["lefty"] == .bool(true))
    ])
}

public func cleanGig(_ raw: Json?) -> Json? {
    guard case .object(let r)? = raw else { return nil }
    var best: [String: Json] = [:]
    var ready: [String: Json] = [:]
    for (id, v) in (r["best"]?.objectValue ?? [:]) where id.utf16.count <= 40 {
        if case .number(let n) = v, n >= 0, n <= 100 { best[id] = .number(jsRound(n)) }
    }
    for (id, v) in (r["ready"]?.objectValue ?? [:]) where id.utf16.count <= 40 {
        var days: [String] = []
        for d in v.arrayValue ?? [] { if case .string(let s) = d, dayRe.test(s) { days.append(s) } }
        days = Array(days.prefix(3))
        if days.isEmpty { continue }
        var seen: [String] = []
        for d in days where !seen.contains(d) { seen.append(d) }
        ready[id] = .array(seen.map { .string($0) })
    }
    if !truthy(r["seeded"]) {
        for (id, v) in best where (v.numberValue ?? 0) >= 80 && ready[id] == nil { ready[id] = .array([.string("2026-11-14")]) }
    }
    let shows = clampInt(r["shows"], 1e6)
    let fans = clampInt(r["fans"], 1e7)
    if shows != 0 || fans != 0 || !best.isEmpty || !ready.isEmpty {
        return .object(["shows": .number(shows), "fans": .number(fans), "best": .object(best), "ready": .object(ready), "seeded": .bool(true)])
    }
    return nil
}

private let merchGear: [(String, Double)] = [("rain", 2), ("double", 9), ("take", 3)]
private let merchOther = [
    "stock", "tweed", "pink", "teal", "black", "mint", "gold", "basement", "brick", "stars", "sunset",
    "wear-beanie", "wear-cap", "wear-bandana", "festival", "neon", "green", "headliner"
]
private let merchFree: Set<String> = ["stock", "pink", "teal", "basement", "festival", "neon"]
private let guitarShopIds = [
    "stickerriot", "tartanpin", "spraycancrack", "barebones", "toxicchecker", "flyerwall", "highline", "ghostspalt",
    "walnuthall", "velvetcrown", "redwoodhollow", "ziricotegrand", "islander", "arrowhead", "nova", "razorwing"
]
private let buildPricedIds = [
    "seafoam", "burgundy", "tobacco", "honey", "played", "nickel", "candy", "silverflake", "graphite", "midnight", "chrome",
    "marble", "gold", "worn", "leopard", "tiger", "cow", "checker", "paisley", "teal", "violet", "purple", "koa"
]

public func cleanMerch(_ raw: Json?) -> Json? {
    guard case .object(let r)? = raw else { return nil }
    var out: [String: Json] = [:]
    let allIds = Set(merchGear.map { $0.0 } + merchOther)
    let spent = clampInt(r["spent"], 1e7)
    if spent != 0 { out["spent"] = .number(spent) }
    for k in ["tips", "tspent"] {
        let v = clampInt(r[k], 1e7)
        if v != 0 { out[k] = .number(v) }
    }
    if truthy(r["tconv"]) { out["tconv"] = .num(1) }
    if truthy(r["lconv"]) { out["lconv"] = .num(1) }
    if truthy(r["hlseen"]) { out["hlseen"] = .num(1) }
    let test = clampInt(r["test"], 1e6)
    if test != 0 { out["test"] = .number(test) }
    var own: [String: Json] = [:]
    for (id, mx) in merchGear {
        let n = clampInt(r["own"]?[id], mx)
        if n != 0 { own[id] = .number(n) }
    }
    if !own.isEmpty { out["own"] = .object(own) }
    let shopIds = Set(guitarShopIds.map { "g-" + $0 })
    let buildIds = Set(buildPricedIds.map { "b-" + $0 })
    var has: [String] = []
    for v in r["has"]?.arrayValue ?? [] {
        guard case .string(let id) = v else { continue }
        let known = shopIds.contains(id) || buildIds.contains(id) || (allIds.contains(id) && !merchGear.contains { $0.0 == id })
        if known && !has.contains(id) { has.append(id) }
    }
    if !has.isEmpty { out["has"] = .array(has.map { .string($0) }) }
    func ownedOrFree(_ v: Json?) -> Bool {
        guard case .string(let id)? = v else { return false }
        return has.contains(id) || merchFree.contains(id)
    }
    if ownedOrFree(r["louie"]) { out["louie"] = r["louie"] }
    if ownedOrFree(r["backdrop"]) { out["backdrop"] = r["backdrop"] }
    if case .string(let g)? = r["guitar"], has.contains("g-" + g) { out["guitar"] = r["guitar"] }
    var rain: [Json] = []
    for d in r["rainDays"]?.arrayValue ?? [] { if case .string(let s) = d, dayRe.test(s) { rain.append(d) } }
    rain = Array(rain.suffix(60))
    if !rain.isEmpty { out["rainDays"] = .array(rain) }
    var told: [String] = []
    for v in r["told"]?.arrayValue ?? [] { if case .string(let id) = v, allIds.contains(id), !told.contains(id) { told.append(id) } }
    if !told.isEmpty { out["told"] = .array(told.map { .string($0) }) }
    return out.isEmpty ? nil : .object(out)
}

// MARK: Play history

let keepDays = 60.0

/// Drops the days older than 60 days back from `now`.
func pruneDays(_ days: inout [String: Json], _ clock: Clock) {
    let cut = clock.dayKey(clock.now - keepDays * day)
    for k in Array(days.keys) where jsLess(k, cut) { days[k] = nil }
}

/// { total, last, days }: counts of plays per day, keeping the last 60 days.
public func compactPlays(_ plays: [Json], _ log: Json? = nil, _ clock: Clock) -> Json {
    var total = log?["total"]?.numberValue ?? 0
    var last = log?["last"]?.numberValue ?? 0
    var days = log?["days"]?.objectValue ?? [:]
    for p in plays {
        guard case .number(let t) = p else { continue }
        total += 1
        last = Swift.max(last, t)
        let k = clock.dayKey(t)
        days[k] = .number((days[k]?.numberValue ?? 0) + 1)
    }
    pruneDays(&days, clock)
    return .object(["total": .number(total), "last": .number(last), "days": .object(days)])
}

/// Plays in the last 7 days (today and the 6 days before).
public func playsThisWeek(_ song: Json, _ clock: Clock) -> Int {
    if let plays = song["plays"]?.arrayValue {
        return plays.filter { if case .number(let t) = $0 { return t > clock.now - 7 * day }; return false }.count
    }
    let from = clock.dayKey(clock.now - 6 * day)
    var n = 0.0
    for (k, c) in song["playLog"]?["days"]?.objectValue ?? [:] where jsGreaterOrEqual(k, from) { n += c.numberValue ?? 0 }
    return safeInt(min(n, 1e9))
}

/// The days anything was played to its end, from the play logs.
public func playDays(_ songs: [Json], _ clock: Clock) -> Set<String> {
    var set = Set<String>()
    for s in songs {
        for t in s["plays"]?.arrayValue ?? [] { if case .number(let n) = t { set.insert(clock.dayKey(n)) } }
        for (k, n) in s["playLog"]?["days"]?.objectValue ?? [:] where (n.numberValue ?? 0) > 0 { set.insert(k) }
        for k in s["rainDays"]?.arrayValue ?? [] { if case .string(let d) = k { set.insert(d) } }
    }
    return set
}

/// The practice streak: runs back from today, or from yesterday while today has no play yet.
public func streakOf(_ songs: [Json], _ clock: Clock) -> Json {
    let days = playDays(songs, clock)
    func at(_ i: Int) -> String { clock.dayKey(clock.now - Double(i) * day) }
    let today = days.contains(at(0))
    var n = 0
    var i = today ? 0 : 1
    while days.contains(at(i)) { n += 1; i += 1 }
    let week = (0..<7).map { Json.bool(days.contains(at(6 - $0))) }
    return .object(["days": .num(n), "today": .bool(today), "week": .array(week)])
}

/// Plays that outlive a song: the counts of songs that left Recently deleted.
public func keepPlays(_ kept: Json?, _ entries: [Json], _ clock: Clock) -> Json? {
    var days = kept?["days"]?.objectValue ?? [:]
    var any = truthy(kept)
    for t in entries where t["type"]?.stringValue == "song" {
        for (k, n) in t["item"]?["playLog"]?["days"]?.objectValue ?? [:] {
            if let c = n.numberValue, c > 0 {
                days[k] = .number((days[k]?.numberValue ?? 0) + c)
                any = true
            }
        }
    }
    if !any { return nil }
    pruneDays(&days, clock)
    return .object(["days": .object(days)])
}

public func cleanKept(_ raw: Json?) -> Json? {
    guard isObj(raw), case .object(let rd)? = raw?["days"] else { return nil }
    var days: [String: Json] = [:]
    for (k, n) in rd where dayRe.test(k) {
        if case .number(let c) = n, c.isFinite, c > 0 { days[k] = .number(c.rounded(.down)) }
    }
    return days.isEmpty ? nil : .object(["days": .object(days)])
}

// MARK: Upgrading older saves

private let retiredSettings = [
    "playView", "scrollSpeed", "arcSweep", "stage", "songMap", "pauseDiagrams", "bass", "bassVol", "bassStyle", "bassOnly",
    "gigTime", "instrument", "tpLevel", "tpPart", "gigLines"
]

/// Sections of the saved library the engine keeps as they are (their rules are not part of this engine).
private let passThroughSections = ["tour", "skills", "curriculum", "quests", "charts", "xp", "rehearse", "duels", "builds", "opening", "boxes", "guitars", "fame", "songTour"]

/// The top-level fields of a backup the engine knows. Anything else is kept apart, as `extras`.
let knownTopLevel: Set<String> = Set(["songs", "sets", "trash", "settings", "journal", "kept", "sizes", "covers", "gig", "merch", "me"] + passThroughSections)

/// Brings an older save up to the current shape. `clock.now` stands in for the time the web app reads from the phone.
public func migrate(_ data: Json?, _ clock: Clock) -> Json {
    guard case .object(let d)? = data, case .array(let rawSongs)? = d["songs"] else { return blankLibrary() }
    var settings = defaultSettings
    if case .object(let own)? = d["settings"] { for (k, v) in own { settings[k] = v } }
    if let c = settings["capo"], case .bool(_) = c {} else { settings["capo"] = nil }
    let vRaw = d["settings"]?["v"]
    var v = 1.0
    if truthy(vRaw) { v = vRaw?.numberValue ?? 1000 }
    if v < 2 { settings["diagrams"] = .bool(false) }
    if v < 3 { settings["focus"] = .string("always") }
    if v < 4 { settings["speedMode"] = .string("length"); settings["countIn"] = .bool(true) }
    if v < 6 && settings["theme"] != .string("light") { settings["theme"] = .string("auto") }
    settings["v"] = .num(6)
    for k in retiredSettings { settings[k] = nil }

    let songs: [Json] = rawSongs.map { s in
        var song = s.objectValue ?? [:]
        if song["body"] == nil {
            if case .string(let t)? = song["tab"], !t.isEmpty { song["body"] = .string(t) } else { song["body"] = .string("") }
            song["tab"] = nil
        }
        if !truthy(song["format"]) {
            let body = song["body"]?.stringValue ?? ""
            song["format"] = .string(!body.isEmpty && looksLikeTab(body) ? "tab" : "chords")
        }
        if song["key"] == nil { song["key"] = .string("") }
        if case .array(let plays)? = song["plays"] {
            let existing: Json? = isObj(song["playLog"]) ? song["playLog"] : nil
            song["playLog"] = compactPlays(plays, existing, clock)
            song["plays"] = nil
        }
        return .object(song)
    }
    let sets: [Json] = (d["sets"]?.arrayValue ?? []).map { x in
        var o = x.objectValue ?? [:]
        o["songIds"] = .array(o["songIds"]?.arrayValue ?? [])
        return .object(o)
    }
    let cutoff = clock.now - trashDays * day
    let all = d["trash"]?.arrayValue ?? []
    func inDate(_ t: Json) -> Bool {
        guard truthy(t), truthy(t["item"]) else { return false }
        guard case .string(let s)? = t["deletedAt"], let at = parseDate(s, clock.zone) else { return false }
        return at > cutoff
    }
    let trash = all.filter { truthy($0) && truthy($0["item"]) && inDate($0) }
    let expired = all.filter { truthy($0) && truthy($0["item"]) && !inDate($0) }
    let kept = keepPlays(d["kept"], expired, clock)

    var out: [String: Json] = ["songs": .array(songs), "sets": .array(sets), "trash": .array(trash), "settings": .object(settings)]
    if let j = d["journal"], j.objectValue != nil || j.arrayValue != nil { out["journal"] = j }
    if let k = kept { out["kept"] = k }
    for key in passThroughSections { if isObj(d[key]) { out[key] = d[key] } }
    if let g = cleanGig(d["gig"]) { out["gig"] = g }
    if let m = cleanMerch(d["merch"]) { out["merch"] = m }
    if let me = cleanMe(d["me"]) { out["me"] = me }
    return .object(out)
}

// MARK: Choosing the library at start

/// What the phone's database holds: the library's JSON, when it was saved, and whether the last text-copy write worked.
public struct SavedLibrary {
    public var json: String?
    public var at: String?
    public var lsOk: Bool?
    public init(json: String?, at: String?, lsOk: Bool?) { self.json = json; self.at = at; self.lsOk = lsOk }
}

public struct PickedLibrary {
    public var lib: Json
    public var from: String
    public var mainBroken: Bool
}

/// The library lives in the phone's database as { json, at }, with a copy that carries its own save time (_savedAt).
/// The newer readable one wins. A copy without a time counts as newest, unless the database says the last copy write failed.
public func pickLibrary(main: SavedLibrary?, copyJson: String?, _ clock: Clock) -> PickedLibrary {
    func read(_ json: String?) -> Json? {
        guard let json = json, let d = try? Json.parse(json), case .object = d, isArr(d["songs"]) else { return nil }
        return d
    }
    let m = (main?.json).flatMap { truthy(.string($0)) ? read($0) : nil }
    let c = copyJson.flatMap { read($0) }
    let mAt = main?.at.flatMap { parseDate($0, clock.zone) } ?? 0
    var cAt = -Double.infinity
    if let c = c {
        if truthy(c["_savedAt"]) {
            cAt = c["_savedAt"]?.stringValue.flatMap { parseDate($0, clock.zone) } ?? 0
        } else {
            cAt = main?.lsOk == false ? -1 : Double.infinity
        }
    }
    let from: String = m != nil && (c == nil || mAt >= cAt) ? "main" : (c != nil ? "copy" : "none")
    var lib: Json? = from == "main" ? m : (from == "copy" ? c : nil)
    if case .object(var o)? = lib { o["_savedAt"] = nil; lib = .object(o) }
    return PickedLibrary(
        lib: lib != nil ? migrate(lib, clock) : blankLibrary(),
        from: from,
        mainBroken: truthy(.string(main?.json ?? "")) && m == nil
    )
}

/// The localStorage copy: the library's JSON with its save time added.
public func withSavedAt(_ json: String, _ at: String) -> String {
    var u = Array(json.utf16)
    while let l = u.last, isJSSpace(l) { u.removeLast() }
    if u.last == 125 { u.removeLast() }
    let tail = ",\"_savedAt\":" + Json.string(at).stringify() + "}"
    return fromUnits(u) + tail
}

// MARK: Checking a backup

public struct ImportResult {
    /// The library to save.
    public var data: Json
    /// Set covers that passed their checks, by set id.
    public var covers: Json
    /// How many songs or sets were left out.
    public var skipped: Int
    /// Top-level fields the engine does not know, kept for `backupOf` to write back unchanged.
    public var extras: [String: Json]
}

/// Checks a backup before it replaces the library. Nil when it is not a backup.
public func cleanImport(_ parsed: Json?, _ clock: Clock) -> ImportResult? {
    guard case .object(let p)? = parsed, case .array(let rawSongs)? = p["songs"] else { return nil }
    var skipped = 0
    var seen = Set<String>()
    func once(_ item: Json, _ clean: (Json?) -> Json?) -> Json? {
        guard let c = clean(item), let id = c["id"]?.stringValue, !seen.contains(id) else { skipped += 1; return nil }
        seen.insert(id)
        return c
    }
    var songs = rawSongs.compactMap { once($0, cleanSong) }
    seen.removeAll()
    let sets = (p["sets"]?.arrayValue ?? []).compactMap { once($0, cleanSet) }
    var trash: [Json] = []
    for t in p["trash"]?.arrayValue ?? [] {
        guard case .object(var o) = t, let type = o["type"]?.stringValue, type == "song" || type == "set" else { continue }
        guard let item = type == "song" ? cleanSong(o["item"]) : cleanSet(o["item"]) else { continue }
        o["item"] = item
        trash.append(.object(o))
    }
    var settings: [String: Json] = [:]
    for (k, v) in p["settings"]?.objectValue ?? [:] {
        if let d = defaultSettings[k] {
            if d == .null || typeName(d) == typeName(v) && !(v == .null) { settings[k] = v }
        } else {
            settings[k] = v
        }
    }
    if let th = settings["theme"]?.stringValue, ["auto", "dark", "light", "green", "headliner"].contains(th) {} else { settings["theme"] = nil }
    if let c = settings["capo"], case .bool(_) = c {} else { settings["capo"] = nil }
    if case .string(_)? = settings["playerName"] { settings["playerName"] = .string(cleanName(settings["playerName"])) }
    if p["sizes"]?.numberValue != backupSizes {
        func half(_ j: Json) -> Json {
            guard case .object(var o) = j else { return j }
            if o["size"] == .number(1) { o["size"] = .number(0.5) }
            return .object(o)
        }
        songs = songs.map(half)
        trash = trash.map { t in
            guard case .object(var o) = t, o["type"]?.stringValue == "song", let item = o["item"] else { return t }
            o["item"] = half(item)
            return .object(o)
        }
    }
    var input: [String: Json] = ["songs": .array(songs), "sets": .array(sets), "trash": .array(trash), "settings": .object(settings)]
    if isObj(p["journal"]), p["journal"]?["v"] == .num(1) { input["journal"] = p["journal"] }
    if let k = cleanKept(p["kept"]) { input["kept"] = k }
    for key in passThroughSections { if isObj(p[key]) { input[key] = p[key] } }
    if let g = cleanGig(p["gig"]) { input["gig"] = g }
    if let m = cleanMerch(p["merch"]) { input["merch"] = m }
    if let me = cleanMe(p["me"]) { input["me"] = me }
    var data = migrate(.object(input), clock)
    if case .object(var o) = data, case .object(var st)? = o["settings"] {
        if let th = st["theme"]?.stringValue, ["auto", "dark", "light", "green", "headliner"].contains(th) {} else { st["theme"] = .string("auto") }
        o["settings"] = .object(st)
        data = .object(o)
    }
    let setIds = Set((data["sets"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue })
    var covers: [String: Json] = [:]
    for (id, url) in p["covers"]?.objectValue ?? [:] {
        if setIds.contains(id), case .string(let u) = url, Double(u.utf16.count) <= coverMax, coverRe.test(u) { covers[id] = url }
    }
    var extras: [String: Json] = [:]
    for (k, v) in p where !knownTopLevel.contains(k) && k != "_savedAt" { extras[k] = v }
    return ImportResult(data: data, covers: .object(covers), skipped: skipped, extras: extras)
}

/// The backup file for a library: the library as saved, any fields this engine does not know put back as they were,
/// and the marker that says new songs start at half size. German word lists are left out.
public func backupOf(_ data: Json, extras: [String: Json] = [:], _ extra: [String: Json] = [:]) -> Json {
    guard case .object(var o) = data else { return data }
    if case .array(let songs)? = o["songs"] {
        o["songs"] = .array(songs.map { s in
            guard case .object(var so) = s, so["de"] != nil else { return s }
            so["de"] = nil
            return .object(so)
        })
    }
    for (k, v) in extras where o[k] == nil { o[k] = v }
    for (k, v) in extra { o[k] = v }
    o["sizes"] = .number(backupSizes)
    return .object(o)
}
