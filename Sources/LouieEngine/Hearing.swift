import Foundation

// Hearing a strummed chord: a window of sound becomes a spectrum, the spectrum becomes the twelve note names.
// The Fourier transform is written here in Swift (no Accelerate, so it runs on Linux too).
// Ported from the web app's tools/hearing/measure.mjs and core/neck.js (Louie 5.22.5).

/// An in-place Fourier transform; the length must be a power of two.
public func fft(_ re: inout [Double], _ im: inout [Double]) {
    let n = re.count
    var j = 0
    if n > 1 {
        for i in 1..<n {
            var bit = n >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j {
                re.swapAt(i, j)
                im.swapAt(i, j)
            }
        }
    }
    var len = 2
    while len <= n {
        let a = -2 * Double.pi / Double(len)
        let wr = cos(a)
        let wi = sin(a)
        var i = 0
        while i < n {
            var cr = 1.0
            var ci = 0.0
            for k in 0..<(len / 2) {
                let ur = re[i + k]
                let ui = im[i + k]
                let hr = re[i + k + len / 2]
                let hi = im[i + k + len / 2]
                let vr = hr * cr - hi * ci
                let vi = hr * ci + hi * cr
                re[i + k] = ur + vr
                im[i + k] = ui + vi
                re[i + k + len / 2] = ur - vr
                im[i + k + len / 2] = ui - vi
                let t = cr * wr - ci * wi
                ci = cr * wi + ci * wr
                cr = t
            }
            i += len
        }
        len <<= 1
    }
}

/// The window the hearing reads: 16384 samples.
public let hearWindow = 16384

/// Every 50 ms, the note shares (C to B) of the loud enough windows in a recording.
/// A window counts when the level at its end is above 0.004 and above a tenth of the loudest.
public func hearingFrames(_ x: [Float], sampleRate: Double) -> [[Double]] {
    let n = hearWindow
    guard sampleRate.isFinite, sampleRate > 0, sampleRate < 1e7 else { return [] }
    let hop = max(1, safeInt(jsRound(sampleRate * 0.05)))
    var starts: [(i: Int, r: Double)] = []
    var peak = 0.0
    var i = 0
    while i + n <= x.count {
        var r = 0.0
        for k in (i + n - 1024)..<(i + n) { let v = Double(x[k]); r += v * v }
        r = (r / 1024).squareRoot()
        peak = Swift.max(peak, r)
        starts.append((i, r))
        i += hop
    }
    let floor = Swift.max(0.004, peak * 0.1)
    var out: [[Double]] = []
    for f in starts where f.r > floor {
        var re = [Double](repeating: 0, count: n)
        var im = [Double](repeating: 0, count: n)
        for k in 0..<n {
            let w = 0.42 - 0.5 * cos(2 * Double.pi * Double(k) / Double(n)) + 0.08 * cos(4 * Double.pi * Double(k) / Double(n))
            re[k] = Double(x[f.i + k]) * w
        }
        fft(&re, &im)
        var db = [Double](repeating: 0, count: n / 2)
        for k in 0..<(n / 2) {
            // the web app keeps the spectrum in 32 bits
            db[k] = Double(Float(20 * log10(hypot(re[k], im[k]) / Double(n) + 1e-12)))
        }
        if let c = chromaOf(db, sampleRate, Double(n)) { out.append(c) }
    }
    return out
}
