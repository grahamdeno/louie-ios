import Foundation

// Reading and moving chord names, and finding chords, tabs and sections in pasted text.
// Ported from the web app's core/chords.js (Louie 5.22.5).

private let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
private let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

public let noteIndex: [String: Int] = [
    "C": 0, "B#": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "Fb": 4, "E#": 5, "F": 5,
    "F#": 6, "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11, "Cb": 11
]

private let flatKeys: Set<String> = ["F", "Bb", "Eb", "Ab", "Db", "Gb", "Dm", "Gm", "Cm", "Fm", "Bbm", "Ebm"]

private let chordRe = Rx(#"^([A-G][#b]?)((?:maj|min|m|M|dim|aug|sus|add|°|ø|\+|-)?(?:\d{1,2})?(?:(?:sus|add|maj|b|#|\+|-)?\d{1,2}|sus)*(?:\([^)\s]*\))?)(?:\/([A-G][#b]?))?$"#)
private let fillerRe = Rx(#"^(\||\|\||[x×]\d+|\d+[x×]|N\.?C\.?|\(|\)|[-–—]+|\/|%|\.+)$"#, ignoreCase: true)
private let noteRe = Rx(#"(^|\s)\(([^()]*)\)"#)
private let tabLineRe = Rx(#"^\s*[A-Ga-g][#b]?\s*\|?[-0-9hpbr\/\\~x|().\s]{6,}$"#)
private let bracketRe = Rx(#"\[([^\]]+)\]"#)
private let inlineChordRe = Rx(#"\[([^\]\s]+)\]"#)
private let keyRe = Rx(#"^([A-G][#b]?)(m|min)?"#)
private let simpleKeyRe = Rx(#"^([A-G][#b]?)(m(?!aj))?"#)

/// Matches the web app's SECTION_RE: "[Chorus]", "Verse 2:", "Chorus x2".
let sectionRe = Rx(#"^\s*(?:\[([^\]]+)\]|((?:intro|verse|pre-?chorus|chorus|bridge|outro|solo|interlude|instrumental|tag|refrain|coda|ending|break|hook)(?:\s*\d+)?)\s*:?)\s*(?:[(\[]?\s*[x×]\s*(\d+)\s*[)\]]?)?\s*$"#, ignoreCase: true)

public func isChord(_ token: String) -> Bool { chordRe.test(token) }

/// A quick change written with a dash ("C-G", "A–E") is its chords.
public func dashChords(_ tok: String) -> [String]? {
    let parts = splitUnits(tok) { $0 == 45 || $0 == 0x2013 }
    return parts.count > 1 && parts.allSatisfy { isChord($0) } ? parts : nil
}

func isNoteGroup(_ inner: String) -> Bool {
    let toks = splitWS(jsTrim(inner))
    return !toks.allSatisfy { isChord($0) || fillerRe.test($0) }
}

/// Removes one "(" at the start and one ")" at the end.
func stripParens(_ t: String) -> String {
    var u = Array(t.utf16)
    if u.first == 40 { u.removeFirst() }
    if u.last == 41 { u.removeLast() }
    return fromUnits(u)
}

public func isChordLine(_ line: String) -> Bool {
    let cleaned = noteRe.replaceAll(line) { m in
        let sp = m.group(1) ?? ""
        let inner = m.group(2) ?? ""
        return isNoteGroup(inner) ? sp : m.whole
    }
    let tokens = splitWS(jsTrim(cleaned)).filter { !$0.isEmpty }
    if tokens.isEmpty { return false }
    var chords = 0
    for t in tokens {
        let bare = stripParens(t)
        if isChord(t) || isChord(bare) || dashChords(bare) != nil {
            chords += 1
        } else if !fillerRe.test(t) && !fillerRe.test(bare) {
            return false
        }
    }
    return chords > 0
}

public func isTabLine(_ l: String) -> Bool {
    tabLineRe.test(l) && countUnit(l, 45) >= 6
}

public func looksLikeTab(_ text: String) -> Bool {
    let lines = jsSplit(text, "\n").filter { !jsTrim($0).isEmpty }
    if lines.isEmpty { return false }
    let tabLines = lines.filter { isTabLine($0) }
    return tabLines.count >= 4 && Double(tabLines.count) / Double(lines.count) > 0.4
}

func shiftNote(_ note: String, _ steps: Int, _ flats: Bool) -> String {
    guard let i = noteIndex[note] else { return note }
    let n = (((i + steps) % 12) + 12) % 12
    return flats ? flatNames[n] : sharpNames[n]
}

public func transposeChord(_ chord: String, _ steps: Int, _ flats: Bool = false) -> String {
    if steps == 0 { return chord }
    guard let m = chordRe.first(chord) else { return chord }
    let root = m.group(1) ?? ""
    let quality = m.group(2) ?? ""
    var out = shiftNote(root, steps, flats) + quality
    if let bass = m.group(3) { out += "/" + shiftNote(bass, steps, flats) }
    return out
}

/// Decides sharps or flats from where the song ends up after moving it.
public func prefersFlats(_ key: String, _ steps: Int) -> Bool {
    if key.isEmpty { return false }
    guard let m = keyRe.first(key) else { return false }
    let root = shiftNote(m.group(1) ?? "", steps, true)
    return flatKeys.contains(root + (m.group(2) != nil ? "m" : ""))
}

private func simpleKey(_ chord: String) -> String {
    guard let m = simpleKeyRe.first(chord) else { return "" }
    return (m.group(1) ?? "") + (m.group(2) != nil ? "m" : "")
}

/// The first chord in a sheet, as a key guess; "" when there is none.
public func guessKey(_ text: String) -> String {
    for line in jsSplit(text, "\n") {
        if let inline = inlineChordRe.first(line), let c = inline.group(1), isChord(c) { return simpleKey(c) }
        if isChordLine(line) {
            let toks = splitWS(jsTrim(line)).map { stripParens($0) }
            if let first = toks.first(where: { isChord($0) }) { return simpleKey(first) }
        }
    }
    return ""
}

func secName(_ m: RxMatch) -> String {
    let name = jsTrim(m.group(1) ?? m.group(2) ?? "")
    if let times = m.group(3), !times.isEmpty { return name + " \u{D7}" + times }
    return name
}

public struct PasteInfo: Equatable {
    public var title: String
    public var artist: String
    public var body: String
    public var format: String
    public var key: String
    public var sections: Int
}

private let byRe = Rx(#"^(.*?)\s+(?:chords|tabs?|lyrics)?\s*by\s+(.+)$"#, ignoreCase: true)
private let dashTitleRe = Rx(#"^(.+?)\s+[-–]\s+(.+)$"#)
private let artistRe = Rx(#"^(?:artist:|by)\s*(.+)$"#, ignoreCase: true)
private let artistLineRe = Rx(#"^(artist|by)\b"#, ignoreCase: true)

/// Reads a pasted block: format, key, section count, and a title and artist header if present.
public func detectPaste(_ text: String) -> PasteInfo {
    var lines = jsSplit(normalizeNewlines(text), "\n")
    while !lines.isEmpty && jsTrim(lines[0]).isEmpty { lines.removeFirst() }
    var title = ""
    var artist = ""
    let first = jsTrim(lines.first ?? "")
    let isHeader = !first.isEmpty && !isChordLine(first) && !sectionRe.test(first) && !tabLineRe.test(first)
        && !bracketRe.test(first) && jsLen(first) <= 80
    let next = jsTrim(lines.count > 1 ? lines[1] : "")
    if isHeader && (next.isEmpty || isChordLine(next) || sectionRe.test(next) || artistLineRe.test(next)) {
        if let by = byRe.first(first) {
            title = jsTrim(by.group(1) ?? "")
            artist = jsTrim(by.group(2) ?? "")
        } else if let dash = dashTitleRe.first(first) {
            artist = jsTrim(dash.group(1) ?? "")
            title = jsTrim(dash.group(2) ?? "")
        } else {
            title = first
        }
        lines.removeFirst()
        if let a = artistRe.first(jsTrim(lines.first ?? "")) {
            artist = jsTrim(a.group(1) ?? "")
            lines.removeFirst()
        }
        while !lines.isEmpty && jsTrim(lines[0]).isEmpty { lines.removeFirst() }
    }
    let body = jsTrimEnd(lines.joined(separator: "\n"))
    let format = looksLikeTab(body) ? "tab" : "chords"
    let sections = jsSplit(body, "\n").filter { l in
        sectionRe.test(l) && !isChord(bracketRe.first(l)?.group(1) ?? "")
    }.count
    return PasteInfo(title: title, artist: artist, body: body, format: format, key: format == "chords" ? guessKey(body) : "", sections: sections)
}

func xposeToken(_ tok: String, _ steps: Int, _ flats: Bool) -> String {
    if jsStartsWith(tok, "(") && jsEndsWith(tok, ")") && isNoteGroup(jsSlice(tok, 1, -1)) { return tok }
    if dashChords(tok) != nil {
        // each run of letters between dashes is a chord
        let parts = splitUnits(tok) { $0 == 45 || $0 == 0x2013 }
        var out: [UInt16] = []
        var k = 0
        let u = Array(tok.utf16)
        for (idx, part) in parts.enumerated() {
            if idx > 0 { out.append(u[k]); k += 1 }
            let moved = part.isEmpty ? "" : transposeChord(part, steps, flats)
            out.append(contentsOf: Array(moved.utf16))
            k += jsLen(part)
        }
        return fromUnits(out)
    }
    let lead = jsStartsWith(tok, "(") ? "(" : ""
    let trail = jsEndsWith(tok, ")") && jsLen(tok) > 1 ? ")" : ""
    let bare = jsSlice(tok, jsLen(lead), jsLen(tok) - jsLen(trail))
    return isChord(bare) ? lead + transposeChord(bare, steps, flats) + trail : tok
}
