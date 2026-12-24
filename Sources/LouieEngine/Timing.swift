import Foundation

// Timing: tying places on the sheet to seconds in a recording, tap tempo, and what counts as a play.
// Ported from the web app's core/recording.js and core.js (Louie 5.22.5).

public typealias Mark = [Double]

/// Checks a list of sync marks ([where, seconds]): keeps the sound ones, rounds, orders and makes them rise together.
public func cleanSyncs(_ list: Json?, cap: Int = 12) -> [Mark] {
    var out: [Mark] = []
    let items = list?.arrayValue ?? []
    for m in items.prefix(max(40, cap)) {
        guard let a = m.arrayValue, let w = a.first?.numberValue, a.count > 1, let s = a[1].numberValue,
              w.isFinite, s.isFinite, w > 0, w < 1, s > 0 else { continue }
        out.append([jsRound(w * 1e4) / 1e4, jsRound(s * 10) / 10])
    }
    return finishSyncs(out, cap)
}

public func cleanSyncs(_ list: [Mark], cap: Int = 12) -> [Mark] {
    cleanSyncs(.array(list.map { .array($0.map { .number($0) }) }), cap: cap)
}

private func finishSyncs(_ input: [Mark], _ cap: Int) -> [Mark] {
    // stable sort by the place on the sheet
    let sorted = input.enumerated().sorted { a, b in
        a.element[0] != b.element[0] ? a.element[0] < b.element[0] : a.offset < b.offset
    }.map { $0.element }
    var out: [Mark] = []
    for (i, m) in sorted.enumerated() where i == 0 || m[1] > sorted[i - 1][1] { out.append(m) }
    return Array(out.prefix(cap))
}

private func syncLine(_ marks: [Mark], _ len: Double) -> [Mark] {
    [[0, 0]] + cleanSyncs(marks, cap: 400).filter { $0[1] < len } + [[1, len]]
}

private func along(_ pts: [Mark], _ v: Double, _ from: Int, _ to: Int) -> Double {
    if pts.count < 2 { return 0 }
    for i in 1..<pts.count {
        let a = pts[i - 1]
        let b = pts[i]
        if v <= b[from] || i == pts.count - 1 {
            let span = b[from] - a[from]
            return span > 0 ? a[to] + (min(max(v, a[from]), b[from]) - a[from]) / span * (b[to] - a[to]) : a[to]
        }
    }
    return 0
}

/// Seconds into the recording for a place on the sheet.
public func syncSeconds(_ marks: [Mark], _ whereOnSheet: Double, _ len: Double) -> Double {
    along(syncLine(marks, len), min(1, max(0, whereOnSheet)), 0, 1)
}

/// The place on the sheet for a second in the recording.
public func syncWhere(_ marks: [Mark], _ sec: Double, _ len: Double) -> Double {
    along(syncLine(marks, len), min(len, max(0, sec)), 1, 0)
}

/// A new mark replaces any close to it, and drops the ones that would cross it.
public func addSync(_ marks: [Mark], _ whereOnSheet: Double, _ sec: Double, _ len: Double) -> [Mark] {
    if !(len > 0) || whereOnSheet <= 0.01 || whereOnSheet >= 0.99 || sec <= 1 || sec >= len - 1 { return cleanSyncs(marks) }
    let keep = cleanSyncs(marks).filter {
        abs($0[0] - whereOnSheet) > 0.02 && abs($0[1] - sec) > 3 && ($0[0] < whereOnSheet) == ($0[1] < sec)
    }
    return cleanSyncs(keep + [[whereOnSheet, sec]])
}

/// The lines' own times with the player's nudges on top.
public func mergeSyncs(_ auto: [Mark], _ mine: [Mark]) -> [Mark] {
    let you = cleanSyncs(mine)
    let keep = cleanSyncs(auto, cap: 400).filter { a in
        you.allSatisfy { m in abs(m[0] - a[0]) > 0.015 && abs(m[1] - a[1]) > 2 && (a[0] < m[0]) == (a[1] < m[1]) }
    }
    return cleanSyncs(keep + you, cap: 400)
}

/// What a hand on the page means while a recording plays: "none", "mark" or "jump".
public func handMove(y0: Double, y1: Double, musicY: Double, screen: Double, wheel: Bool = false) -> String {
    if !wheel && abs(y1 - y0) < 12 { return "none" }
    return abs(y1 - musicY) < screen * 0.6 ? "mark" : "jump"
}

public struct LrcLine: Equatable {
    public let seconds: Double
    public let words: String
    /// Times of single words, when the lyrics give them.
    public let wordTimes: [Double]?
}

private let lrcTagRe = Rx(#"\[(\d+):(\d+(?:\.\d+)?)\]"#)
private let lrcWordRe = Rx(#"<(\d+):(\d+(?:\.\d+)?)>"#)
private let lrcSquareRe = Rx(#"\[[^\]]*\]"#)
private let lrcAngleRe = Rx(#"<[^>]*>"#)

/// Line times from synced lyrics (LRCLIB): only the times and the words used to match lines.
public func parseLrc(_ text: String) -> [LrcLine] {
    var out: [LrcLine] = []
    for row in splitUnits(normalizeNewlines(text), { $0 == 10 }) {
        let tags = lrcTagRe.all(row)
        let wt = lrcWordRe.all(row).map { (Double($0.group(1) ?? "") ?? 0) * 60 + (Double($0.group(2) ?? "") ?? 0) }
        var plain = lrcSquareRe.replaceAll(row) { _ in "" }
        plain = lrcAngleRe.replaceAll(plain) { _ in "" }
        let words = jsTrim(joinWS(plain))
        if words.isEmpty { continue }
        for t in tags {
            let sec = (Double(t.group(1) ?? "") ?? 0) * 60 + (Double(t.group(2) ?? "") ?? 0)
            out.append(LrcLine(seconds: sec, words: words, wordTimes: wt.count >= 2 ? wt : nil))
        }
    }
    return out.enumerated().sorted { a, b in
        a.element.seconds != b.element.seconds ? a.element.seconds < b.element.seconds : a.offset < b.offset
    }.map { $0.element }
}

/// Every run of space becomes one space.
func joinWS(_ s: String) -> String {
    var out: [UInt16] = []
    var inSpace = false
    for u in s.utf16 {
        if isJSSpace(u) {
            if !inSpace { out.append(32) }
            inSpace = true
        } else {
            out.append(u)
            inSpace = false
        }
    }
    return fromUnits(out)
}

/// Beats per minute from tap times (ms). Only the latest run counts: a pause of over 2 seconds starts again.
public func tapTempo(_ times: [Double]) -> Int {
    var run: [Double] = []
    for t in times {
        if let last = run.last, t - last > 2000 { run = [] }
        run.append(t)
    }
    run = Array(run.suffix(9))
    if run.count < 2 { return 0 }
    var gaps: [Double] = []
    for i in 1..<run.count { gaps.append(run[i] - run[i - 1]) }
    gaps.sort()
    let mid = gaps[gaps.count >> 1]
    let t = jsRound(60000 / mid)
    return t.isNaN ? 30 : safeInt(min(260, max(30, t)))
}

/// How many beats a stalled scheduler has fallen behind; they are skipped, not played in a burst.
public func beatsLate(_ late: Double, _ spb: Double) -> Int {
    late > 0.04 && spb > 0 ? safeInt(min(1e9, (late / spb).rounded(.up))) : 0
}

public let playCover = 0.6
public let playTime = 0.5

/// Whether a run counts as a play: auto-scroll carried the page most of the way and ran for a fair share of the time.
public func playCredited(end: Double = 0, cover: Double = 0, ms: Double = 0, expectedMs: Double = 0) -> Bool {
    if !(expectedMs > 0) || ms < playTime * expectedMs { return false }
    return end < 40 ? true : cover >= playCover * end
}
