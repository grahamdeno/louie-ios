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

// MARK: Tuning a guitar

/// Cents from a note: negative is flat.
public func centsOff(_ freq: Double, _ note: String, _ a4: Double = 440) -> Double {
    1200 * log2(freq / noteFreq(note, a4))
}

/// Folds a reading that slipped an octave back onto the string being tuned (`index`), or onto any string (-1).
public func octaveFix(_ freq: Double, _ tuning: String = "standard", _ a4: Double = 440, _ index: Int = -1) -> Double {
    let notes = (tunings[tuning] ?? tunings["standard"])?.notes ?? []
    func near(_ f: Double) -> Double {
        if notes.indices.contains(index) { return abs(centsOff(f, notes[index], a4)) }
        return notes.map { abs(centsOff(f, $0, a4)) }.min() ?? 0
    }
    if near(freq) <= 60 { return freq }
    for f in [freq / 2, freq * 2] where near(f) <= 60 { return f }
    return freq
}

/// Listens to a guitar being tuned: turns short stretches of sound into a steady reading, a word of advice and a
/// string marked done once it has held its note. Ported from the web app's tuner.js. It touches no microphone.
public struct TunerEar {
    public enum Mode: String, CaseIterable { case acoustic, electric, chromatic }
    public enum Moment: Equatable { case inZone, stringDone(Int), allDone }

    public struct Reading: Equatable {
        /// The string (0 low E to 5 high e), or -1 in chromatic mode.
        public var index: Int
        public var note: String
        public var octave: Int
        public var cents: Int
        public var hz: Double
        public var good: Bool
        public var say: String
    }

    public var mode: Mode { didSet { quiet() } }
    public var tuning: String { didSet { again() } }
    public var guided: Bool { didSet { lock = -1; current = guided ? nextString : -1; quiet() } }
    public var a4: Double
    public private(set) var done = [Bool](repeating: false, count: 6)
    public private(set) var current: Int
    public private(set) var reading: Reading?
    /// How far each string had drifted when first heard.
    public private(set) var firstHeard = [Int?](repeating: nil, count: 6)
    public var finished: Bool { done.allSatisfy { $0 } }

    private var lock = -1
    private var hits: [Double] = []
    private var floor: Double?
    private var level = 0.0
    private var attackUntil = 0.0
    private var heardAt = 0.0
    private var shownIndex = -1
    private var shown: Double?
    private var pending: (key: String, n: Int)?
    private var holdSince: Double?
    private var chroma: (key: String, note: NoteReading, hz: Double)?

    public init(mode: Mode = .acoustic, tuning: String = "standard", guided: Bool = true, a4: Double = 440) {
        self.mode = mode
        self.tuning = tunings[tuning] == nil ? "standard" : tuning
        self.guided = guided
        self.a4 = min(450, max(430, a4.isFinite ? a4 : 440))
        current = guided ? 0 : -1
    }

    public var notes: [String] { (tunings[tuning] ?? tunings["standard"])?.notes ?? [] }

    /// A string's name on the headstock: the thin E is "e".
    public func name(_ i: Int) -> String {
        guard notes.indices.contains(i) else { return "" }
        func plain(_ n: String) -> String { String(n.prefix { !$0.isNumber && $0 != "-" }).replacingOccurrences(of: "b", with: "\u{266D}").replacingOccurrences(of: "#", with: "\u{266F}") }
        let n = plain(notes[i])
        return i == 5 && n == plain(notes[0]) ? n.lowercased() : n
    }

    /// The first string not yet in tune, or -1.
    private var nextString: Int { done.firstIndex(of: false) ?? -1 }

    /// Starts over: every string is to be tuned again.
    public mutating func again() {
        done = [Bool](repeating: false, count: 6)
        lock = -1
        current = guided ? 0 : -1
        quiet()
    }

    /// The player picked a string.
    public mutating func pick(_ i: Int) {
        guard (0..<6).contains(i) else { return }
        if guided {
            current = i
            done[i] = false
        } else {
            lock = lock == i ? -1 : i
            current = lock
        }
        quiet()
    }

    private mutating func quiet() {
        hits = []
        reading = nil
        shown = nil
        holdSince = nil
        pending = nil
        chroma = nil
    }

    /// Hears one stretch of sound (about 4,096 samples). `now` is in milliseconds.
    public mutating func hear(_ samples: [Float], sampleRate: Double, now: Double) -> [Moment] {
        guard !samples.isEmpty, sampleRate > 0 else { return [] }
        var sum = 0.0
        var count = 0.0
        for i in stride(from: 0, to: samples.count, by: 4) where samples[i].isFinite {
            sum += Double(samples[i]) * Double(samples[i])
            count += 1
        }
        let lvl = (sum / max(1, count)).squareRoot()
        // How loud the room is when nothing plays. It falls quickly and rises slowly, so a ringing string never counts as room.
        if let f = floor { floor = lvl < f ? f * 0.7 + lvl * 0.3 : f * 0.995 + min(lvl, f * 3) * 0.005 } else { floor = min(lvl, 0.004) }
        let sounding = now - heardAt < 400 && !hits.isEmpty
        let minRms = min(0.01, max(0.0007, (floor ?? 0) * (sounding ? 1.3 : 2)))
        // a pluck's first instant is noisy and sharp: skip it
        if lvl > max(minRms * 4, 0.006) && lvl > level * 2 { attackUntil = now + 35; hits = [] }
        level = lvl
        if now < attackUntil { return [] }
        var f = detectPitch(samples, sampleRate, minRms: minRms, clarity: sounding ? 0.5 : 0.4)
        let strings = notes
        let target = mode == .chromatic ? -1 : guided ? current : lock >= 0 ? lock : sounding ? current : -1
        if strings.indices.contains(target) {
            // look near the string being tuned too, and prefer that unless another string was clearly heard
            let hz = noteFreq(strings[target], a4)
            let near = detectPitch(samples, sampleRate, minRms: minRms, clarity: 0.6, range: (hz * 0.7, hz * 1.42))
            let other = f > 0 && abs(centsOff(f, strings[target], a4)) > 600
                && strings.indices.contains { $0 != target && abs(centsOff(f, strings[$0], a4)) < 50 }
            if near > 0 && !other { f = near }
        }
        guard f > 0, f.isFinite else {
            if now - heardAt > 2000 && !hits.isEmpty { quiet() }
            return []
        }
        heardAt = now
        if mode != .chromatic { f = octaveFix(f, tuning, a4, guided ? current : lock) }
        hits = Array(hits.suffix(2)) + [f]
        if hits.count == 1 { return [] }
        if hits.count == 2 && abs(1200 * log2(hits[0] / hits[1])) > 50 { hits = [f]; return [] }
        let steady = hits.sorted()[hits.count >> 1]
        if mode == .chromatic { readNote(steady); return [] }
        return readString(steady, now)
    }

    private mutating func readString(_ f: Double, _ now: Double) -> [Moment] {
        if finished { return [] }
        let strings = notes
        var i = guided ? current : lock >= 0 ? lock : nearestString(f, tuning, a4)?.index ?? -1
        guard strings.indices.contains(i) else { return [] }
        // another string takes over only after three readings in a row
        if !guided && lock < 0 && current >= 0 && i != current {
            pending = pending?.key == String(i) ? (String(i), (pending?.n ?? 0) + 1) : (String(i), 1)
            if (pending?.n ?? 0) < 3 { i = current }
        } else { pending = nil }
        let raw = centsOff(f, strings[i], a4)
        if i != shownIndex { shown = nil }
        shownIndex = i
        let eased: Double
        if let s = shown, abs(raw - s) <= 20 { eased = s * 0.55 + raw * 0.45 } else { eased = raw }
        shown = eased
        let cents = safeInt(jsRound(eased))
        if hits.count >= 3 && firstHeard[i] == nil { firstHeard[i] = cents }
        let advice = tuneAdvice(Double(cents))
        let good = advice.tone == "good"
        var out: [Moment] = []
        if good && reading?.good != true && !done[i] { out.append(.inZone) }
        if !guided && lock < 0 { current = i }
        let n = name(i)
        var say = good ? "\(n) is in tune \u{B7} hold it" : advice.tone == "off" ? "\(advice.say) the \(n) string" : advice.say
        if advice.tone == "far" {
            if let near = nearestString(f, tuning, a4), near.index != i, abs(near.cents) <= 50 {
                say = "That's the \(name(near.index)) string \u{B7} play \(n)"
            } else { say = "\(advice.say) (\(n) string)" }
        }
        reading = Reading(index: i, note: n, octave: Int(String(strings[i].last ?? "0")) ?? 0, cents: cents, hz: f, good: good, say: say)
        if abs(cents) > Int(Tune.slack) { holdSince = nil }
        guard good else { return out }
        if holdSince == nil { holdSince = now }
        guard let since = holdSince, now - since >= Tune.hold, !done[i] else { return out }
        done[i] = true
        quiet()
        if finished {
            current = -1
            out.append(.allDone)
        } else {
            out.append(.stringDone(done.filter { $0 }.count))
            if guided { current = nextString }
        }
        return out
    }

    private mutating func readNote(_ f: Double) {
        guard var n = nearestNote(f, a4) else { return }
        var key = n.name + String(n.octave)
        // near the edge between two notes, a new one shows only after three readings in a row
        if let c = chroma, key != c.key {
            pending = pending?.key == key ? (key, (pending?.n ?? 0) + 1) : (key, 1)
            if (pending?.n ?? 0) < 3 && abs(n.cents) > 35 {
                let away = safeInt(jsRound(1200 * log2(f / c.hz)))
                if abs(away) < 80 { n = NoteReading(name: c.note.name, octave: c.note.octave, cents: away); key = c.key }
            }
        } else { pending = nil }
        if chroma?.key != key { chroma = (key, n, f * pow(2, -Double(n.cents) / 1200)) }
        let a = abs(n.cents)
        let good = Double(a) <= Tune.good
        let say = good ? "In tune" : a <= 12 ? (n.cents < 0 ? "A little flat" : "A little sharp") : n.cents < 0 ? "Flat" : "Sharp"
        reading = Reading(index: -1, note: n.name.replacingOccurrences(of: "b", with: "\u{266D}").replacingOccurrences(of: "#", with: "\u{266F}"),
                          octave: n.octave, cents: n.cents, hz: f, good: good, say: say)
    }
}
