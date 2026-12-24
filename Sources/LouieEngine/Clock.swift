import Foundation

// Time is passed in. Nothing in the engine reads the current time or the phone's time zone.
// Days are cut at local midnight in the zone given.

public let day: Double = 86_400_000

public struct Clock {
    /// Milliseconds since 1970, as JavaScript counts them.
    public var now: Double
    public var zone: TimeZone

    public init(now: Double, zone: TimeZone) {
        self.now = now
        self.zone = zone
    }

    func calendar() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// The local day of a moment, as "2026-12-20".
    public func dayKey(_ t: Double) -> String {
        guard t.isFinite else { return "NaN-NaN-NaN" }
        let c = calendar().dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: t / 1000))
        func pad(_ n: Int?) -> String {
            let v = n ?? 0
            return v < 10 ? "0\(v)" : "\(v)"
        }
        return "\(c.year ?? 0)-\(pad(c.month))-\(pad(c.day))"
    }
}

private let isoRe = Rx(#"^([+-]\d{6}|\d{4})(?:-(\d\d)(?:-(\d\d))?)?(?:T(\d\d):(\d\d)(?::(\d\d)(?:[.,](\d+))?)?(Z|[+-]\d\d:?\d\d)?)?$"#)

/// JavaScript `Date.parse` for the ISO forms the app writes. A date alone is UTC; a date and time with no
/// offset is local time in the zone given. Nil where JavaScript gives NaN.
func parseDate(_ text: String, _ zone: TimeZone) -> Double? {
    guard let m = isoRe.first(text), let ys = m.group(1), let y = Int(ys) else { return nil }
    let mo = Int(m.group(2) ?? "1") ?? 1
    let d = Int(m.group(3) ?? "1") ?? 1
    let hasTime = m.group(4) != nil
    let h = Int(m.group(4) ?? "0") ?? 0
    let mi = Int(m.group(5) ?? "0") ?? 0
    let s = Int(m.group(6) ?? "0") ?? 0
    var ms = 0
    if let frac = m.group(7) {
        let three = String((frac + "000").prefix(3))
        ms = Int(three) ?? 0
    }
    if mo < 1 || mo > 12 || d < 1 || d > 31 || h > 24 || mi > 59 || s > 59 { return nil }
    if h == 24 && (mi != 0 || s != 0 || ms != 0) { return nil }
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    var comps = DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s)
    var offsetMs: Double? = nil
    if let z = m.group(8) {
        if z == "Z" { offsetMs = 0 } else {
            let sign: Double = jsStartsWith(z, "-") ? -1 : 1
            let digits = Array(z.utf16.dropFirst()).filter { $0 != 58 }
            let hh = Double(fromUnits(digits.prefix(2))) ?? 0
            let mm = Double(fromUnits(digits.dropFirst(2))) ?? 0
            offsetMs = sign * (hh * 3_600_000 + mm * 60_000)
        }
    }
    let local = hasTime && offsetMs == nil
    var cal = utc
    if local { cal.timeZone = zone }
    guard let date = cal.date(from: comps) else { return nil }
    // reject a day that does not exist (February 30)
    comps = cal.dateComponents([.year, .month, .day], from: date)
    if comps.month != mo || comps.day != d { if !(h == 24) { return nil } }
    var t = date.timeIntervalSince1970 * 1000 + Double(ms)
    if let o = offsetMs { t -= o }
    return t.rounded()
}
