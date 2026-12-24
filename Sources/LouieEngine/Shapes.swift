import Foundation

// Chord fingerings. Strings run low E to high e. Frets: -1 muted, 0 open, n fretted. Fingers: 0 none, 1 to 4.
// Ported from the web app's core/chords.js (Louie 5.22.5).

public struct Barre: Equatable {
    public var fret: Int
    public var from: Int
    public var to: Int
}

public struct Shape: Equatable {
    public var frets: [Int]
    public var fingers: [Int]
    public var barre: Barre?
    public var bass: Int?
    public var base: Int = 1

    public var json: Json {
        var o: [String: Json] = [
            "frets": .array(frets.map { .num($0) }),
            "fingers": .array(fingers.map { .num($0) }),
            "base": .num(base)
        ]
        if let b = barre { o["barre"] = .object(["fret": .num(b.fret), "from": .num(b.from), "to": .num(b.to)]) }
        if let b = bass { o["bass"] = .num(b) }
        return .object(o)
    }
}

private let openShapes: [String: (String, String)] = [
    "C": ("x32010", "032010"), "C7": ("x32310", "032410"), "Cmaj7": ("x32000", "032000"), "Cadd9": ("x32030", "021030"),
    "Csus4": ("x33011", "034011"),
    "D": ("xx0232", "000132"), "Dm": ("xx0231", "000231"), "D7": ("xx0212", "000213"), "Dm7": ("xx0211", "000211"),
    "Dmaj7": ("xx0222", "000111"), "Dsus2": ("xx0230", "000130"), "Dsus4": ("xx0233", "000134"), "D6": ("xx0202", "000102"),
    "E": ("022100", "023100"), "Em": ("022000", "023000"), "E7": ("020100", "020100"), "Em7": ("020000", "020000"),
    "Emaj7": ("021100", "031200"), "Esus4": ("022200", "023400"), "E5": ("022xxx", "012000"),
    "G": ("320003", "210003"), "G7": ("320001", "320001"), "Gmaj7": ("320002", "320001"), "G6": ("320000", "210000"),
    "Gsus4": ("330013", "230014"), "Gadd9": ("300203", "200103"),
    "A": ("x02220", "001230"), "Am": ("x02210", "002310"), "A7": ("x02020", "002030"), "Am7": ("x02010", "002010"),
    "Amaj7": ("x02120", "002130"), "Asus2": ("x02200", "001200"), "Asus4": ("x02230", "001230"), "A5": ("x022xx", "001200"),
    "B7": ("x21202", "021304"), "Bm7": ("x20202", "010203"), "Fmaj7": ("xx3210", "003210"),
    "A7sus4": ("x02030", "001020"), "D6/9": ("xx0200", "000100"), "D5": ("xx023x", "000120")
]

private let smallShapes: [String: (String, String)] = [
    "F": ("xx3211", "003211"), "Fm": ("xx3111", "003111")
]

/// A movable shape: fret offsets from the root fret (nil = muted), fingers, and whether it carries a barre.
private struct Movable {
    let offs: [Int?]
    let fingers: [Int]
    let barre: Bool
}

private let eShape: [String: Movable] = [
    "": Movable(offs: [0, 2, 2, 1, 0, 0], fingers: [1, 3, 4, 2, 1, 1], barre: true),
    "m": Movable(offs: [0, 2, 2, 0, 0, 0], fingers: [1, 3, 4, 1, 1, 1], barre: true),
    "7": Movable(offs: [0, 2, 0, 1, 0, 0], fingers: [1, 3, 1, 2, 1, 1], barre: true),
    "m7": Movable(offs: [0, 2, 0, 0, 0, 0], fingers: [1, 3, 1, 1, 1, 1], barre: true),
    "maj7": Movable(offs: [0, nil, 1, 1, 0, nil], fingers: [1, 0, 3, 4, 2, 0], barre: false),
    "sus4": Movable(offs: [0, 2, 2, 2, 0, 0], fingers: [1, 2, 3, 4, 1, 1], barre: true),
    "7sus4": Movable(offs: [0, 2, 0, 2, 0, 0], fingers: [1, 3, 1, 4, 1, 1], barre: true),
    "5": Movable(offs: [0, 2, 2, nil, nil, nil], fingers: [1, 3, 4, 0, 0, 0], barre: false)
]

private let aShape: [String: Movable] = [
    "": Movable(offs: [nil, 0, 2, 2, 2, 0], fingers: [0, 1, 2, 3, 4, 1], barre: true),
    "m": Movable(offs: [nil, 0, 2, 2, 1, 0], fingers: [0, 1, 3, 4, 2, 1], barre: true),
    "7": Movable(offs: [nil, 0, 2, 0, 2, 0], fingers: [0, 1, 3, 1, 4, 1], barre: true),
    "m7": Movable(offs: [nil, 0, 2, 0, 1, 0], fingers: [0, 1, 3, 1, 2, 1], barre: true),
    "maj7": Movable(offs: [nil, 0, 2, 1, 2, 0], fingers: [0, 1, 3, 2, 4, 1], barre: true),
    "sus2": Movable(offs: [nil, 0, 2, 2, 0, 0], fingers: [0, 1, 3, 4, 1, 1], barre: true),
    "sus4": Movable(offs: [nil, 0, 2, 2, 3, 0], fingers: [0, 1, 2, 3, 4, 1], barre: true),
    "7sus4": Movable(offs: [nil, 0, 2, 0, 3, 0], fingers: [0, 1, 3, 1, 4, 1], barre: true),
    "dim": Movable(offs: [nil, 0, 1, 2, 1, nil], fingers: [0, 1, 2, 4, 3, 0], barre: false),
    "m7b5": Movable(offs: [nil, 0, 1, 0, 1, nil], fingers: [0, 1, 3, 2, 4, 0], barre: false),
    "6": Movable(offs: [nil, 0, 2, 2, 2, 2], fingers: [0, 1, 3, 3, 3, 3], barre: false),
    "5": Movable(offs: [nil, 0, 2, 2, nil, nil], fingers: [0, 1, 3, 4, 0, 0], barre: false)
]

private let qParen = Rx(#"\(([^)]*)\)"#)
private let qM7b5 = Rx(#"^(m7b5|ø7?|min7b5|-7b5)"#)
private let qDim = Rx(#"^(dim|°)"#)
private let qMaj7 = Rx(#"^(maj7|M7|maj9|Δ)"#)
private let qM7 = Rx(#"^(m7|min7|-7|m9|m11)"#)
private let qM6 = Rx(#"^(m6|min6)"#)
private let qMinor = Rx(#"^(m|min|-)(?!aj)"#)
private let q7sus4 = Rx(#"^(7sus4|7sus)"#)
private let qSus2 = Rx(#"^(sus2)"#)
private let qSus4 = Rx(#"^(sus4|sus)"#)
private let q7 = Rx(#"^(7|9|11|13)"#)
private let q6 = Rx(#"^6"#)
private let q5 = Rx(#"^5$"#)
private let qAdd = Rx(#"^add9|^add2"#)

/// Reduces a chord's quality to one of the shapes.
func quality(_ input: String) -> String {
    let q = qParen.replaceAll(input) { $0.group(1) ?? "" }
    if qM7b5.test(q) { return "m7b5" }
    if qDim.test(q) { return "dim" }
    if qMaj7.test(q) { return "maj7" }
    if qM7.test(q) { return "m7" }
    if qM6.test(q) { return "m" }
    if qMinor.test(q) { return "m" }
    if q7sus4.test(q) { return "7sus4" }
    if qSus2.test(q) { return "sus2" }
    if qSus4.test(q) { return "sus4" }
    if q7.test(q) { return "7" }
    if q6.test(q) { return "6" }
    if q5.test(q) { return "5" }
    if qAdd.test(q) { return "add9" }
    return ""
}

private let sharpNamesS = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
private let flatNamesS = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

private func fromStrings(_ frets: String, _ fingers: String) -> Shape {
    Shape(
        frets: frets.map { $0 == "x" ? -1 : Int(String($0)) ?? 0 },
        fingers: fingers.map { Int(String($0)) ?? 0 }
    )
}

private func finish(_ input: Shape) -> Shape {
    var shape = input
    let played = shape.frets.filter { $0 > 0 }
    let mx = played.max() ?? 0
    let mn = played.min() ?? 0
    if shape.barre == nil {
        var idx: [Int] = []
        for i in 0..<shape.fingers.count where shape.fingers[i] == 1 && shape.frets[i] == mn { idx.append(i) }
        if idx.count >= 3 { shape.barre = Barre(fret: mn, from: idx[0], to: idx[idx.count - 1]) }
    }
    shape.base = mx <= 4 && !(shape.barre != nil && mn > 1) ? 1 : mn
    return shape
}

private let slashRe = Rx(#"^[A-G][#b]?[^/]*\/([A-G][#b]?)$"#)
private let six9Re = Rx(#"^([A-G][#b]?)6\/9$"#)
private let nameRe = Rx(#"^([A-G][#b]?)([^/]*)(?:\/.*)?$"#)

/// Options for `chordShape`: `small` asks for the four-string shape, `up` for the E or A movable shape.
public struct ShapeOptions {
    public var small = false
    public var up: String? = nil
    public init(small: Bool = false, up: String? = nil) { self.small = small; self.up = up }
}

/// Fingering for a chord name such as "F#m", "Bb7", "D/F#". Nil if unknown.
public func chordShape(_ name: String, _ opts: ShapeOptions = ShapeOptions()) -> Shape? {
    guard let base = chordShapeBase(name, opts) else { return nil }
    if let slash = slashRe.first(name), let pc = noteIndex[slash.group(1) ?? ""] {
        return withBass(base, pc)
    }
    return base
}

private let stringPc = [4, 9, 2]

private func withBass(_ shape: Shape, _ pc: Int) -> Shape {
    for st in 0..<3 {
        let f = (pc - stringPc[st] + 12) % 12
        if f > 4 { continue }
        var frets = shape.frets
        var fingers = shape.fingers
        for i in 0..<st { frets[i] = -1; fingers[i] = 0 }
        if frets[st] != f { frets[st] = f; fingers[st] = 0 }
        var out = Shape(frets: frets, fingers: fingers)
        out.bass = st
        if let b = shape.barre, b.from >= st { out.barre = b }
        return finish(out)
    }
    return shape
}

private func chordShapeBase(_ name: String, _ opts: ShapeOptions) -> Shape? {
    if let six9 = six9Re.first(name), let r = six9.group(1), noteIndex[r] != nil {
        if let hit = openShapes[r + "6/9"] { return finish(fromStrings(hit.0, hit.1)) }
        return chordShapeBase(r + "6", opts)
    }
    guard let m = nameRe.first(name), let rootName = m.group(1), let root = noteIndex[rootName] else { return nil }
    var q = quality(m.group(2) ?? "")
    let sharpRoot = sharpNamesS[root]
    let flatRoot = flatNamesS[root]
    let qName = q
    if opts.small {
        for r in [sharpRoot, flatRoot, rootName] {
            if let hit = smallShapes[r + qName] { return finish(fromStrings(hit.0, hit.1)) }
        }
    }
    if opts.up == nil {
        for r in [sharpRoot, flatRoot, rootName] {
            if let hit = openShapes[r + qName] { return finish(fromStrings(hit.0, hit.1)) }
        }
    }
    if q == "add9" { q = "" }
    var options: [(Movable, Int)] = []
    var eFret = ((root - 4) + 12) % 12
    if eFret == 0 { eFret = 12 }
    var aFret = ((root - 9) + 12) % 12
    if aFret == 0 { aFret = 12 }
    if let e = eShape[q] { options.append((e, eFret)) }
    if let a = aShape[q] { options.append((a, aFret)) }
    if options.isEmpty, let e = eShape[q.hasPrefix("m") ? "m" : ""] { options.append((e, eFret)) }
    // stable sort by fret
    if options.count == 2 && options[0].1 > options[1].1 { options.swapAt(0, 1) }
    if opts.up == "E" || opts.up == "A" {
        let want: (Movable, Int)? = opts.up == "E" ? eShape[q].map { ($0, eFret) } : aShape[q].map { ($0, aFret) }
        if let w = want { options.insert(w, at: 0) }
    }
    guard let (mv, r) = options.first else { return nil }
    let frets = mv.offs.map { $0 == nil ? -1 : $0! + r }
    var shape = Shape(frets: frets, fingers: mv.fingers)
    if mv.barre {
        let strings = mv.offs.enumerated().compactMap { $0.element == 0 ? $0.offset : nil }
        shape.barre = Barre(fret: r, from: strings.first ?? 0, to: 5)
    }
    return finish(shape)
}
