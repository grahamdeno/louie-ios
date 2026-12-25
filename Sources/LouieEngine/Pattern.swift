import Foundation

// Fill the rest: one part's chords, repeated through the parts that are shaped like it.
//
// A pattern keeps each chord by the syllable it falls on, not by its place in the text, so it fits other words.
// The song's `pattern` field records which parts share one:
//
//   [{"rows": [[["G",0],["D",4]], ...],                                      the pattern, a row of chords for each line
//     "parts": [{"i":0, "w":"9f3c…", "take":[0,1], "hand":[1]}, ...]}]       which row each line takes, and which lines are the player's own
//
// `i` is the part's number and `w` a fingerprint of its words. A part whose words have changed no longer counts, so an
// old record can never put chords on the wrong lines. The words themselves are never in the record.

// MARK: The parts of a song

/// A line that is sung, and the chords over it in reading order. `line` is its number in the body.
public struct SungLine: Equatable, Sendable {
    public let line: Int
    public let text: String
    public let chords: [ChordSpot]
    let inline: Bool
}

/// A verse, a chorus or any other run of sung lines.
public struct SongPart: Equatable, Identifiable, Sendable {
    public let id: Int
    public var name: String
    public var lines: [SungLine]
    public var hasChords: Bool { lines.contains { !$0.chords.isEmpty } }
}

private let aboutRe = Rx(#"^\s*\[?(?:capo\s*:?\s*\d|(?:tuning|tuned|strum|strumming|key|tempo|bpm)\s*:)"#, ignoreCase: true)
private let numberedRe = Rx(#"\d\s*$"#)

/// The song's parts that have words. A name in the sheet starts one. So does a blank line, when the lines have no name
/// or the named part already has a verse's worth.
public func songParts(_ body: String) -> [SongPart] {
    var parts: [SongPart] = []
    var name: String?
    var open = false
    var blank = false
    for l in chordModel(body) {
        switch l {
        case .blank: blank = true
        case .section(_, let t): name = aboutRe.test(t) ? nil : t; open = false; blank = false
        case .tab, .chords: break
        case .lyric(let i, let chordLine, let inline, let text, let chords):
            if chords.isEmpty && aboutRe.test(text) { continue }
            if open && blank && (name == nil || parts[parts.count - 1].lines.count >= 4) { open = false; name = nil }
            if !open { parts.append(SongPart(id: parts.count, name: name ?? "", lines: [])); open = true }
            blank = false
            let order = chords.enumerated().sorted { ($0.element.pos, $0.offset) < ($1.element.pos, $1.offset) }.map { $0.element }
            parts[parts.count - 1].lines.append(SungLine(line: i, text: text, chords: order, inline: inline && chordLine < 0))
        }
    }
    return named(parts)
}

/// Gives every part a name of its own: "Verse" three times is Verse 1, Verse 2 and Verse 3.
private func named(_ parts: [SongPart]) -> [SongPart] {
    var out = parts
    let given = Set(parts.map { $0.name })
    var used = Set<String>()
    for i in out.indices {
        let base = out[i].name
        if base.isEmpty { out[i].name = "Part \(i + 1)" } else if parts.filter({ $0.name == base }).count > 1 {
            let nth = parts[...i].filter { $0.name == base }.count
            let plain = !numberedRe.test(base) && (1...parts.count).allSatisfy { !given.contains("\(base) \($0)") }
            if plain { out[i].name = "\(base) \(nth)" } else if nth > 1 { out[i].name = "\(base) (\(nth))" }
        }
        while used.contains(out[i].name) { out[i].name += " again" }
        used.insert(out[i].name)
    }
    return out
}

// MARK: Words and syllables

public struct SungWord: Equatable, Sendable {
    public let text: String
    /// Where it starts, in UTF-16 units.
    public let pos: Int
    public var end: Int { pos + jsLen(text) }
}

public func sungWords(_ text: String) -> [SungWord] {
    wordsRe.all(text).map { SungWord(text: $0.whole, pos: $0.index) }
}
private let wordsRe = Rx(#"\S+"#)

/// The word a chord belongs to: the one it starts in or after. Over the gap before a word it is that word's, as the song page draws it.
public func wordUnder(_ pos: Int, _ words: [SungWord]) -> Int? {
    guard !words.isEmpty else { return nil }
    let w = words.lastIndex { $0.pos <= pos } ?? 0
    return pos >= words[w].end && w + 1 < words.count && words[w + 1].pos - words[w].end < 4 ? w + 1 : w
}

// Common words the rules below would count wrong.
private let oddWords: [String: Int] = [
    "every": 2, "everyone": 3, "everything": 3, "everybody": 4, "everywhere": 3, "evening": 2, "evenings": 2, "anyone": 3, "something": 2, "sometimes": 2,
    "quiet": 2, "lion": 2, "lions": 2, "science": 2, "poem": 2, "poems": 2, "create": 2, "idea": 3, "area": 3, "being": 2, "people": 2, "maybe": 2,
    "different": 2, "favorite": 2, "family": 2, "memories": 3, "business": 2, "wednesday": 2, "diamond": 2, "diamonds": 2, "violet": 3, "violets": 3
]
private let vowelsRe = Rx("(?:[aeiou]|y(?![aeiou]))+")
private let innerERe = Rx("([aeiouy][^aeiouy]+)e(?=(?:ly|less|ful|ness|ment|times?|where|thing|body|how|day|land|side|one|self|selves)$)")
private let silentRe = Rx("[^aeiouy]e$")
private let spokenLeRe = Rx("[^aeiouylrw]le$")
private let silentEdRe = Rx("[^aeiouytd]ed$")
private let silentEsRe = Rx("(?:[^aeiouyszxcgh]|[^cs]h)es$")
private let twoSoundsRe = Rx("(?:ia(?!n?ge)|io(?!n|us)|[aeou]ing|eo(?=n?$)|ua(?=l|te))")

/// How many syllables a word has, as near as spelling tells. An estimate, for English. A dash or a dot on its own has none.
/// Closer than `syllables`, which times the words and has to go on matching the web app.
public func wordSyllables(_ word: String) -> Int {
    // an accent on a last e means it is sung
    let sungE = word.precomposedStringWithCanonicalMapping.lowercased().last { $0.isLetter }.map { "\u{E9}\u{E8}\u{EA}\u{EB}".contains($0) } ?? false
    let plain = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    // letters outside a to z: a character each for scripts that write a syllable at a time, else about one for three letters
    let others = plain.unicodeScalars.filter { !$0.isASCII && $0.properties.isAlphabetic }
    if !others.isEmpty {
        let whole = others.filter { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }.count
        return max(1, whole + (others.count - whole + 2) / 3)
    }
    return plain.split { !($0.isASCII && $0.isLetter) && $0 != "'" && $0 != "\u{2019}" }.reduce(0) { sum, piece in
        let w = String(piece.filter { $0.isLetter })
        return w.isEmpty ? sum : sum + spelled(w)
    } + (plain.contains { $0.isNumber } ? 1 : 0) + (sungE ? 1 : 0)
}

private func spelled(_ word: String) -> Int {
    if let n = oddWords[word] { return n }
    let w = innerERe.replaceAll(word) { $0.group(1) ?? "" }
    var n = vowelsRe.all(w).count + twoSoundsRe.all(w).count
    if silentRe.test(w) && !spokenLeRe.test(w) || silentEdRe.test(w) || silentEsRe.test(w) { n -= 1 }
    return max(1, n)
}

// MARK: Chords by syllable

/// A chord and the syllable of its line it falls on, counted from 0. Nil after the last word.
struct Beat: Equatable {
    var chord: String
    var at: Int?
}

/// Each word's first syllable, and how many the line has.
private func counted(_ words: [SungWord]) -> (starts: [Int], count: [Int], total: Int) {
    var starts: [Int] = [], count: [Int] = [], n = 0
    for w in words { let s = wordSyllables(w.text); starts.append(n); count.append(s); n += s }
    return (starts, count, n)
}

func beats(_ l: SungLine) -> [Beat] {
    let words = sungWords(l.text), c = counted(words)
    return l.chords.map { spot in
        guard let last = words.last, spot.pos < last.end, let w = wordUnder(spot.pos, words) else { return Beat(chord: spot.chord, at: nil) }
        // over a later letter of a long word it is a later syllable's
        let into = max(0, spot.pos - words[w].pos)
        return Beat(chord: spot.chord, at: c.starts[w] + min(c.count[w], into * c.count[w] / max(1, jsLen(words[w].text))))
    }
}

/// Puts a row of chords over other words: each over the start of the word nearest the same syllable, in order, no two in
/// one place. A chord with no word left goes after the last one. `apart` keeps each clear of the one before when they share a line of text.
func place(_ row: [Beat], over text: String, apart: Bool) -> [ChordSpot] {
    let words = sungWords(text), c = counted(words)
    let sung = words.indices.filter { c.count[$0] > 0 }
    var out: [ChordSpot] = []
    var next = 0 // the first place in `sung` still free
    var free = 0 // the first letter clear of the chord before
    var tail = false
    let sungLast = row.lastIndex { $0.at != nil } ?? -1
    for (k, b) in row.enumerated() {
        var spot: Int?
        if let at = b.at, !tail {
            if apart { while next < sung.count && words[sung[next]].pos < free { next += 1 } }
            // leave a word for each chord still to come, when there are enough
            let room = next..<(next < sung.count ? max(next + 1, sung.count - max(0, sungLast - k)) : next)
            spot = room.min { (abs(c.starts[sung[$0]] - at), $0) < (abs(c.starts[sung[$1]] - at), $1) }
        }
        if let s = spot {
            out.append(ChordSpot(pos: words[sung[s]].pos, chord: b.chord))
            next = s + 1
        } else {
            tail = true
            out.append(ChordSpot(pos: max(jsLen(jsTrimEnd(text)) + 1, free), chord: b.chord))
        }
        free = out[out.count - 1].pos + jsLen(b.chord) + 1
    }
    return out
}

/// Which chord is over which word, whatever letter it starts at.
private func overWords(_ chords: [ChordSpot], _ text: String) -> [Beat] {
    let words = sungWords(text)
    return chords.map { s in Beat(chord: s.chord, at: s.pos >= (words.last?.end ?? 0) ? nil : wordUnder(s.pos, words)) }
}

/// Whether a line still has the chords a pattern gave it.
private func keeps(_ l: SungLine, _ row: [Beat]) -> Bool {
    beats(l) == row || overWords(l.chords, l.text) == overWords(place(row, over: l.text, apart: !l.inline), l.text)
}

// MARK: Which parts are alike

/// How a part compares with the one the chords come from.
public struct PartFit: Equatable, Sendable {
    public let part: Int
    /// Lines more than the other has, or fewer when negative.
    public let more: Int
    /// About as many lines, about as long.
    public let alike: Bool
    public let hasChords: Bool
    /// Chosen without being asked for.
    public var on: Bool { alike && !hasChords }
}

private func lengths(_ p: SongPart) -> [Int] { p.lines.map { counted(sungWords($0.text)).total } }

public func partFit(_ part: SongPart, like source: SongPart) -> PartFit {
    let a = lengths(source), b = lengths(part)
    let pairs = zip(a.indices.map { $0 }, lineUp(b, with: a).enumerated().reduce(into: [Int?](repeating: nil, count: a.count)) { if let r = $1.element { $0[r] = $1.offset } })
    let off = pairs.compactMap { i, j in j.map { abs(a[i] - b[$0]) } }
    let apart = off.isEmpty ? Double.infinity : Double(off.reduce(0, +)) / Double(off.count)
    let usual = a.isEmpty ? 0 : Double(a.reduce(0, +)) / Double(a.count)
    let alike = abs(a.count - b.count) <= max(1, a.count / 4) && apart <= max(2, usual / 4)
    return PartFit(part: part.id, more: b.count - a.count, alike: alike, hasChords: part.hasChords)
}

/// Matches each line to one of the pattern's, in order, so that the lengths differ least. Lines left over get none, the later ones of equals.
private func lineUp(_ lines: [Int], with rows: [Int]) -> [Int?] {
    if lines.isEmpty || rows.isEmpty { return lines.map { _ in nil } }
    if lines.count == rows.count || lines.count * rows.count > 40_000 { return lines.indices.map { $0 < rows.count ? $0 : nil } }
    let flip = lines.count < rows.count
    let short = flip ? lines : rows, long = flip ? rows : lines
    var cost = [[Int]](repeating: [Int](repeating: .max / 2, count: long.count + 1), count: short.count + 1)
    cost[0] = [Int](repeating: 0, count: long.count + 1)
    for i in 1...short.count { for j in i...long.count { cost[i][j] = min(cost[i][j - 1], cost[i - 1][j - 1] + abs(short[i - 1] - long[j - 1])) } }
    var out = [Int?](repeating: nil, count: lines.count)
    var i = short.count, j = long.count
    while i > 0 {
        if cost[i][j] == cost[i][j - 1] { j -= 1; continue }
        if flip { out[i - 1] = j - 1 } else { out[j - 1] = i - 1 }
        i -= 1; j -= 1
    }
    return out
}

// MARK: The record

struct PatternRecord: Equatable {
    struct Member: Equatable { var part: Int; var words: String; var take: [Int]; var hand: Set<Int> }
    struct Group: Equatable { var rows: [[Beat]]; var parts: [Member] }
    var groups: [Group] = []

    /// Reads the field, leaving out anything that doesn't fit the song as it is now.
    init(_ json: Json?, _ parts: [SongPart]) {
        var used = Set<Int>()
        let prints = parts.map { fingerprint($0) }
        for g in json?.arrayValue ?? [] {
            var ok = true
            let rows: [[Beat]] = (g["rows"]?.arrayValue ?? []).map { r in
                (r.arrayValue ?? []).compactMap { b in
                    guard let c = b[0]?.stringValue, !c.isEmpty, !c.contains(where: { $0.isWhitespace }) else { ok = false; return nil }
                    if b[1] == .null { return Beat(chord: c, at: nil) }
                    guard let n = b[1]?.intValue, n >= 0 else { ok = false; return nil }
                    return Beat(chord: c, at: n)
                }
            }
            var members: [Member] = []
            for p in g["parts"]?.arrayValue ?? [] {
                guard let i = p["i"]?.intValue, let w = p["w"]?.stringValue else { continue }
                // where it was, or else the nearest with the same words
                guard let at = parts.indices.filter({ prints[$0] == w && !used.contains($0) }).min(by: { (abs($0 - i), $0) < (abs($1 - i), $1) }) else { continue }
                let take = (p["take"]?.arrayValue ?? []).map { $0.intValue ?? -1 }
                guard take.count == parts[at].lines.count, take.allSatisfy({ $0 >= -1 && $0 < rows.count }) else { continue }
                used.insert(at)
                members.append(Member(part: at, words: w, take: take, hand: Set((p["hand"]?.arrayValue ?? []).compactMap { $0.intValue }.filter { take.indices.contains($0) })))
            }
            if ok && !members.isEmpty { groups.append(Group(rows: rows, parts: members)) }
        }
        tidy()
    }

    /// A pattern whose rows are each used by one line isn't shared any more.
    mutating func tidy() {
        groups.removeAll { g in
            var seen = Set<Int>()
            return !g.parts.contains { $0.take.contains { $0 >= 0 && !g.rows[$0].isEmpty && !seen.insert($0).inserted } }
        }
    }

    var json: Json? {
        if groups.isEmpty { return nil }
        return .array(groups.map { g in
            .object([
                "rows": .array(g.rows.map { .array($0.map { .array([.string($0.chord), $0.at.map { .num($0) } ?? .null]) }) }),
                "parts": .array(g.parts.sorted { $0.part < $1.part }.map { m in
                    var o: [String: Json] = ["i": .num(m.part), "w": .string(m.words), "take": .array(m.take.map { .num($0) })]
                    if !m.hand.isEmpty { o["hand"] = .array(m.hand.sorted().map { .num($0) }) }
                    return .object(o)
                })
            ])
        })
    }

    func find(_ part: Int) -> (group: Int, member: Int)? {
        for (g, x) in groups.enumerated() { if let m = x.parts.firstIndex(where: { $0.part == part }) { return (g, m) } }
        return nil
    }
}

/// A short mark that changes when a part's words do.
func fingerprint(_ p: SongPart) -> String {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in p.lines.map({ sungWords($0.text).map { $0.text }.joined(separator: " ") }).joined(separator: "\n").utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
    return String(h, radix: 16)
}

// MARK: Filling

public enum FillWay: Equatable, Sendable {
    /// Each line takes the chords of its matching line.
    case lineByLine
    /// Every line takes the chords of this one, counted from 0 in its part. Naming that part as a target fills its empty lines too.
    case sameEveryLine(Int)
}

/// One line of one part, whatever its number in the body.
public struct LineSpot: Hashable, Sendable {
    public let part: Int, line: Int
    public init(part: Int, line: Int) { self.part = part; self.line = line }
}

public struct Filled: Equatable, Sendable {
    public let body: String
    /// The song's `pattern` field. Nil when no parts share one.
    public let pattern: Json?
    /// Lines that got new chords.
    public let fresh: Set<LineSpot>
    /// Lines of the filled parts that still have none.
    public let empty: Set<LineSpot>
}

/// Copies one part's chords to others. The words never change, and lines the player changed by hand in a shared pattern keep their chords.
/// `slid` holds lines the player has moved since, which are then their own.
public func fillRest(_ body: String, pattern: Json?, from source: Int, _ way: FillWay, to targets: Set<Int>, slid: [LineSpot: [ChordSpot]] = [:]) -> Filled {
    let parts = songParts(body)
    let nothing = Filled(body: body, pattern: pattern, fresh: [], empty: [])
    guard parts.indices.contains(source) else { return nothing }
    let from = parts[source]
    var rows: [[Beat]]
    switch way {
    case .lineByLine: rows = from.lines.map { beats($0) }
    case .sameEveryLine(let n):
        guard from.lines.indices.contains(n) else { return nothing }
        rows = [beats(from.lines[n])]
    }
    guard rows.contains(where: { !$0.isEmpty }) else { return nothing }
    let template = from.lines.first { !$0.chords.isEmpty }
    let was = PatternRecord(pattern, parts)

    var members: [PatternRecord.Member] = []
    var want: [Int: (chords: [ChordSpot], inline: Bool)] = [:]
    var fresh = Set<LineSpot>()
    for id in ([source] + targets.sorted().filter { $0 != source }) where parts.indices.contains(id) {
        let p = parts[id]
        var take: [Int]
        switch way {
        case .lineByLine: take = id == source ? Array(p.lines.indices) : lineUp(lengths(p), with: lengths(from)).map { $0 ?? -1 }
        // the part it comes from fills up too when asked, but its own chords stay
        case .sameEveryLine(let n): take = p.lines.indices.map { id == source && $0 != n && (!targets.contains(source) || !p.lines[$0].chords.isEmpty) ? -1 : 0 }
        }
        var hand = Set<Int>()
        if id != source, let at = was.find(id) { hand = was.groups[at.group].parts[at.member].hand.filter { !p.lines[$0].chords.isEmpty } }
        for (k, l) in p.lines.enumerated() {
            let spot = LineSpot(part: id, line: k)
            let isSource = id == source && (way == .lineByLine || way == .sameEveryLine(k))
            if isSource || take[k] < 0 || rows[take[k]].isEmpty || hand.contains(k) { continue }
            let inline = l.chords.isEmpty ? template?.inline == true : l.inline
            var chords = place(rows[take[k]], over: l.text, apart: !inline)
            if let own = slid[spot] { chords = own; hand.insert(k) }
            want[l.line] = (chords, inline)
            fresh.insert(spot)
        }
        members.append(.init(part: id, words: fingerprint(p), take: take, hand: hand))
    }

    let set = setChords(body, want)
    let after = songParts(set.body)
    var empty = Set<LineSpot>()
    for m in members where m.part != source || way != .lineByLine && targets.contains(source) {
        for (k, l) in after[m.part].lines.enumerated() where l.chords.isEmpty { empty.insert(LineSpot(part: m.part, line: k)) }
    }
    // a line that couldn't be written takes nothing
    for i in members.indices { for (k, l) in parts[members[i].part].lines.enumerated() where set.refused.contains(l.line) { members[i].take[k] = -1; members[i].hand.remove(k); fresh.remove(LineSpot(part: members[i].part, line: k)) } }

    // parts that already share these very chords go on sharing them
    var record = was
    let moving = Set(members.map { $0.part })
    if let at = was.find(source), was.groups[at.group].rows == rows, was.groups[at.group].parts[at.member].take == members[0].take, was.groups[at.group].parts[at.member].hand.isEmpty {
        for i in record.groups.indices { record.groups[i].parts.removeAll { moving.contains($0.part) } }
        record.groups[at.group].parts += members
    } else {
        for i in record.groups.indices { record.groups[i].parts.removeAll { moving.contains($0.part) } }
        record.groups.append(.init(rows: rows, parts: members))
    }
    record.tidy()
    return Filled(body: set.body, pattern: record.json, fresh: fresh, empty: empty)
}

/// Writes whole lines of chords at once. A line whose words would read differently afterward is refused and left as it was.
func setChords(_ body: String, _ want: [Int: (chords: [ChordSpot], inline: Bool)]) -> (body: String, refused: Set<Int>) {
    var refused = Set<Int>()
    let model = chordModel(body)
    let before = sung(model)
    while true {
        var lines = jsSplit(normalizeNewlines(body), "\n")
        for case .lyric(let i, let chordLine, _, let text, _) in model.reversed() {
            guard let w = want[i], !refused.contains(i) else { continue }
            writeChords(&lines, line: i, chordLine: chordLine, inline: w.inline, text: text, chords: w.chords)
        }
        let out = lines.joined(separator: "\n")
        let after = sung(chordModel(out))
        var bad = Set<Int>()
        if after.count != before.count { bad = Set(want.keys) } else {
            for (a, b) in zip(before, after) {
                let right = want[a.line].flatMap { refused.contains(a.line) ? nil : $0.chords } ?? a.chords
                if a.words != b.words || right != b.chords { bad.formUnion(want[a.line] != nil && !refused.contains(a.line) ? [a.line] : Array(want.keys)) }
            }
        }
        if bad.isEmpty { return (out, refused) }
        refused.formUnion(bad)
        if refused.count >= want.count { return (body, Set(want.keys)) }
    }
}

private func sung(_ model: [ModelLine]) -> [(line: Int, words: [SungWord], chords: [ChordSpot])] {
    model.compactMap { if case .lyric(let i, _, _, let t, let c) = $0 { return (i, sungWords(t), c) }; return nil }
}

// MARK: Moving a chord later

/// The other parts a moved chord could move in too.
public struct Spread: Equatable, Sendable {
    /// The names of the other parts, in song order. Empty when only other lines of the same part share the pattern.
    public let parts: [String]
    /// The song with the move made everywhere it applies.
    public let body: String
    public let pattern: Json?
}

/// What moving a chord on one line means for the lines that share its pattern. `after` is the body with the move made on `line` only.
/// Nil when no other line follows it. Lines changed by hand are left as they are.
public func spreadMove(before: String, after: String, line: Int, pattern: Json?) -> Spread? {
    let old = songParts(before), new = songParts(after)
    var record = PatternRecord(pattern, old)
    guard old.count == new.count, let spot = lineSpot(old, line), let at = record.find(spot.part) else { return nil }
    let me = record.groups[at.group].parts[at.member]
    let r = me.take[spot.line]
    guard r >= 0, !me.hand.contains(spot.line), new[spot.part].lines.indices.contains(spot.line) else { return nil }
    let was = record.groups[at.group].rows[r]
    guard !was.isEmpty, keeps(old[spot.part].lines[spot.line], was) else { return nil }
    let row = beats(new[spot.part].lines[spot.line])
    var want: [Int: (chords: [ChordSpot], inline: Bool)] = [:]
    var touched = Set<Int>()
    for (m, x) in record.groups[at.group].parts.enumerated() {
        for (k, l) in old[x.part].lines.enumerated() where x.take[k] == r && !x.hand.contains(k) && LineSpot(part: x.part, line: k) != spot {
            if keeps(l, was) {
                want[l.line] = (place(row, over: l.text, apart: !l.inline), l.inline)
                touched.insert(x.part)
            } else {
                // changed somewhere else, such as in Edit song
                record.groups[at.group].parts[m].hand.insert(k)
            }
        }
    }
    if want.isEmpty { return nil }
    let set = setChords(after, want)
    if set.refused.count == want.count { return nil }
    for (m, x) in record.groups[at.group].parts.enumerated() { for (k, l) in old[x.part].lines.enumerated() where set.refused.contains(l.line) { record.groups[at.group].parts[m].hand.insert(k) } }
    record.groups[at.group].rows[r] = row
    return Spread(parts: old.filter { touched.contains($0.id) && $0.id != spot.part }.map { $0.name }, body: set.body, pattern: record.json)
}

/// The song's `pattern` field once a line is the player's own.
public func keepJustHere(_ body: String, line: Int, pattern: Json?) -> Json? {
    let parts = songParts(body)
    var record = PatternRecord(pattern, parts)
    if let spot = lineSpot(parts, line), let at = record.find(spot.part), record.groups[at.group].parts[at.member].take[spot.line] >= 0 {
        record.groups[at.group].parts[at.member].hand.insert(spot.line)
    }
    return record.json
}

private func lineSpot(_ parts: [SongPart], _ line: Int) -> LineSpot? {
    for p in parts { if let k = p.lines.firstIndex(where: { $0.line == line }) { return LineSpot(part: p.id, line: k) } }
    return nil
}
