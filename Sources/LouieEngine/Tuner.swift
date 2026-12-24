import Foundation

// The tuner: note names, strings, advice, the meter, and the pitch of a sound (the YIN method).
// Ported from the web app's core.js (Louie 5.22.5).

public struct TuningInfo {
    public let name: String
    public let notes: [String]
}

public let tunings: [String: TuningInfo] = [
    "standard": TuningInfo(name: "Standard", notes: ["E2", "A2", "D3", "G3", "B3", "E4"]),
    "dropd": TuningInfo(name: "Drop D", notes: ["D2", "A2", "D3", "G3", "B3", "E4"]),
    "halfdown": TuningInfo(name: "Half step down", notes: ["Eb2", "Ab2", "Db3", "Gb3", "Bb3", "Eb4"]),
    "wholedown": TuningInfo(name: "Whole step down", notes: ["D2", "G2", "C3", "F3", "A3", "D4"]),
    "dadgad": TuningInfo(name: "DADGAD", notes: ["D2", "A2", "D3", "G3", "A3", "D4"]),
    "openg": TuningInfo(name: "Open G", notes: ["D2", "G2", "D3", "G3", "B3", "D4"]),
    "opend": TuningInfo(name: "Open D", notes: ["D2", "A2", "D3", "F#3", "A3", "D4"])
]

private let semi: [String: Int] = [
    "C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
    "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11
]
private let tunerNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
private let noteNameRe = Rx(#"^([A-G][#b]?)(-?\d)$"#)

func midiOf(_ n: String) -> Double {
    guard let m = noteNameRe.first(n), let name = m.group(1), let oct = Int(m.group(2) ?? ""), let s = semi[name] else { return Double.nan }
    return Double((oct + 1) * 12 + s)
}

public func noteFreq(_ n: String, _ a4: Double = 440) -> Double {
    a4 * pow(2, (midiOf(n) - 69) / 12)
}

public struct NoteReading: Equatable {
    public let name: String
    public let octave: Int
    public let cents: Int
}

/// The nearest note to a frequency; cents run from -50 to +50.
/// Nil for a frequency that is not finite or not above 0 (no pitch).
public func nearestNote(_ freq: Double, _ a4: Double = 440) -> NoteReading? {
    guard freq.isFinite, freq > 0, a4.isFinite, a4 > 0 else { return nil }
    let midi = 69 + 12 * log2(freq / a4)
    let r = jsRound(midi)
    let ri = safeInt(r)
    return NoteReading(
        name: tunerNames[((ri % 12) + 12) % 12],
        octave: safeInt((r / 12).rounded(.down)) - 1,
        cents: safeInt(jsRound((midi - r) * 100))
    )
}

public struct StringReading: Equatable {
    public let index: Int
    public let note: String
    public let cents: Int
}

/// Which string of the tuning a frequency is closest to, and how far off in cents.
/// Nil for a frequency that is not finite or not above 0 (no pitch).
public func nearestString(_ freq: Double, _ tuning: String = "standard", _ a4: Double = 440) -> StringReading? {
    guard freq.isFinite, freq > 0, a4.isFinite, a4 > 0 else { return nil }
    let notes = (tunings[tuning] ?? tunings["standard"]!).notes
    var best = 0
    var bestC = Double.infinity
    for (i, n) in notes.enumerated() {
        let c = 1200 * log2(freq / noteFreq(n, a4))
        if abs(c) < abs(bestC) { best = i; bestC = c }
    }
    return StringReading(index: best, note: notes[best], cents: safeInt(jsRound(bestC)))
}

public enum Tune {
    public static let good = 3.0
    public static let slack = 5.0
    public static let far = 50.0
    public static let hold = 800.0
}

public struct Advice: Equatable {
    public let say: String
    public let tone: String
}

public func tuneAdvice(_ cents: Double) -> Advice {
    let a = abs(cents)
    let flat = cents < 0
    if a <= Tune.good { return Advice(say: "In tune", tone: "good") }
    if a > Tune.far { return Advice(say: flat ? "Way low: tighten" : "Way high: loosen", tone: "far") }
    if a <= 12 { return Advice(say: flat ? "Almost \u{B7} tighten slowly" : "Almost \u{B7} loosen slowly", tone: "close") }
    return Advice(say: flat ? "Tighten" : "Loosen", tone: "off")
}

/// Where the tuner's marker sits, as a percent across the meter.
public func meterPos(_ cents: Double) -> Double {
    let sign: Double = cents > 0 ? 1 : (cents < 0 ? -1 : 0)
    return 50 + sign * pow(min(abs(cents), 50) / 50, 0.6) * 45
}

/// Pitch of a mono buffer (the YIN method); -1 when it is too quiet or unclear.
/// The buffer holds 32-bit samples and the sums are kept in 32 bits where the web app keeps them there,
/// so the same sound gives the same pitch.
public func detectPitch(_ buf: [Float], _ sampleRate: Double, minRms: Double = 0.01, clarity: Double = 0.35, range: (Double, Double)? = nil) -> Double {
    let n = buf.count
    guard n > 0, sampleRate.isFinite, sampleRate > 0, sampleRate < 1e7 else { return -1 }
    var rms = 0.0
    for i in 0..<n { let v = Double(buf[i]); rms += v * v }
    if (rms / Double(n)).squareRoot() < minRms { return -1 }
    let minLag = max(2, safeInt((sampleRate / (range?.1 ?? 1000)).rounded(.down)))
    let maxLag = min(safeInt((sampleRate / (range?.0 ?? 60)).rounded(.up)), (n >> 1) - 2)
    let W = n - maxLag - 2
    var d = [Float](repeating: 0, count: maxLag + 2)
    if maxLag >= 1 {
        for lag in 1...(maxLag + 1) {
            var s = 0.0
            for i in 0..<max(W, 0) {
                let x = Double(buf[i]) - Double(buf[i + lag])
                s += x * x
            }
            d[lag] = Float(s)
        }
    }
    var cm = [Float](repeating: 0, count: maxLag + 2)
    cm[0] = 1
    var run = 0.0
    if maxLag >= 1 {
        for lag in 1...(maxLag + 1) {
            run += Double(d[lag])
            cm[lag] = run != 0 ? Float(Double(d[lag]) * Double(lag) / run) : 1
        }
    }
    var tau = -1
    var lag = minLag
    while lag <= maxLag {
        if Double(cm[lag]) < 0.12 {
            while lag + 1 <= maxLag && cm[lag + 1] < cm[lag] { lag += 1 }
            tau = lag
            break
        }
        lag += 1
    }
    if tau < 0 {
        var best = 1.0
        var l = minLag
        while l <= maxLag {
            if Double(cm[l]) < best { best = Double(cm[l]); tau = l }
            l += 1
        }
        if best > clarity { return -1 }
    }
    if tau < 1 || tau + 1 >= cm.count { return -1 }
    let a = Double(cm[tau - 1])
    let b = Double(cm[tau])
    let c = Double(cm[tau + 1])
    let den = a - 2 * b + c
    let shift = den != 0 ? (a - c) / (2 * den) : 0
    return sampleRate / (Double(tau) + shift)
}
