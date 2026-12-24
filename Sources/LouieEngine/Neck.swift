import Foundation

// Which chord is it? Folding a sound into the twelve note names and judging how much of it a chord's notes hold.
// Ported from the web app's core/neck.js (Louie 5.22.5).

/// How much of a strum must sit in a chord's notes for the chord to count as heard.
public let chordFit = 0.55
/// How much of the sound a bigger chord's extra notes need before it beats the smaller chord inside it.
public let chordExtra = 0.12

/// What each string should sound like for a chord: a frequency, or 0 for a string left out.
func chordTargets(_ name: String, tuning: String = "standard", a4: Double = 440) -> [Double]? {
    guard let sh = chordShape(name) else { return nil }
    let notes = (tunings[tuning] ?? tunings["standard"]!).notes
    return sh.frets.enumerated().map { (i, f) in
        f < 0 ? 0 : noteFreq(notes[i], a4) * pow(2, Double(f) / 12)
    }
}

/// The note names (0 = C) a chord uses, in the order its strings give them; nil for a chord with no shape.
public func chordNotes(_ name: String) -> [Int]? {
    guard let t = chordTargets(name) else { return nil }
    var out: [Int] = []
    for hz in t where hz > 0 {
        let pc = ((safeInt(jsRound(12 * log2(hz / 440))) + 9) % 12 + 12) % 12
        if !out.contains(pc) { out.append(pc) }
    }
    return out.isEmpty ? nil : out
}

/// Folds a spectrum (dB per bin, as an analyser gives it) into the 12 note names, C to B, from the guitar's
/// range (70 Hz to 1.3 kHz); nil when it is silent.
public func chromaOf(_ db: [Double], _ sampleRate: Double, _ fftSize: Double) -> [Double]? {
    var out = [Double](repeating: 0, count: 12)
    let step = sampleRate / fftSize
    var total = 0.0
    guard step.isFinite, step > 0 else { return nil }
    var i = max(1, safeInt((70 / step).rounded(.down)))
    while i < db.count && Double(i) * step <= 1300 {
        defer { i += 1 }
        let m = pow(10, db[i] / 20)
        if !(m > 1e-6) { continue }
        let pc = ((safeInt(jsRound(12 * log2(Double(i) * step / 440))) + 9) % 12 + 12) % 12
        out[pc] += m * m
        total += m * m
    }
    return total > 1e-9 ? out.map { $0 / total } : nil
}

/// How much of the sound is in the notes of a chord, 0 to 1; nil for a chord without a shape or no sound.
public func strumFit(_ chroma: [Double]?, _ name: String) -> Double? {
    guard let pcs = chordNotes(name), let chroma = chroma else { return nil }
    var share = 0.0
    for pc in pcs { share += chroma[pc] }
    return share
}

/// How far chord `name` is ahead of chord `rival` in a sound, judged only on the notes that tell them apart.
/// Above 0, `name` wins. Nil when the two are made of the same notes.
public func chordLead(_ chroma: [Double]?, _ name: String, _ rival: String) -> Double? {
    guard let a = chordNotes(name), let b = chordNotes(rival), let chroma = chroma else { return nil }
    var own = 0.0
    var theirs = 0.0
    var nOwn = 0
    var nTheirs = 0
    for p in a where !b.contains(p) { own += chroma[p]; nOwn += 1 }
    for p in b where !a.contains(p) { theirs += chroma[p]; nTheirs += 1 }
    if nOwn == 0 && nTheirs == 0 { return nil }
    if nOwn == 0 { return chordExtra - theirs }
    if nTheirs == 0 { return own - chordExtra }
    return own - theirs
}

/// The smallest lead of `name` over every chord in `rivals` (infinity with none to beat), and which chord was closest.
public func chordLeadOver(_ chroma: [Double]?, _ name: String, _ rivals: [String]) -> (lead: Double, by: String) {
    var lead = Double.infinity
    var by = ""
    for r in rivals where !r.isEmpty && r != name {
        if let l = chordLead(chroma, name, r), l < lead { lead = l; by = r }
    }
    return (lead, by)
}
