import Foundation
import LouieEngine

// The engine's answers written as the same JSON the answer files use.

func partJson(_ p: WordPart) -> Json {
    var o: [String: Json] = ["chord": .string(p.chord), "text": .string(p.text)]
    if let f = p.free { o["free"] = .bool(f) }
    return .object(o)
}

func wordItemJson(_ w: WordItem) -> Json {
    switch w {
    case .space: return .object(["space": .bool(true)])
    case .word(let parts): return .object(["parts": .array(parts.map(partJson))])
    case .lead(let parts): return .object(["lead": .bool(true), "parts": .array(parts.map(partJson))])
    }
}

func blockJson(_ b: Block) -> Json {
    switch b {
    case .blank: return .object(["kind": .string("blank")])
    case .section(let t): return .object(["kind": .string("section"), "text": .string(t)])
    case .tab(let l): return .object(["kind": .string("tab"), "lines": .array(l.map { .string($0) })])
    case .pair(let w): return .object(["kind": .string("pair"), "words": .array(w.map(wordItemJson))])
    case .chords(let i): return .object(["kind": .string("chords"), "items": .array(i.map { .string($0) })])
    case .lyric(let t): return .object(["kind": .string("lyric"), "text": .string(t)])
    }
}

func modelLineJson(_ l: ModelLine) -> Json {
    switch l {
    case .blank(let i): return .object(["kind": .string("blank"), "i": .num(i), "text": .string("")])
    case .tab(let i, let t): return .object(["kind": .string("tab"), "i": .num(i), "text": .string(t)])
    case .section(let i, let t): return .object(["kind": .string("section"), "i": .num(i), "text": .string(t)])
    case .chords(let i, let t): return .object(["kind": .string("chords"), "i": .num(i), "text": .string(t)])
    case .lyric(let i, let cl, let inline, let t, let chords):
        return .object([
            "kind": .string("lyric"), "i": .num(i), "chordLine": .num(cl), "inline": .bool(inline), "text": .string(t),
            "chords": .array(chords.map { .object(["pos": .num($0.pos), "chord": .string($0.chord)]) })
        ])
    }
}

func pasteJson(_ p: PasteInfo) -> Json {
    .object([
        "title": .string(p.title), "artist": .string(p.artist), "body": .string(p.body),
        "format": .string(p.format), "key": .string(p.key), "sections": .num(p.sections)
    ])
}
