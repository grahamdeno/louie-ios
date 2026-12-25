import Foundation

// The song page: what is on each row, how long each chord lasts, and which line and chord the reading line is on.
// Ported from the web app's app.js, stage.js, timeline.js and core/recording.js (Louie 5.22.5).

/// The reading line, as a share of the screen's height.
public let readAt = 0.4

// MARK: What the sheet holds

/// A chord on the sheet: its row, the word it sits on, and how much of its row's time it takes.
public struct SheetChord: Equatable {
    /// The chord's plain name, as drawn on a diagram.
    public let name: String
    /// The row (index in the sheet's blocks).
    public let row: Int
    /// The word in that row, not counting spaces.
    public let word: Int
    /// The chord's share of the row, 0 to 1. A row's shares add up to 1.
    public let share: Double
}

/// The plain chord name on a label such as "(Am)" or "G x2", or nil when it isn't a chord we can draw.
public func chordOnLabel(_ label: String) -> String? {
    guard let first = jsWords(label).first else { return nil }
    var name = first
    if jsStartsWith(name, "(") { name = jsSlice(name, 1) }
    if jsEndsWith(name, ")") { name = jsSlice(name, 0, -1) }
    return chordShape(name) == nil ? nil : name
}

/// The words of a row that carry text or chords, in order, without the spaces.
func rowWords(_ block: Block) -> [[WordPart]] {
    guard case .pair(let items) = block else { return [] }
    return items.compactMap { item in
        switch item {
        case .space: return nil
        case .lead(let parts), .word(let parts): return parts
        }
    }
}

/// Every chord on the sheet, top to bottom. A chord over more letters lasts longer, down to 8% of its row's text.
public func chordsOnSheet(_ blocks: [Block]) -> [SheetChord] {
    var out: [SheetChord] = []
    for (row, block) in blocks.enumerated() {
        var found: [(name: String, word: Int, letters: Double)] = []
        switch block {
        case .chords(let items):
            found = items.compactMap { x in chordOnLabel(x).map { ($0, -1, 0) } }
        case .pair(let items):
            var word = -1
            func add(_ n: Double) { if !found.isEmpty { found[found.count - 1].letters += n } else { before += n } }
            var before = 0.0
            for item in items {
                switch item {
                case .space: add(1)
                case .lead(let parts), .word(let parts):
                    word += 1
                    for p in parts {
                        if !p.chord.isEmpty, let name = chordOnLabel(p.chord) {
                            found.append((name, word, 0))
                            if found.count == 1 { found[0].letters = before }
                        }
                        add(Double(jsLen(joinWS(p.text))))
                    }
                }
            }
        default: break
        }
        if found.isEmpty { continue }
        let total = found.reduce(0) { $0 + $1.letters }
        let sizes = found.map { total > 0 ? max($0.letters, total * 0.08) : 1 }
        let sum = sizes.reduce(0, +)
        for (k, c) in found.enumerated() { out.append(SheetChord(name: c.name, row: row, word: c.word, share: sizes[k] / sum)) }
    }
    return out
}

private let noteRe = Rx(#"^(capo \d+|strum: [dux\- ]+)( · (capo \d+|strum: [dux\- ]+))?$"#, ignoreCase: true)

/// Whether a row is played. Section names, gaps and header notes such as "Capo 2" are only read.
public func isPlayedRow(_ block: Block) -> Bool {
    switch block {
    case .blank, .section: return false
    case .lyric(let t): return !noteRe.test(jsTrim(t))
    default: return true
    }
}

// MARK: When the words come

/// Rough syllables in a word: groups of vowels, with a silent final e dropped.
public func syllables(_ word: String) -> Int {
    var letters = word.lowercased().utf16.filter { $0 >= 97 && $0 <= 122 }
    if letters.isEmpty { return 0 }
    if letters.last == 101 { letters.removeLast() }
    let vowels: Set<UInt16> = [97, 101, 105, 111, 117, 121]
    var n = 0
    var inside = false
    for u in letters {
        let v = vowels.contains(u)
        if v && !inside { n += 1 }
        inside = v
    }
    return max(1, n)
}

/// When each word of a line starts: the lyrics' own word times, or the line's time shared out by syllables.
public func wordTimes(_ words: [String], _ start: Double, _ end: Double, bpm: Double = 0, given: [Double]? = nil) -> [Double] {
    let n = words.count
    if n == 0 { return [] }
    var t: [Double]
    if let g = given, g.count >= 2 {
        t = words.indices.map { k in g[min(g.count - 1, safeInt(jsRound(Double(k * (g.count - 1)) / Double(max(1, n - 1)))))] }
    } else {
        let syl = words.map { Double(max(1, syllables($0))) }
        let all = syl.reduce(0, +)
        let span = max(0.5, (end - start) * 0.85)
        var acc = 0.0
        t = syl.map { x in
            let at = start + acc / all * span
            acc += x
            return at
        }
    }
    if bpm > 0 {
        let spb = 60 / bpm
        t = t.map { jsRound((start + jsRound(($0 - start) / spb) * spb) * 100) / 100 }
    }
    return t
}

/// The times of a line's words and gaps alike. An empty text is a chord played in a gap: before the singing,
/// between two words, or after the last one.
public func spotTimes(_ words: [String], _ start: Double, _ end: Double, bpm: Double = 0, given: [Double]? = nil, bar: Double = 0) -> [Double] {
    let real = words.indices.filter { !words[$0].isEmpty }
    if real.isEmpty { return words.indices.map { start + (end - start) * Double($0) / Double(max(1, words.count)) } }
    var out = [Double?](repeating: nil, count: words.count)
    for (j, t) in wordTimes(real.map { words[$0] }, start, end, bpm: bpm, given: given).enumerated() { out[real[j]] = t }
    let lead = bar > 0 ? bar : bpm > 0 ? 240 / bpm : 2
    var k = 0
    while k < words.count {
        if out[k] != nil { k += 1; continue }
        var z = k
        while z < words.count && out[z] == nil { z += 1 }
        let r = Double(z - k)
        let p = k > 0 ? out[k - 1] : nil
        let q = z < words.count ? out[z] : nil
        for i in 0..<(z - k) {
            let d = Double(i)
            if let p = p, let q = q { out[k + i] = p + (q - p) * (d + 1) / (r + 1) }
            else if let q = q { out[k + i] = q - lead * (r - d) / r }
            else if let p = p { out[k + i] = p + (max(end, p) - p) * (d + 1) / (r + 1) }
        }
        k = z
    }
    return out.map { $0 ?? start }
}

/// The time of a sheet row in the recording, from its synced lyrics.
public struct TimedRow: Equatable {
    public let row: Int
    public let seconds: Double
    public let words: [Double]?
    public init(row: Int, seconds: Double, words: [Double]? = nil) { self.row = row; self.seconds = seconds; self.words = words }
}

/// When each chord comes in the recording. Nil for a chord outside the timed part; an empty list when nothing is timed.
public func chordTimes(_ chords: [SheetChord], _ blocks: [Block], _ timed: [TimedRow], bpm: Double = 0, beats: Int = 4) -> [Double?] {
    if timed.isEmpty || chords.isEmpty { return [] }
    var perRow: [Int: [Double]] = [:]
    var times: [Double?] = chords.map { c in
        guard c.word >= 0, blocks.indices.contains(c.row), let at = timed.last(where: { $0.row == c.row }) else { return nil }
        if perRow[c.row] == nil {
            let words = rowWords(blocks[c.row]).map { parts in jsTrim(parts.map { $0.text }.joined()) }
            let next = timed.first { $0.row > c.row }?.seconds ?? at.seconds + 8
            perRow[c.row] = spotTimes(words, at.seconds, min(next, at.seconds + 12), bpm: bpm, given: at.words,
                                      bar: bpm > 0 ? Double(beats) * 60 / bpm : 0)
        }
        guard let row = perRow[c.row], row.indices.contains(c.word) else { return nil }
        return row[c.word]
    }
    let known = times.indices.filter { times[$0] != nil }
    if known.isEmpty { return [] }
    for n in 1..<max(1, known.count) {
        let p = known[n - 1]
        let q = known[n]
        guard q > p + 1, let a = times[p], let b = times[q] else { continue }
        for i in (p + 1)..<q { times[i] = a + (b - a) * Double(i - p) / Double(q - p) }
    }
    // a chord ahead of the singing never comes before the chord played before it
    for i in 1..<max(1, times.count) {
        guard let now = times[i], let was = times[i - 1], now <= was else { continue }
        let later = times[(i + 1)...].compactMap { $0 }.first { $0 > was }
        times[i] = later.map { (was + $0) / 2 } ?? was + 0.05
    }
    return times
}

// MARK: Where things sit

/// Where everything on the page sits, in points. The app measures it; the movement rules only read it.
public struct PageLayout: Equatable {
    public struct Row: Equatable {
        /// From the top of the sheet.
        public var y: Double
        public var height: Double
        public var played: Bool
        public var section: String?
        public init(y: Double, height: Double, played: Bool, section: String? = nil) {
            self.y = y; self.height = height; self.played = played; self.section = section
        }
    }

    public struct Chord: Equatable {
        public var name: String
        public var row: Int
        /// The place down the sheet where the chord comes: its row's top, moved on by how far along the row it is.
        public var at: Double
        public init(name: String, row: Int, at: Double) { self.name = name; self.row = row; self.at = at }
    }

    public var screen: Double
    /// The sheet's top on the page when the page is not scrolled.
    public var sheetTop: Double
    public var rows: [Row]
    public var chords: [Chord]
    /// The furthest the page scrolls. The app leaves room below the sheet for its last line to reach the reading line.
    public var limit: Double

    public init(screen: Double, sheetTop: Double, rows: [Row], chords: [Chord], limit: Double = .infinity) {
        self.screen = screen; self.sheetTop = sheetTop; self.rows = rows; self.chords = chords; self.limit = limit
    }

    /// The distance from the first row to the last: what the song's length is spread over.
    public var range: Double {
        guard let a = rows.first, let b = rows.last, rows.count > 1 else { return 0 }
        return max(0, b.y - a.y)
    }

    /// Where the reading line sits, as a share of the screen. A page with something above its words sets it lower.
    public var readShare = readAt
    var line: Double { screen * readShare }

    /// The scroll that puts a row's top on the reading line.
    public func scroll(toRow i: Int) -> Double {
        rows.indices.contains(i) ? max(0, sheetTop + rows[i].y - line) : 0
    }

    /// The scroll where the last played row reaches the reading line, or nil with nothing to play.
    public var endScroll: Double? {
        rows.lastIndex { $0.played }.map { jsRound(scroll(toRow: $0)) }
    }

    func top(_ i: Int, _ y: Double) -> Double { sheetTop + rows[i].y - y }
    func bottom(_ i: Int, _ y: Double) -> Double { top(i, y) + rows[i].height }
}

/// Moves each chord down by how far along its row it sits. `along` is each chord's left edge, 0 to 1 across the row.
public func chordPlaces(rows: [PageLayout.Row], chords: [SheetChord], along: [Double]) -> [PageLayout.Chord] {
    let ys = Set(chords.compactMap { rows.indices.contains($0.row) ? rows[$0.row].y : nil }).sorted()
    let lastY = max(0, rows.map { $0.y }.max() ?? 0)
    return chords.enumerated().map { i, c in
        let y = rows.indices.contains(c.row) ? rows[c.row].y : 0
        let next = ys.first { $0 > y + 2 } ?? max(y + 40, lastY)
        let x = max(0, min(0.95, along.indices.contains(i) ? along[i] : 0))
        return PageLayout.Chord(name: c.name, row: c.row, at: y + x * (next - y))
    }
}

/// Where the song is: the row and chord being played, and how far along.
public struct SongPlace: Equatable {
    public var row: Int
    /// The first of the chord's run: the same chord written twice in a row is one chord.
    public var chord: Int
    /// The next different chord, or -1.
    public var next: Int
    /// How far through the chord, 0 to 1.
    public var chordShare: Double
    public var songShare: Double
    public var section: String?
}

/// Works out the place from the page's scroll. It remembers where the present chord began, so ask it in order.
public struct PlaceFinder {
    private var from = -1
    private var began = 0.0

    public init() {}

    /// - Parameters:
    ///   - clock: the recording's second, when a recording plays.
    ///   - times: when each chord comes in the recording (`chordTimes`).
    ///   - end: the song's length, for the last chord's share.
    public mutating func place(_ page: PageLayout, scrollY: Double, clock: Double? = nil, times: [Double?] = [], end: Double? = nil) -> SongPlace? {
        guard let last = page.rows.last else { return nil }
        let line = page.line
        let top = page.sheetTop - scrollY
        var row = page.rows.lastIndex { top + $0.y <= line } ?? 0
        while row < page.rows.count - 1 && !page.rows[row].played { row += 1 }
        var out = SongPlace(row: row, chord: -1, next: -1, chordShare: 0, songShare: 0, section: nil)
        let seq = page.chords
        if !seq.isEmpty {
            let byPage = seq.lastIndex { top + $0.at <= line } ?? 0
            var i = byPage
            var useTimes = false
            if let clock = clock, times.count == seq.count {
                i = times.lastIndex { ($0 ?? .infinity) <= clock } ?? 0
                // when the recording's times and the page land on different rows, the page wins
                useTimes = seq[i].row == seq[byPage].row
                if !useTimes { i = byPage }
            }
            let next = ((i + 1)..<max(i + 1, seq.count)).first { seq[$0].name != seq[i].name } ?? -1
            var start = i
            while start > 0 && seq[start - 1].name == seq[start].name { start -= 1 }
            if page.rows.indices.contains(seq[start].row) { out.row = seq[start].row }
            let endI = next >= 0 ? next : seq.count
            if useTimes, let clock = clock {
                let t0 = times[start]
                let t1 = endI < times.count ? times[endI] : end ?? t0.map { $0 + 4 }
                if let a = t0, let b = t1, b > a { out.chordShare = max(0, min(1, (clock - a) / (b - a))) }
            } else {
                let now = line - top
                if start != from { from = start; began = min(seq[start].at, now) }
                let y1 = endI < seq.count ? seq[endI].at : (seq.last?.at ?? began) + 48
                if y1 > began { out.chordShare = max(0, min(1, (now - began) / (y1 - began))) }
            }
            out.chord = start
            out.next = next
        }
        out.section = page.rows[...out.row].last { $0.section != nil }?.section
        out.songShare = max(0, min(1, (line - top) / max(1, last.y)))
        return out
    }

    /// The song's page changed: forget where the present chord began.
    public mutating func forget() { from = -1 }
}
