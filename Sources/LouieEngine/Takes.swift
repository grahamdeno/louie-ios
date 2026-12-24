import Foundation

// The guitar recorder's list of takes, and sound files. Ported from the web app's core/booth.js (Louie 5.22.5).

/// One take to record: a chord held, or two chords switched back and forth.
public struct TakeStep: Equatable, Identifiable {
    public let id: String
    public let chords: [String]
    public let take: Int
    public let of: Int
    /// "stand" or "table": where the phone sits.
    public let place: String
    /// "pick" or "thumb".
    public let strum: String
    public let seconds: Double
}

private let boothChords = ["Am", "C", "D", "Em", "F", "G", "A", "E", "Dm", "Cadd9", "Bm"]

/// The 42 takes, grouped so the phone moves once and the pick goes down once. The ids match the web app's.
public let takeList: [TakeStep] = {
    func chord(_ c: String, _ n: Int) -> TakeStep {
        TakeStep(id: "c:\(c):\(n)", chords: [c], take: n, of: 3, place: n == 3 ? "table" : "stand", strum: "pick", seconds: 10)
    }
    var out = boothChords.flatMap { [chord($0, 1), chord($0, 2)] }
    out += [("G", "C"), ("C", "Am"), ("Em", "G"), ("D", "A"), ("Am", "C")].map {
        TakeStep(id: "s:\($0)-\($1)", chords: [$0, $1], take: 1, of: 1, place: "stand", strum: "pick", seconds: 30)
    }
    out += boothChords.map { chord($0, 3) }
    out += ["Am", "C", "G"].map { TakeStep(id: "t:\($0)", chords: [$0], take: 1, of: 1, place: "stand", strum: "thumb", seconds: 10) }
    out.append(TakeStep(id: "ts:G-C", chords: ["G", "C"], take: 1, of: 1, place: "stand", strum: "thumb", seconds: 30))
    return out
}()

/// What to play for a take, in plain words.
public func takeSteps(_ s: TakeStep) -> String {
    let secs = Int(s.seconds)
    if s.chords.count == 1 {
        return "Hold \(s.chords[0]) and strum it every second or two, like you're playing a song. I'll count you in and stop by myself after \(secs) seconds."
    }
    return "Switch between \(s.chords[0]) and \(s.chords[1]), back and forth, at your own pace: strum each one once or twice, then change. I'll count you in and stop after \(secs) seconds."
}

/// Where the phone goes and what to strum with.
public func takeSetup(_ s: TakeStep) -> String {
    (s.place == "table" ? "Phone flat on the table" : "Phone on its stand") + ", " + (s.strum == "thumb" ? "thumb, no pick" : "with a pick")
}

/// A take's file name, without its ending: "2026-12-24-G-to-C-k3x9".
public func takeFileName(_ s: TakeStep, id: String, day: String) -> String {
    let what = s.chords.map { c in String(c.replacingOccurrences(of: "#", with: "s").filter { $0.isLetter || $0.isNumber }) }.joined(separator: "-to-")
    return "\(day)-\(what)-\(id)"
}

/// Sound as a 16-bit mono WAV file.
public func wavFile(_ samples: [Float], rate: Int) -> Data {
    var d = Data(capacity: 44 + samples.count * 2)
    func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    d.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + samples.count * 2)); d.append(contentsOf: Array("WAVEfmt ".utf8))
    put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
    d.append(contentsOf: Array("data".utf8)); put(UInt32(samples.count * 2))
    for s in samples {
        let v = s.isFinite ? max(-1, min(1, s)) : 0
        put(Int16(v < 0 ? v * 32768 : v * 32767))
    }
    return d
}

/// Fewer samples a second, averaging what falls into each new one.
public func downsample(_ x: [Float], from: Double, to: Double) -> [Float] {
    guard from > to, to > 0 else { return x }
    let k = from / to
    return (0..<Int(Double(x.count) / k + 1e-6)).map { i in
        let a = Int(Double(i) * k)
        let b = max(a + 1, min(x.count, Int(Double(i + 1) * k)))
        return x[a..<min(b, x.count)].reduce(0, +) / Float(b - a)
    }
}

// MARK: How late a click is heard

/// Finds each click in a recording. `clicks` are the seconds, from the recording's start, when each click was sent to the
/// speaker. Answers how much later each was heard, leaving out clicks that never rose clearly above the room.
public func clickDelays(_ x: [Float], rate: Double, clicks: [Double], longest: Double = 0.4) -> [Double] {
    guard rate > 0 else { return [] }
    let step = max(1, Int(rate / 1000))
    func level(_ from: Int, _ to: Int) -> Float {
        let a = max(0, from)
        let b = min(x.count, to)
        return a < b ? x[a..<b].reduce(0) { max($0, abs($1)) } : 0
    }
    return clicks.compactMap { c in
        let start = Int(c * rate)
        let end = min(x.count, start + Int(longest * rate))
        guard start >= 0, start < end else { return nil }
        let room = level(start - Int(0.05 * rate), start)
        let peak = level(start, end)
        guard peak > 0.003, peak > room * 4 else { return nil }
        // the click begins where it first passes a quarter of its height
        var i = start
        while i < end {
            if level(i, i + step) > max(peak * 0.25, room * 2) { return Double(i - start) / rate }
            i += step
        }
        return nil
    }
}

/// The middle value, and how far the readings spread from it (the widest).
public func middleAndSpread(_ v: [Double]) -> (middle: Double, spread: Double)? {
    guard !v.isEmpty else { return nil }
    let s = v.sorted()
    let m = s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    return (m, max(m - s[0], s[s.count - 1] - m))
}
