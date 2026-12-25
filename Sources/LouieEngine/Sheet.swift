import Foundation

// Turning a song sheet into lines: the wrapping layout the song page draws, and the editor's line model.
// Ported from the web app's core/chords.js and core.js (Louie 5.22.5).

/// Chords over the indent before the first word (two spaces or more) stand on their own ahead of the words.
public let leadGap = 2
/// Chords over a wide space between words (four or more) stand alone over it.
public let wideGap = 4

private let nbsp = "\u{A0}"
private let bracketRe = Rx(#"\[([^\]]+)\]"#)

/// One piece of a word: the chord over it (empty for none) and its text.
public struct WordPart: Equatable {
    public var chord: String
    public var text: String
    /// Whether the chord may hang past its syllable. Nil for a chord that stands alone.
    public var free: Bool?
}

public enum WordItem: Equatable {
    case space
    case lead([WordPart])
    case word([WordPart])
}

public enum Block: Equatable {
    case blank
    case section(String)
    case tab([String])
    case pair([WordItem])
    case chords([String])
    case lyric(String)
}

/// Chords by the text position they sit over, remembering the order they were added in.
struct ChordsAt {
    var keys: [Int] = []
    var map: [Int: String] = [:]

    mutating func set(_ k: Int, _ v: String) {
        if map[k] == nil { keys.append(k) }
        map[k] = v
    }

    func has(_ k: Int) -> Bool { map[k] != nil }
    subscript(k: Int) -> String? { map[k] }
    var values: [String] { keys.map { map[$0] ?? "" } }
}

private func standAlone(_ chord: String) -> WordItem {
    .word([WordPart(chord: chord, text: nbsp, free: nil)])
}

/// Splits a lyric into words and attaches each chord to the letter it sits over. A word is never split,
/// so a line can only wrap between words.
func buildWords(_ lyric: String, _ chordsAt: ChordsAt) -> [WordItem] {
    let positions = chordsAt.keys.sorted()
    let last = positions.last ?? -1
    var text = lyric
    if jsLen(text) <= last { text += String(repeating: " ", count: last + 1 - jsLen(text)) }
    let u = Array(text.utf16)
    var items: [WordItem] = []
    var pending = ""
    var pendingPos = -1

    func free(_ pos: Int, _ chord: String, _ from: Int) -> Bool {
        if let next = positions.first(where: { $0 > pos }) { return next - from > jsLen(chord) + 1 }
        return true
    }

    var i = 0
    while i < u.count {
        let s = i
        let space = isJSSpace(u[i])
        while i < u.count && isJSSpace(u[i]) == space { i += 1 }
        let e = i
        let inside = positions.filter { $0 >= s && $0 < e }
        if space {
            if s == 0 && !inside.isEmpty && e - s >= leadGap && e < u.count {
                for p in inside {
                    items.append(.lead([WordPart(chord: chordsAt[p] ?? "", text: nbsp, free: nil)]))
                    items.append(.space)
                }
                continue
            }
            if s > 0 && !inside.isEmpty && e - s >= wideGap && e < u.count {
                if !pending.isEmpty { items.append(standAlone(pending)); pending = "" }
                items.append(.space)
                for p in inside {
                    items.append(standAlone(chordsAt[p] ?? ""))
                    items.append(.space)
                }
                continue
            }
            if !pending.isEmpty { items.append(standAlone(pending)) }
            for p in inside.dropLast() {
                items.append(standAlone(chordsAt[p] ?? ""))
                items.append(.space)
            }
            if let lastInside = inside.last {
                pending = chordsAt[lastInside] ?? ""
                pendingPos = lastInside
            } else {
                pending = ""
                pendingPos = -1
            }
            items.append(.space)
            continue
        }
        let cuts = [s] + inside.filter { $0 > s } + [e]
        var parts: [WordPart] = []
        for k in 0..<(cuts.count - 1) {
            let chord = chordsAt[cuts[k]] ?? ""
            let piece = fromUnits(u[cuts[k]..<cuts[k + 1]])
            parts.append(WordPart(chord: chord, text: piece, free: !chord.isEmpty && free(cuts[k], chord, cuts[k])))
        }
        if !pending.isEmpty {
            if !parts[0].chord.isEmpty {
                items.append(standAlone(pending))
                items.append(.space)
            } else {
                parts[0].chord = pending
                parts[0].free = free(pendingPos, pending, s)
            }
            pending = ""
        }
        items.append(.word(parts))
    }
    if !pending.isEmpty { items.append(standAlone(pending)) }
    var out: [WordItem] = []
    for (k, it) in items.enumerated() {
        if it == .space && (k == 0 || items[k - 1] == .space) { continue }
        out.append(it)
    }
    return out
}

private func isInlineSet(_ line: String) -> [RxMatch]? {
    let ms = bracketRe.all(line)
    if !ms.isEmpty && ms.allSatisfy({ isChord($0.group(1) ?? "") }) { return ms }
    return nil
}

private let chordLineTokenRe = Rx(#"(?<=^|\s)\([^()]*\)|\S+"#)

/// The display blocks for the song view, built to wrap.
public func parseBlocks(_ text: String, _ steps: Int = 0, _ flats: Bool = false) -> [Block] {
    let prepared = normalizeNewlines(text).replacingOccurrences(of: "\t", with: "    ")
    let lines = jsSplit(prepared, "\n").map { jsTrimEnd($0) }
    var out: [Block] = []
    var i = 0
    while i < lines.count {
        let line = lines[i]
        if jsTrim(line).isEmpty { out.append(.blank); i += 1; continue }

        if isTabLine(line) && isTabLine(i + 1 < lines.count ? lines[i + 1] : "") {
            var sys: [String] = []
            while i < lines.count && isTabLine(lines[i]) { sys.append(lines[i]); i += 1 }
            out.append(.tab(sys))
            continue
        }

        if let sec = sectionRe.first(line), !(sec.group(1) != nil && isChord(sec.group(1) ?? "")) {
            out.append(.section(secName(sec)))
            i += 1
            continue
        }

        if let inline = isInlineSet(line) {
            var chordsAt = ChordsAt()
            var lyric = ""
            var idx = 0
            for x in inline {
                lyric += jsSlice(line, idx, x.index)
                let label = transposeChord(x.group(1) ?? "", steps, flats)
                let at = jsLen(lyric)
                if let existing = chordsAt[at] { chordsAt.set(at, existing + " " + label) } else { chordsAt.set(at, label) }
                idx = x.end
            }
            lyric += jsSlice(line, idx)
            if !jsTrim(lyric).isEmpty { out.append(.pair(buildWords(lyric, chordsAt))) } else { out.append(.chords(chordsAt.values)) }
            i += 1
            continue
        }

        if isChordLine(line) {
            var chordsAt = ChordsAt()
            for m in chordLineTokenRe.all(line) {
                let tok = m.whole
                if let dash = dashChords(tok) {
                    var at = m.index
                    for c in dash {
                        chordsAt.set(at, transposeChord(c, steps, flats))
                        at += jsLen(c) + 1
                    }
                } else {
                    chordsAt.set(m.index, xposeToken(tok, steps, flats))
                }
            }
            let next: String? = i + 1 < lines.count ? lines[i + 1] : nil
            var nextIsLyric = false
            if let n = next, !jsTrim(n).isEmpty, !isChordLine(n), !sectionRe.test(n), !isTabLine(n) {
                nextIsLyric = !(bracketRe.test(n) && bracketRe.all(n).allSatisfy { isChord($0.group(1) ?? "") })
            }
            if nextIsLyric, let n = next {
                out.append(.pair(buildWords(n, chordsAt)))
                i += 2
            } else {
                out.append(.chords(chordsAt.values))
                i += 1
            }
            continue
        }

        out.append(.lyric(line))
        i += 1
    }
    // Collapse repeated blanks.
    var collapsed: [Block] = []
    for (k, b) in out.enumerated() {
        if b == .blank && (k == 0 || out[k - 1] == .blank) { continue }
        collapsed.append(b)
    }
    return collapsed
}

// MARK: The editor's line model

public struct ChordSpot: Equatable, Sendable {
    public var pos: Int
    public var chord: String
}

public enum ModelLine: Equatable {
    case blank(i: Int)
    case tab(i: Int, text: String)
    case section(i: Int, text: String)
    case chords(i: Int, text: String)
    /// A lyric with its chords. `chordLine` is -1 when the chords are inline.
    case lyric(i: Int, chordLine: Int, inline: Bool, text: String, chords: [ChordSpot])
}

/// The sheet as editable lines: each lyric line knows where its chords sit (UTF-16 positions in the lyric).
public func chordModel(_ body: String) -> [ModelLine] {
    let lines = jsSplit(normalizeNewlines(body), "\n")
    var out: [ModelLine] = []
    var i = 0
    while i < lines.count {
        let line = lines[i]
        if jsTrim(line).isEmpty { out.append(.blank(i: i)); i += 1; continue }
        if isTabLine(line) { out.append(.tab(i: i, text: line)); i += 1; continue }
        if let sec = sectionRe.first(line), !(sec.group(1) != nil && isChord(sec.group(1) ?? "")) {
            out.append(.section(i: i, text: secName(sec)))
            i += 1
            continue
        }
        if let inline = isInlineSet(line) {
            var chords: [ChordSpot] = []
            var text = ""
            var idx = 0
            for x in inline {
                text += jsSlice(line, idx, x.index)
                chords.append(ChordSpot(pos: jsLen(text), chord: x.group(1) ?? ""))
                idx = x.end
            }
            text += jsSlice(line, idx)
            if !jsTrim(text).isEmpty {
                out.append(.lyric(i: i, chordLine: -1, inline: true, text: text, chords: chords))
            } else {
                out.append(.chords(i: i, text: line))
            }
            i += 1
            continue
        }
        if isChordLine(line) {
            let next: String? = i + 1 < lines.count ? lines[i + 1] : nil
            if let n = next, !jsTrim(n).isEmpty, !isChordLine(n), !sectionRe.test(n), !isTabLine(n), isInlineSet(n) == nil {
                let chords = Rx(#"\S+"#).all(line).map { ChordSpot(pos: $0.index, chord: $0.whole) }
                out.append(.lyric(i: i + 1, chordLine: i, inline: false, text: n, chords: chords))
                i += 2
            } else {
                out.append(.chords(i: i, text: line))
                i += 1
            }
            continue
        }
        out.append(.lyric(i: i, chordLine: -1, inline: false, text: line, chords: []))
        i += 1
    }
    return out
}

/// The chords used in a sheet, in order of first use.
public func chordsUsed(_ body: String) -> [String] {
    var seen: [String] = []
    for l in chordModel(body) {
        var cs: [String] = []
        switch l {
        case .lyric(_, _, _, _, let chords): cs = chords.map { $0.chord }
        case .chords(_, let text): cs = splitWS(text).map { stripParens($0) }
        default: cs = []
        }
        for c in cs {
            let expanded = dashChords(c) ?? [c]
            for x in expanded where !x.isEmpty && isChord(x) && !seen.contains(x) { seen.append(x) }
        }
    }
    return seen
}

/// The chords a sheet uses, in order, that Louie has a shape for, whatever its format.
public func sheetChords(_ body: String) -> [String] {
    var out: [String] = []
    for b in parseBlocks(body) {
        var raw: [String] = []
        switch b {
        case .pair(let words):
            for w in words {
                switch w {
                case .word(let parts), .lead(let parts): raw += parts.map { $0.chord }.filter { !$0.isEmpty }
                case .space: break
                }
            }
        case .chords(let items): raw = items
        default: break
        }
        for r in raw {
            let n = stripParens(splitWS(r).first ?? "")
            if chordShape(n) != nil && !out.contains(n) { out.append(n) }
        }
    }
    return out
}

private let capoRe = Rx(#"^\s*\[?capo\s*(\d{1,2})\b"#, ignoreCase: true, multiline: true)

/// The capo a chart asks for on its first lines ("Capo 2 · Strum: ..." or "[Capo 2]"), or 0.
public func bodyCapo(_ body: String) -> Int {
    let head = jsSplit(body, "\n").prefix(3).joined(separator: "\n")
    guard let m = capoRe.first(head), let digits = m.group(1), let n = Int(digits) else { return 0 }
    return min(11, n)
}

private let tuningLineRe = Rx(#"^\s*(?:tuning|tuned)\s*[:\-]?\s*(.+)$"#, ignoreCase: true, multiline: true)
private let dropDRe = Rx(#"drop\s*d"#)
private let halfRe = Rx(#"half|e\s*flat|eb|1\/2"#)
private let wholeRe = Rx(#"whole|full|d standard"#)
private let openGRe = Rx(#"open\s*g"#)
private let openDRe = Rx(#"open\s*d"#)
private let junkRe = Rx(#"[^a-g#b ]"#)
private let parenRe = Rx(#"[()]"#)

/// A song's tuning from a line like "Tuning: Drop D" or "Tuning: D A D G B E"; "" when it names none.
public func detectTuning(_ body: String) -> String {
    guard let m = tuningLineRe.first(body), let raw = m.group(1) else { return "" }
    let t = jsTrim(parenRe.replaceAll(raw.lowercased()) { _ in "" })
    let letters = jsRemoveSpace(junkRe.replaceAll(t) { _ in "" })
    let squeezed = jsRemoveSpace(t)
    if dropDRe.test(t) || letters == "dadgbe" { return "dropd" }
    if squeezed.contains("dadgad") { return "dadgad" }
    if halfRe.test(t) { return "halfdown" }
    if wholeRe.test(t) || letters == "dgcfad" { return "wholedown" }
    if openGRe.test(t) || letters == "dgdgbd" { return "openg" }
    if openDRe.test(t) || letters == "dadf#ad" { return "opend" }
    if squeezed.contains("standard") || squeezed.contains("eadgbe") { return "standard" }
    return ""
}

/// Removes every run of JavaScript space.
func jsRemoveSpace(_ s: String) -> String {
    fromUnits(s.utf16.filter { !isJSSpace($0) })
}
