import Foundation

// Get the song: the rules that turn a chord chart and a lyric library's words into a sheet.
// The chart holds chords and section names. The words come only from a lyric library or the player.
// Everything here is held to the web app's answers in answers/lookup.json.

// MARK: Reading what came back

private let trailingCommaRe = Rx(#",\s*([}\]])"#)

/// The first whole JSON object in a reply, whatever words or stray braces sit around it.
public func jsonInReply(_ text: String) -> Json? {
    let u = Array(text.utf8)
    var i = 0
    while let start = u[i...].firstIndex(of: 123) {
        var depth = 0
        var inText = false
        var escaped = false
        var k = start
        while k < u.count {
            let c = u[k]
            if inText {
                if escaped { escaped = false } else if c == 92 { escaped = true } else if c == 34 { inText = false }
            } else if c == 34 {
                inText = true
            } else if c == 123 {
                depth += 1
            } else if c == 125 {
                depth -= 1
                if depth == 0 {
                    let piece = String(decoding: u[start...k], as: UTF8.self)
                    for p in [piece, trailingCommaRe.replaceAll(piece, { $0.group(1) ?? "" })] {
                        if let j = try? Json.parse(p), j.objectValue != nil { return j }
                    }
                    break
                }
            }
            k += 1
        }
        i = start + 1
    }
    return nil
}

/// A value as text, the way JavaScript's `String(x || "")` reads it.
private func said(_ j: Json?) -> String {
    switch j {
    case .string(let s)?: return s
    case .number(let d)?: return d == 0 || d.isNaN ? "" : jsNumberString(d)
    case .bool(true)?: return "true"
    default: return ""
    }
}

/// A value as a number, the way JavaScript's `+x` reads it; NaN when it isn't one.
private func number(_ j: Json?) -> Double {
    switch j {
    case .number(let d)?: return d
    case .string(let s)?:
        let t = jsTrim(s)
        return t.isEmpty ? 0 : jsNumber(t)
    case .bool(let b)?: return b ? 1 : 0
    case .null?: return 0
    default: return .nan
    }
}

private let leadingIntRe = Rx(#"^\s*([+-]?\d+)"#)

/// The whole number a value starts with, or 0.
private func leadingInt(_ j: Json?) -> Int {
    let s = if case .number(let d)? = j { jsNumberString(d) } else { said(j) }
    return leadingIntRe.first(s)?.group(1).flatMap { Double($0) }.map { safeInt($0) } ?? 0
}

// MARK: The chart

private let fingerRe = Rx("^finger", ignoreCase: true)
private let notFingerRe = Rx(#"[^A-Za-z0-9 ,:'-]"#)
private let notStrumRe = Rx(#"[^DUdux\-\s]"#)
private let spacesRe = Rx(#"\s+"#)
private let chordGapRe = Rx(#"[\s|,]+"#)
private let partNameRe = Rx(#"^(intro|verse|pre-?chorus|chorus|bridge|outro|solo|interlude|instrumental|tag|refrain|coda|ending|break|hook|riff)(\s*\d+)?$"#, ignoreCase: true)
private let wordStartRe = Rx(#"\b\w"#)

private func pieces(_ s: String, _ gap: Rx) -> [String] {
    jsSplit(gap.replaceAll(s) { _ in "\n" }, "\n").map { jsTrim($0) }
}

/// A chord chart as a sheet: capo and strum, then each section's chords, eight to a row. No words.
public func buildChart(_ ai: Json) -> String {
    var lines: [String] = []
    let capo = max(0, min(9, leadingInt(ai["capo"])))
    let raw = jsTrim(said(ai["strum"]))
    let finger = fingerRe.test(raw)
    let strum = finger
        ? jsSlice(spacesRe.replaceAll(notFingerRe.replaceAll(raw) { _ in "" }) { _ in " " }, 0, 60)
        : jsSlice(String(jsTrim(spacesRe.replaceAll(notStrumRe.replaceAll(raw) { _ in "" }) { _ in " " }).map { $0 == "d" ? "D" : $0 == "u" ? "U" : $0 }), 0, 32)
    var head: [String] = []
    if capo > 0 { head.append("Capo \(capo)") }
    if !strum.isEmpty { head.append(finger ? strum : "Strum: \(strum)") }
    if !head.isEmpty { lines += [head.joined(separator: " \u{B7} "), ""] }
    for sec in ai["sections"]?.arrayValue ?? [] {
        let name = jsTrim(said(sec["name"]))
        let chords = pieces(said(sec["chords"]), chordGapRe).filter { isChord($0) }
        if chords.isEmpty { continue }
        let reps = max(1, min(8, leadingInt(sec["repeat"]) == 0 ? 1 : leadingInt(sec["repeat"])))
        let title = partNameRe.test(name) ? wordStartRe.replaceAll(name) { $0.whole.uppercased() } : "Part"
        lines.append("[\(title)]" + (reps > 1 ? " (x\(reps))" : ""))
        for i in stride(from: 0, to: chords.count, by: 8) { lines.append(chords[i..<min(chords.count, i + 8)].joined(separator: "   ")) }
        lines.append("")
    }
    return jsTrim(lines.joined(separator: "\n"))
}

private let headLineRe = Rx(#"^\s*(key|capo|tuning|tempo|bpm|strum)\b"#, ignoreCase: true)
private let squareRe = Rx(#"\[([^\]]+)\]"#)

/// A sheet's sections and the chords each plays once through, with no words and no positions.
public func chartOfSheet(_ body: String) -> String {
    var out: [(head: String?, name: String, chords: [String])] = []
    var inPart = false
    for line in jsSplit(normalizeNewlines(body), "\n") {
        if let sec = sectionRe.first(line) {
            out.append((nil, jsTrim(sec.group(1) ?? sec.group(2) ?? ""), []))
            inPart = true
            continue
        }
        if jsTrim(line).isEmpty { continue }
        guard inPart else {
            if headLineRe.test(line) { out.append((jsTrim(line), "", [])) }
            continue
        }
        if isChordLine(line) {
            out[out.count - 1].chords += splitWS(jsTrim(line)).map { stripParens($0) }.filter { isChord($0) }
        } else {
            out[out.count - 1].chords += squareRe.all(line).compactMap { $0.group(1) }.filter { isChord($0) }
        }
    }
    func once(_ cs: [String]) -> [String] {
        for p in 1..<max(1, cs.count) where cs.indices.allSatisfy({ cs[$0] == cs[$0 % p] }) { return Array(cs[0..<p]) }
        return cs
    }
    return out.filter { $0.head?.isEmpty == false || !$0.chords.isEmpty }
        .map { $0.head ?? "[\($0.name)]\n\(once($0.chords).joined(separator: " "))" }.joined(separator: "\n\n")
}

// MARK: Words under a chart, by guess

private let kinds = ["verse": "verse", "pre-chorus": "pre", "prechorus": "pre", "chorus": "chorus", "refrain": "chorus", "hook": "chorus", "bridge": "bridge", "tag": "chorus",
                     "coda": "outro", "outro": "outro", "ending": "outro", "intro": "intro", "solo": "solo", "interlude": "solo", "instrumental": "solo", "break": "solo", "riff": "intro"]
private let sung: Set<String> = ["verse", "pre", "chorus", "bridge"]
private let endNumberRe = Rx(#"\s*\d+$"#)
private let preChorusRe = Rx("^pre-?chorus$")

private func kindOf(_ name: String) -> String {
    let n = spacesRe.replaceAll(endNumberRe.replaceAll(name.lowercased()) { _ in "" }) { _ in "-" }
    return kinds[preChorusRe.test(n) ? "pre-chorus" : n] ?? ""
}

private struct ChartPart { var name: String; var kind: String; var chords: [String] }
private let timesRe = Rx(#"\s*\(x\d+\)\s*$"#, ignoreCase: true)

private func chartSections(_ body: String) -> (head: [String], parts: [ChartPart]) {
    var head: [String] = []
    var parts: [ChartPart] = []
    for line in jsSplit(body, "\n") {
        if let sec = sectionRe.first(line) {
            let name = jsTrim(timesRe.replaceAll(sec.group(1) ?? sec.group(2) ?? "") { _ in "" })
            parts.append(ChartPart(name: name, kind: kindOf(name), chords: []))
            continue
        }
        if jsTrim(line).isEmpty { continue }
        if parts.isEmpty { head.append(line) } else if isChordLine(line) {
            parts[parts.count - 1].chords += splitWS(jsTrim(line)).filter { isChord($0) }
        }
    }
    return (head, parts.filter { !$0.chords.isEmpty })
}

public struct Stanza: Equatable {
    public var name: String
    public var kind: String
    public var lines: [String]
}

private let squareNameRe = Rx(#"^\[([^\]]+)\]$"#)
private let plainNameRe = Rx(#"^\(?((?:intro|verse|pre-?chorus|chorus|bridge|outro|refrain|hook|tag)(?:\s*\d+)?)\)?\s*:?$"#, ignoreCase: true)
private let endTimesRe = Rx(#"\s*[x×]\s*\d+$"#, ignoreCase: true)
private let afterColonRe = Rx(#"\s*:\s*.*$"#)

/// Lyrics as stanzas: blank lines and names such as [Chorus] start a new one.
public func lyricStanzas(_ text: String) -> [Stanza] {
    var out: [Stanza] = []
    var open = false
    for raw in jsSplit(normalizeNewlines(text), "\n") {
        let line = jsTrim(raw)
        if line.isEmpty { open = false; continue }
        if let named = (squareNameRe.first(line) ?? plainNameRe.first(line))?.group(1) {
            let name = endTimesRe.replaceAll(named) { _ in "" }
            out.append(Stanza(name: jsTrim(name), kind: kindOf(afterColonRe.replaceAll(name) { _ in "" }), lines: []))
            open = true
            continue
        }
        if !open { out.append(Stanza(name: "", kind: "", lines: [])); open = true }
        out[out.count - 1].lines.append(line)
    }
    return out.filter { !$0.lines.isEmpty }
}

private let wordRe = Rx(#"\S+"#)

private func padded(_ s: String, _ n: Int) -> String { s + jsRepeat(" ", n - jsLen(s)) }

private func stanzaLines(_ lines: [String], _ chords: [String]) -> [String] {
    var out: [String] = []
    var at = 0
    let per = chords.count == 1 ? 1 : 2
    for line in lines {
        let words = wordRe.all(line)
        var take: [String] = []
        for _ in 0..<per { take.append(chords[at % chords.count]); at += 1 }
        let cols = per == 1 || words.count < 2 ? [0] : [0, words[words.count / 2].index]
        var row = ""
        for (i, c) in take.prefix(cols.count).enumerated() { row = padded(row, i > 0 ? max(cols[i], jsLen(row) + 1) : 0) + c }
        if cols.count < take.count { row += " " + take.dropFirst(cols.count).joined(separator: " ") }
        out += [row, line]
    }
    return out
}

/// The chart's chords spread over the words, two to a line, as a first guess. Nil when either has nothing to use.
public func mergeWords(_ chart: String, _ lyrics: String) -> String? {
    let (head, parts) = chartSections(chart)
    var left = lyricStanzas(lyrics)
    if parts.isEmpty || left.isEmpty { return nil }
    var out = head
    if !head.isEmpty { out.append("") }
    func emit(_ name: String, _ lines: [String]) { out += ["[\(name)]"] + lines + [""] }
    for p in parts {
        if !p.kind.isEmpty && !sung.contains(p.kind) { emit(p.name, [p.chords.joined(separator: "   ")]); continue }
        guard let i = left.firstIndex(where: { $0.kind.isEmpty || $0.kind == p.kind }) else { continue }
        let st = left.remove(at: i)
        emit(st.name.isEmpty ? p.name : st.name, stanzaLines(st.lines, p.chords))
    }
    for st in left {
        let p = parts.first { $0.kind == st.kind } ?? parts.first { sung.contains($0.kind) } ?? parts[0]
        emit(st.name.isEmpty ? p.name : st.name, stanzaLines(st.lines, p.chords))
    }
    return jsTrim(out.joined(separator: "\n"))
}

// MARK: Chords where the chord sites have them

public struct NumberedLine: Equatable {
    public var n: Int
    /// The stanza it is in, from 1.
    public var stanza: Int
    public var text: String
    /// Where each word starts.
    public var words: [Int]
}

public struct NumberedLyrics: Equatable {
    public var stanzas: [Stanza]
    public var lines: [NumberedLine]
    /// The lyrics as they are sent, each line and word with its number.
    public var prompt: String
}

public func numberLyrics(_ text: String) -> NumberedLyrics {
    let stanzas = lyricStanzas(text)
    var lines: [NumberedLine] = []
    var blocks: [String] = []
    for (i, st) in stanzas.enumerated() {
        var rows = ["Stanza \(i + 1)" + (st.name.isEmpty ? "" : " (\(st.name))")]
        for t in st.lines {
            let words = wordRe.all(t)
            lines.append(NumberedLine(n: lines.count + 1, stanza: i + 1, text: t, words: words.map { $0.index }))
            rows.append("\(lines.count)| " + words.enumerated().map { "[\($0.offset + 1)]\($0.element.whole)" }.joined(separator: " "))
        }
        blocks.append(rows.joined(separator: "\n"))
    }
    return NumberedLyrics(stanzas: stanzas, lines: lines, prompt: blocks.joined(separator: "\n\n"))
}

private let slashTailRe = Rx(#"\/.*$"#)
private let rootRe = Rx(#"^[A-G][#b]?m?(?!aj)"#)

/// A placed chord by the chart's own name for it, or empty when the chart has nothing like it.
public func chartChord(_ name: String, _ allowed: Set<String>) -> String {
    if allowed.isEmpty || allowed.contains(name) { return name }
    let bare = slashTailRe.replaceAll(name) { _ in "" }
    if allowed.contains(bare) { return bare }
    let root = rootRe.first(bare)?.whole ?? ""
    return allowed.contains(root) ? root : ""
}

public struct PlacedChord: Equatable {
    /// 0 is before the singing, 1 the first word, one past the last word is after the singing.
    public var word: Int
    public var chord: String
}

public struct PlacedPart: Equatable {
    public var section: String
    /// A sung part's stanza, or nil for a part with no singing.
    public var stanza: Int?
    public var from: Int?
    public var to: Int?
    public var chords: [String] = []
    public var times = 1
}

public struct Placed: Equatable {
    public var lines: [Int: [PlacedChord]]
    public var parts: [PlacedPart]
    public var confidence: String
}

private let squaresRe = Rx(#"[\[\]]"#)

/// Checks an answer that places chords: real chords from the chart, lines and stanzas that exist, words within the line.
/// Nil when too little of it can be used.
public func cleanPlaced(_ j: Json?, _ num: NumberedLyrics, _ allowed: Set<String> = []) -> Placed? {
    guard let j, j.objectValue != nil, j["found"] != .bool(false) else { return nil }
    var lines: [Int: [PlacedChord]] = [:]
    for x in j["lines"]?.arrayValue ?? [] {
        let n = number(x["n"])
        guard n == n.rounded(), n >= 1, n <= Double(num.lines.count), let c = x["c"]?.arrayValue else { continue }
        let line = num.lines[Int(n) - 1]
        let cs = c.map { p -> PlacedChord in
            let w = number(p[0])
            return PlacedChord(word: Int(max(0, min(Double(line.words.count + 1), w.isNaN ? 0 : w.rounded(.down)))), chord: chartChord(jsTrim(said(p[1])), allowed))
        }.filter { isChord($0.chord) }
        if cs.isEmpty { continue }
        let sorted = cs.enumerated().sorted { ($0.element.word, $0.offset) < ($1.element.word, $1.offset) }.map { $0.element }
        lines[line.n] = Array(sorted.prefix(8))
    }
    var parts: [PlacedPart] = []
    for it in j["sheet"]?.arrayValue ?? [] {
        let section = jsSlice(jsTrim(squaresRe.replaceAll(said(it["section"])) { _ in "" }), 0, 30)
        let s = number(it["stanza"])
        if s == s.rounded(), s >= 1, s <= Double(num.stanzas.count) {
            let st = num.lines.filter { $0.stanza == Int(s) }.map { $0.n }
            guard let first = st.first, let last = st.last else { continue }
            func inside(_ j: Json?) -> Int? { let d = number(j); return st.first { Double($0) == d } }
            let from = inside(it["from"]) ?? first
            var to = last
            if let t = inside(it["to"]), t >= from { to = t }
            let part = from != first || to != last
            parts.append(PlacedPart(section: section, stanza: Int(s), from: part ? from : nil, to: part ? to : nil))
        } else if let c = it["chords"]?.stringValue {
            let ch = Array(splitWS(jsTrim(c)).map { chartChord($0, allowed) }.filter { isChord($0) }.prefix(32))
            let r = number(it["repeat"])
            if !ch.isEmpty && !section.isEmpty { parts.append(PlacedPart(section: section, chords: ch, times: Int(max(1, min(8, r.isNaN || r == 0 ? 1 : r.rounded(.down)))))) }
        }
    }
    if lines.count < min(3, num.lines.count) || !parts.contains(where: { $0.stanza != nil }) { return nil }
    let sure = j["confidence"]?.stringValue ?? ""
    return Placed(lines: lines, parts: parts, confidence: ["high", "medium", "low"].contains(sure) ? sure : "")
}

/// One row of chords and the line under it, each chord over the word it starts on.
private func placedPair(_ l: NumberedLine, _ cs: [PlacedChord]) -> [String] {
    let lead = cs.filter { $0.word == 0 }.map { $0.chord }.joined(separator: " ")
    let pad = lead.isEmpty ? 0 : jsLen(lead) + 2
    var row = lead
    for c in cs where c.word > 0 {
        let col = pad + (l.words.isEmpty ? 0 : c.word > l.words.count ? jsLen(l.text) + 2 : l.words[c.word - 1])
        row = padded(row, row.isEmpty ? col : max(col, jsLen(row) + 1)) + c.chord
    }
    return [row, jsRepeat(" ", pad) + l.text]
}

/// The sheet with each chord over its word. No line of the lyrics is ever left out.
public func placedSheet(_ chart: String, _ lyrics: String, _ placed: Placed) -> String? {
    let num = numberLyrics(lyrics)
    if num.lines.isEmpty { return nil }
    let head = chartSections(chart).head
    var out = head
    if !head.isEmpty { out.append("") }
    var used = Set<Int>()
    func part(_ ls: [NumberedLine], _ name: String) {
        guard let f = ls.first else { return }
        let own = num.stanzas[f.stanza - 1].name
        out.append("[\(!name.isEmpty ? name : own.isEmpty ? "Verse" : own)]")
        for l in ls {
            used.insert(l.n)
            if let cs = placed.lines[l.n] { out += placedPair(l, cs) } else { out.append(l.text) }
        }
        out.append("")
    }
    for p in placed.parts {
        if let s = p.stanza {
            part(num.lines.filter { $0.stanza == s && (p.from == nil || ($0.n >= p.from ?? 0 && $0.n <= p.to ?? 0)) }, p.section)
        } else {
            out += ["[\(p.section)]"] + Array(repeating: p.chords.joined(separator: "   "), count: min(4, p.times)) + [""]
        }
    }
    for i in num.stanzas.indices { part(num.lines.filter { $0.stanza == i + 1 && !used.contains($0.n) }, "") }
    return nameRepeats(jsTrim(out.joined(separator: "\n")))
}

private let notPlainRe = Rx("[^a-z0-9']+")
private let chorusRe = Rx(#"^chorus\b"#, ignoreCase: true)

/// Section names that agree with the words: parts with the same words share a name, and the ones sung most are the Chorus.
public func nameRepeats(_ body: String) -> String {
    var rows = jsSplit(body, "\n")
    var secs: [(row: Int, name: String, words: [String])] = []
    for (i, r) in rows.enumerated() {
        if let m = sectionRe.first(r) {
            secs.append((i, jsTrim(m.group(1) ?? m.group(2) ?? ""), []))
        } else if !secs.isEmpty, !jsTrim(r).isEmpty, !isChordLine(r) {
            secs[secs.count - 1].words.append(jsTrim(notPlainRe.replaceAll(r.lowercased()) { _ in " " }))
        }
    }
    var order: [String] = []
    var groups: [String: [(row: Int, name: String, words: [String])]] = [:]
    for s in secs where s.words.count >= 2 {
        let k = s.words.joined(separator: "|")
        if groups[k] == nil { order.append(k) }
        groups[k, default: []].append(s)
    }
    // the most repeated words; the earliest of equals, since `order` runs down the page
    var top: String?
    for k in order where groups[k]!.count >= 2 && groups[k]!.count > (top.map { groups[$0]!.count } ?? 0) { top = k }
    guard let top else { return body }
    for k in order {
        let g = groups[k]!
        let plain = g.first { !chorusRe.test($0.name) }?.name ?? ""
        let own = !g[0].name.isEmpty && !chorusRe.test(g[0].name) ? g[0].name : plain
        let name = k == top ? "Chorus" : own.isEmpty ? "Verse" : own
        for s in g where s.name != name { rows[s.row] = "[\(name)]" }
    }
    return rows.joined(separator: "\n")
}

/// The words of a sheet by section, with the chord rows left out.
public func lyricsOfSheet(_ body: String) -> String {
    var out: [String] = []
    for line in jsSplit(body, "\n") {
        if let sec = sectionRe.first(line) { out += ["", "[\(jsTrim(sec.group(1) ?? sec.group(2) ?? ""))]"]; continue }
        if jsTrim(line).isEmpty { if let l = out.last, !l.isEmpty { out.append("") }; continue }
        if !isChordLine(line) { out.append(jsTrim(line)) }
    }
    return jsTrim(emptyPartRe.replaceAll(out.joined(separator: "\n")) { _ in "" })
}
private let emptyPartRe = Rx(#"\[[^\]]*\]\n(?=\n|\[|$)"#)

/// How chords are placed by this version, saved with the song so the web app and later versions know.
public let spotsVersion = 2

// MARK: Which recording's words

/// One recording's words in a lyric library.
public struct LyricsVersion: Equatable, Identifiable {
    public var id: String
    public var track: String
    public var artist: String
    public var album: String
    public var seconds: Double
    public var words: String
    public var timed: Bool
    public init(id: String, track: String, artist: String, album: String, seconds: Double, words: String, timed: Bool) {
        self.id = id; self.track = track; self.artist = artist; self.album = album; self.seconds = seconds; self.words = words; self.timed = timed
    }
}

private let bracketedRe = Rx(#"\(.*?\)|\[.*?\]"#)
private let notNameRe = Rx("[^a-z0-9]+")
private let oddRe = Rx(#"\b(live|karaoke|cover|tribute|remix|instrumental|drumless|backing|acapella|a cappella|sped up|slowed|demo|8 ?bit|lullaby|piano version|re ?recorded)\b"#)
private let tailBracketRe = Rx(#"\s*[(\[][^)\]]*[)\]]"#)
private let tailVersionRe = Rx(#"\s+[-–]\s+(?:\d{4}\s+)?(?:remaster(?:ed)?|live|mono|stereo|single|radio|acoustic|deluxe|bonus|version|edit|mix)\b.*$"#, ignoreCase: true)
private let tailFeatRe = Rx(#"\s+(?:feat\.?|ft\.?|featuring)\s+.*$"#, ignoreCase: true)
private let artistGapRe = Rx(#"\s*(?:,|&|\s+and\s+|\s+feat\.?\s+|\s+ft\.?\s+|\s+featuring\s+|\s+x\s+|\s+with\s+)\s*"#, ignoreCase: true)

private func plainName(_ s: String) -> String {
    let flat = String(String.UnicodeScalarView(s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }))
    let open = bracketedRe.replaceAll(flat) { _ in " " }.replacingOccurrences(of: "&", with: "and")
    return jsTrim(notNameRe.replaceAll(open) { _ in " " })
}

/// A title without "(Remastered 2011)", "- Live" or "feat. X".
public func plainTitle(_ t: String) -> String {
    jsTrim(tailFeatRe.replaceAll(tailVersionRe.replaceAll(tailBracketRe.replaceAll(t) { _ in "" }) { _ in "" }) { _ in "" })
}

/// The first of several artists.
public func firstArtist(_ a: String) -> String {
    jsTrim(artistGapRe.first(a).map { jsSlice(a, 0, $0.index) } ?? a)
}

/// The versions that are this song, best first: closest to the length, studio before live or covers, timed before plain.
public func pickVersions(_ list: [LyricsVersion], title: String = "", artist: String = "", seconds: Double = 0) -> [LyricsVersion] {
    let t = plainName(title)
    let a = plainName(artist)
    // JavaScript finds an empty name inside any other
    func alike(_ x: String, _ y: String) -> Bool { x.isEmpty || y.isEmpty || x.contains(y) || y.contains(x) }
    let ok = list.filter { !jsTrim($0.words).isEmpty && (t.isEmpty || alike(plainName($0.track), t)) && (a.isEmpty || alike(plainName($0.artist), a)) }
    func round(_ v: LyricsVersion) -> Int { safeInt(jsRound(v.seconds)) }
    var seen = Set<String>()
    let once = ok.filter { seen.insert(plainName($0.album) + "|\(round($0))").inserted }
    var counts: [Int: Int] = [:]
    for v in ok { for k in (round(v) - 2)...(round(v) + 2) { counts[k, default: 0] += 1 } }
    let common = counts.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key ?? 0
    let want = seconds > 0 ? seconds : Double(common)
    let plain = !oddRe.test(title.lowercased())
    func score(_ v: LyricsVersion) -> Double {
        let off = abs(v.seconds - want)
        return (off <= 4 ? 0 : 1000 + off) + (plain && oddRe.test((v.album + " " + v.track).lowercased()) ? 500 : 0) + (v.timed ? 0 : 5)
    }
    return once.enumerated().sorted { (score($0.element), $0.offset) < (score($1.element), $1.offset) }.map { $0.element }
}

// MARK: What the player can play

public struct PlayerLevel: Equatable {
    /// Chords in songs they have nailed, or in every song when none is marked. Most used first.
    public var plays: [String]
    public var learning: [String]
    /// Changes in their songs that they play least, such as "C to F".
    public var work: [String]
    public init(plays: [String], learning: [String], work: [String]) { self.plays = plays; self.learning = learning; self.work = work }
}

private func mostUsed(_ songs: [Json]) -> [String] {
    var order: [String] = []
    var n: [String: Int] = [:]
    for s in songs { for c in chordsUsed(s["body"]?.stringValue ?? "") { if n[c] == nil { order.append(c) }; n[c, default: 0] += 1 } }
    return order.enumerated().sorted { (-n[$0.element]!, $0.offset) < (-n[$1.element]!, $1.offset) }.map { $0.element }
}

private struct Change { var n = 0; var ways: [(String, String, Int)] = [] }

private func songChanges(_ song: Json) -> [(String, Change)] {
    if song["format"]?.stringValue == "tab" { return [] }
    let body = song["body"]?.stringValue ?? ""
    let steps = (song["transpose"]?.intValue ?? 0) + (song["capoOff"]?.boolValue == true ? bodyCapo(body) : 0)
    var seq: [String] = []
    for l in chordModel(body) {
        var cs: [String] = []
        switch l {
        case .lyric(_, _, _, _, let chords): cs = chords.map { $0.chord }
        case .chords(_, let text): cs = splitWS(text).map { stripParens($0) }
        default: break
        }
        for c in cs where isChord(c) { seq.append(transposeChord(c, steps, Array(c.utf16).dropFirst().first == 98)) }
    }
    var order: [String] = []
    var out: [String: Change] = [:]
    for (a, b) in zip(seq, seq.dropFirst()) where a != b {
        let k = a < b ? a + "|" + b : b + "|" + a
        if out[k] == nil { order.append(k) }
        out[k, default: Change()].n += 1
        if let i = out[k]!.ways.firstIndex(where: { $0.0 == a && $0.1 == b }) { out[k]!.ways[i].2 += 1 } else { out[k]!.ways.append((a, b, 1)) }
    }
    return order.map { ($0, out[$0]!) }
}

/// The changes to work on: in their songs twice or more, and played least this week.
private func changesToWorkOn(_ songs: [Json], _ clock: Clock) -> [String] {
    var order: [String] = []
    var all: [String: (week: Int, n: Int, ways: [(String, String, Int)])] = [:]
    for s in songs {
        let w = playsThisWeek(s, clock)
        for (k, x) in songChanges(s) {
            if all[k] == nil { order.append(k); all[k] = (0, 0, []) }
            all[k]!.week += min(w, 1_000_000) * x.n
            all[k]!.n += x.n
            for d in x.ways {
                if let i = all[k]!.ways.firstIndex(where: { $0.0 == d.0 && $0.1 == d.1 }) { all[k]!.ways[i].2 += d.2 } else { all[k]!.ways.append(d) }
            }
        }
    }
    let list = order.enumerated().map { (key: $0.element, at: $0.offset, x: all[$0.element]!) }
    let most = list.filter { $0.x.week > 0 }.sorted { ($1.x.week, $1.x.n, $0.at) < ($0.x.week, $0.x.n, $1.at) }.prefix(4)
    let quiet = max(2, Double(most.first?.x.week ?? 0) / 10)
    return list.filter { c in c.x.n >= 2 && !most.contains { $0.key == c.key } && Double(c.x.week) <= quiet }
        .sorted { ($0.x.week, -$0.x.n, $0.key) < ($1.x.week, -$1.x.n, $1.key) }.prefix(2)
        .compactMap { c in
            var best = c.x.ways.first
            for w in c.x.ways where w.2 > (best?.2 ?? 0) { best = w }
            return best.map { "\($0.0) to \($0.1)" }
        }
}

/// What a chart for "My level" is told: the chords they play, the ones they're learning and the changes to work on.
public func playerLevel(_ songs: [Json], _ clock: Clock) -> PlayerLevel {
    let got = songs.filter { $0["status"]?.stringValue == "got" }
    let plays = Array(mostUsed(got.isEmpty ? songs : got).prefix(24))
    let learning = mostUsed(songs.filter { $0["status"]?.stringValue == "learning" }).filter { !plays.contains($0) }.prefix(12)
    return PlayerLevel(plays: plays, learning: Array(learning), work: changesToWorkOn(songs, clock))
}
