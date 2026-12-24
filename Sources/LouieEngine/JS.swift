import Foundation

// Helpers that make Swift text behave the way the web app's JavaScript does.
// Positions are UTF-16 units, as in JavaScript, so a chord stays over the same letter
// whatever accents or emoji sit before it.

/// The characters JavaScript's `\s` and `trim()` treat as space.
func isJSSpace(_ u: UInt16) -> Bool {
    switch u {
    case 9, 10, 11, 12, 13, 32, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
    case 0x2000...0x200A: return true
    default: return false
    }
}

func fromUnits<C: Collection>(_ u: C) -> String where C.Element == UInt16 {
    String(decoding: Array(u), as: UTF16.self)
}

func jsLen(_ s: String) -> Int { s.utf16.count }

func jsTrim(_ s: String) -> String {
    let u = Array(s.utf16)
    var a = 0
    var b = u.count
    while a < b && isJSSpace(u[a]) { a += 1 }
    while b > a && isJSSpace(u[b - 1]) { b -= 1 }
    return fromUnits(u[a..<b])
}

func jsTrimEnd(_ s: String) -> String {
    let u = Array(s.utf16)
    var b = u.count
    while b > 0 && isJSSpace(u[b - 1]) { b -= 1 }
    return fromUnits(u[0..<b])
}

/// JavaScript `slice(from, to)`.
func jsSlice(_ s: String, _ from: Int, _ to: Int? = nil) -> String {
    let u = Array(s.utf16)
    let n = u.count
    let a = from < 0 ? max(0, n + from) : min(from, n)
    var b = n
    if let t = to { b = t < 0 ? max(0, n + t) : min(t, n) }
    if a >= b { return "" }
    return fromUnits(u[a..<b])
}

func jsStartsWith(_ s: String, _ p: String) -> Bool {
    let a = Array(s.utf16)
    let b = Array(p.utf16)
    return a.count >= b.count && Array(a[0..<b.count]) == b
}

func jsEndsWith(_ s: String, _ p: String) -> Bool {
    let a = Array(s.utf16)
    let b = Array(p.utf16)
    return a.count >= b.count && Array(a[(a.count - b.count)...]) == b
}

func jsRepeat(_ s: String, _ n: Int) -> String { n > 0 ? String(repeating: s, count: n) : "" }

/// JavaScript `split(sep)` for a plain text separator.
func jsSplit(_ s: String, _ sep: String) -> [String] {
    let u = Array(s.utf16)
    let p = Array(sep.utf16)
    if p.isEmpty { return u.map { fromUnits([$0]) } }
    var out: [String] = []
    var start = 0
    var i = 0
    while i + p.count <= u.count {
        if Array(u[i..<(i + p.count)]) == p {
            out.append(fromUnits(u[start..<i]))
            i += p.count
            start = i
        } else {
            i += 1
        }
    }
    out.append(fromUnits(u[start...]))
    return out
}

/// JavaScript `split(/\s+/)`: runs of space separate the pieces; a leading or trailing run leaves an empty piece.
func splitWS(_ s: String) -> [String] {
    let u = Array(s.utf16)
    var out: [String] = []
    var piece: [UInt16] = []
    var i = 0
    while i < u.count {
        if isJSSpace(u[i]) {
            out.append(fromUnits(piece))
            piece = []
            while i < u.count && isJSSpace(u[i]) { i += 1 }
        } else {
            piece.append(u[i])
            i += 1
        }
    }
    out.append(fromUnits(piece))
    return out
}

/// Split where `isSep` is true, keeping empty pieces (like `split(/[-–]/)`).
func splitUnits(_ s: String, _ isSep: (UInt16) -> Bool) -> [String] {
    var out: [String] = []
    var piece: [UInt16] = []
    for u in s.utf16 {
        if isSep(u) { out.append(fromUnits(piece)); piece = [] } else { piece.append(u) }
    }
    out.append(fromUnits(piece))
    return out
}

/// "\r\n" and a lone "\r" become "\n".
func normalizeNewlines(_ s: String) -> String {
    let u = Array(s.utf16)
    var out: [UInt16] = []
    out.reserveCapacity(u.count)
    var i = 0
    while i < u.count {
        if u[i] == 13 {
            out.append(10)
            if i + 1 < u.count && u[i + 1] == 10 { i += 1 }
        } else {
            out.append(u[i])
        }
        i += 1
    }
    return fromUnits(out)
}

func countUnit(_ s: String, _ unit: UInt16) -> Int {
    var n = 0
    for u in s.utf16 where u == unit { n += 1 }
    return n
}

/// JavaScript `Math.round`: halves go up.
func jsRound(_ x: Double) -> Double {
    if x.isNaN || x.isInfinite { return x }
    let f = x.rounded(.down)
    return x - f >= 0.5 ? f + 1 : f
}

/// JavaScript `Number(text)` for the plain numbers a lyric file holds.
func jsNumber(_ s: String) -> Double { Double(s) ?? Double.nan }

// MARK: Regular expressions

private let spaceMembers = "\\t\\n\\u000B\\f\\r \\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF"
private let wordMembers = "A-Za-z0-9_"

/// Turns a JavaScript pattern into one NSRegularExpression reads the same way:
/// `\s`, `\d`, `\w` and `\b` mean the JavaScript sets, and `$` means the end of the text.
func jsPattern(_ p: String, multiline: Bool) -> String {
    let cs = Array(p)
    var out = ""
    var i = 0
    var inClass = false
    while i < cs.count {
        let c = cs[i]
        if c == "\\" && i + 1 < cs.count {
            let n = cs[i + 1]
            switch n {
            case "s": out += inClass ? spaceMembers : "[" + spaceMembers + "]"
            case "S": out += "[^" + spaceMembers + "]"
            case "d": out += inClass ? "0-9" : "[0-9]"
            case "w": out += inClass ? wordMembers : "[" + wordMembers + "]"
            case "b":
                if inClass {
                    out += "\\b"
                } else {
                    out += "(?:(?<=[" + wordMembers + "])(?![" + wordMembers + "])|(?<![" + wordMembers + "])(?=[" + wordMembers + "]))"
                }
            default: out += "\\" + String(n)
            }
            i += 2
            continue
        }
        if inClass {
            if c == "]" { inClass = false }
            out.append(c)
            i += 1
            continue
        }
        if c == "[" {
            inClass = true
            out.append(c)
            i += 1
            continue
        }
        if c == "$" && !multiline {
            out += "\\z"
            i += 1
            continue
        }
        out.append(c)
        i += 1
    }
    return out
}

struct RxMatch {
    let result: NSTextCheckingResult
    let text: NSString

    /// UTF-16 position of the match.
    var index: Int { result.range.location }
    var end: Int { result.range.location + result.range.length }
    var whole: String { text.substring(with: result.range) }

    /// The text of group `i`, or nil when it did not take part.
    func group(_ i: Int) -> String? {
        let r = result.range(at: i)
        if r.location == NSNotFound { return nil }
        return text.substring(with: r)
    }
}

final class Rx {
    let re: NSRegularExpression

    init(_ pattern: String, ignoreCase: Bool = false, multiline: Bool = false) {
        var opts: NSRegularExpression.Options = []
        if ignoreCase { opts.insert(.caseInsensitive) }
        if multiline { opts.insert(.anchorsMatchLines) }
        do {
            re = try NSRegularExpression(pattern: jsPattern(pattern, multiline: multiline), options: opts)
        } catch {
            fatalError("Bad pattern \(pattern): \(error)")
        }
    }

    func first(_ s: String) -> RxMatch? {
        let n = NSString(string: s)
        guard let m = re.firstMatch(in: s, options: [], range: NSRange(location: 0, length: n.length)) else { return nil }
        return RxMatch(result: m, text: n)
    }

    func all(_ s: String) -> [RxMatch] {
        let n = NSString(string: s)
        return re.matches(in: s, options: [], range: NSRange(location: 0, length: n.length)).map { RxMatch(result: $0, text: n) }
    }

    func test(_ s: String) -> Bool { first(s) != nil }

    func replaceAll(_ s: String, _ with: (RxMatch) -> String) -> String {
        let n = NSString(string: s)
        var out = ""
        var last = 0
        for m in all(s) {
            out += n.substring(with: NSRange(location: last, length: m.index - last))
            out += with(m)
            last = m.end
        }
        out += n.substring(from: last)
        return out
    }
}

/// A whole number from a Double that may be NaN, infinite or huge. Never stops the program: NaN is 0 and the
/// rest is held between -1e15 and 1e15.
func safeInt(_ d: Double) -> Int {
    if d.isNaN { return 0 }
    return Int(min(1e15, max(-1e15, d)))
}

/// The words of a text, split at any run of space.
func jsWords(_ s: String) -> [String] {
    s.utf16.split { isJSSpace($0) }.map { fromUnits($0) }
}
