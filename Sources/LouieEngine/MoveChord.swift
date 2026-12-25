import Foundation

/// Moves the nth chord of a sung line (in reading order) to a place in its words, counted in UTF-16 units.
/// `line` is the line's number in the body. The words never change, and neither do the other chords.
public func moveChord(_ body: String, line: Int, nth: Int, to pos: Int) -> String {
    movedChord(body, line: line, nth: nth, to: pos)?.body ?? body
}

/// The same move, with the chord's number on its line afterward. Nil when it can't move there.
public func movedChord(_ body: String, line: Int, nth: Int, to pos: Int) -> (body: String, nth: Int)? {
    var found: (chordLine: Int, inline: Bool, text: String, chords: [ChordSpot])?
    for l in chordModel(body) {
        if case .lyric(let i, let chordLine, let inline, let text, let chords) = l, i == line { found = (chordLine, inline, text, chords) }
    }
    guard let f = found else { return nil }
    var spots = f.chords.enumerated().sorted { ($0.element.pos, $0.offset) < ($1.element.pos, $1.offset) }.map { $0.element }
    guard spots.indices.contains(nth) else { return nil }
    let end = jsLen(f.text)
    var at = max(0, min(end, pos))
    let taken = Set(spots.enumerated().filter { $0.offset != nth }.map { $0.element.pos })
    if taken.contains(at) {
        // never inside a letter: an emoji is several units long
        var inside = Set<Int>(), start = 0
        for c in f.text { inside.formUnion((start..<start + c.utf16.count).dropFirst()); start += c.utf16.count }
        var right = at + 1, left = at - 1
        while right <= end && (taken.contains(right) || inside.contains(right)) { right += 1 }
        while left >= 0 && (taken.contains(left) || inside.contains(left)) { left -= 1 }
        at = right <= end ? right : left >= 0 ? left : at
    }
    if spots[nth].pos == at { return nil }
    spots[nth].pos = at
    let order = spots.enumerated().sorted { ($0.element.pos, $0.offset) < ($1.element.pos, $1.offset) }
    let out = write(body, line, f.chordLine, f.inline, f.text, order.map { $0.element })
    guard sungOnly(out) == sungOnly(body) else { return nil }
    return (out, order.firstIndex { $0.offset == nth } ?? nth)
}

private func sungOnly(_ body: String) -> [[SungWord]] {
    chordModel(body).compactMap { if case .lyric(_, _, _, let t, _) = $0 { return sungWords(t) }; return nil }
}

private func write(_ body: String, _ line: Int, _ chordLine: Int, _ inline: Bool, _ text: String, _ chords: [ChordSpot]) -> String {
    var lines = jsSplit(normalizeNewlines(body), "\n")
    writeChords(&lines, line: line, chordLine: chordLine, inline: inline, text: text, chords: chords)
    return lines.joined(separator: "\n")
}

/// Puts a line's chords into the body's lines: inside the words, or on the row above, which is added when there is none.
func writeChords(_ lines: inout [String], line: Int, chordLine: Int, inline: Bool, text: String, chords: [ChordSpot]) {
    func pad(_ s: String, _ n: Int) -> String { s + String(repeating: " ", count: max(0, n - jsLen(s))) }
    func trimEnd(_ s: String) -> String { String(s.reversed().drop { $0.isWhitespace }.reversed()) }
    if inline {
        let padded = pad(text, chords.last?.pos ?? 0)
        var s = ""
        var from = 0
        for c in chords { s += jsSlice(padded, from, c.pos) + "[\(c.chord)]"; from = c.pos }
        lines[line] = trimEnd(s + jsSlice(padded, from))
        return
    }
    var row = ""
    for c in chords { row = pad(row, max(c.pos, row.isEmpty ? 0 : jsLen(row) + 1)) + c.chord }
    lines[line] = trimEnd(text)
    if chordLine >= 0 { lines[chordLine] = row } else { lines.insert(row, at: line) }
}
