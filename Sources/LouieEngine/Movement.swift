import Foundation

// How the song page moves while a song plays: the count-in, the timer or the recording's clock, a hand on the page,
// a practiced section going around, and the end of the song. Ported from the web app's app.js (Louie 5.22.5).
// It draws nothing and plays nothing: the app gives it the time and the page's place, and does what it answers.

/// Everything about a song that decides its pace.
public struct SongPace: Equatable {
    /// The song's length in seconds: the page crosses the sheet in this time.
    public var length: Double
    /// Set for the older 1x style: the page moves at this many points a second instead.
    public var fixedSpeed: Double?
    public var bpm: Double
    public var beats: Int
    /// Practice speed, 0.5 to 1.
    public var rate: Double
    public var loop: Loop?
    /// The beat slows with the page when the length was set longer than the recording.
    public var beatPace: Double
    public var recording: Recording?

    public struct Loop: Equatable {
        public var first: Int
        public var last: Int
        /// Start at 80% and add 5% each time around.
        public var build: Bool
        public init(first: Int, last: Int, build: Bool = false) { self.first = first; self.last = last; self.build = build }
    }

    public struct Recording: Equatable {
        public var length: Double
        public var timed: [TimedRow]
        /// The player's own marks.
        public var syncs: [Mark]
        public init(length: Double, timed: [TimedRow] = [], syncs: [Mark] = []) { self.length = length; self.timed = timed; self.syncs = syncs }
    }

    public init(length: Double = 210, fixedSpeed: Double? = nil, bpm: Double = 90, beats: Int = 4, rate: Double = 1,
                loop: Loop? = nil, beatPace: Double = 1, recording: Recording? = nil) {
        self.length = length; self.fixedSpeed = fixedSpeed; self.bpm = bpm; self.beats = beats; self.rate = rate
        self.loop = loop; self.beatPace = beatPace; self.recording = recording
    }

    /// The pace of a stored song. A recording's pace is used only when one is playing.
    public init(song: Json, settings: Json, withRecording: Bool = false) {
        func num(_ v: Json?) -> Double { let n = v?.numberValue ?? 0; return n.isFinite ? max(0, n) : 0 }
        let duration = num(song["duration"])
        let start = num(settings["startLength"])
        let length = duration > 0 ? duration : start > 0 ? start : 210
        let listen = num(song["listen"]?["length"])
        let kept = num(song["recLength"])
        let recorded = listen > 0 ? listen : kept > 0 ? kept : song["durationSet"]?.boolValue == true ? 0 : duration
        let byLength = settings["speedMode"]?.stringValue != "multiplier"
        let practicing = song["practice"]?["on"]?.boolValue ?? (song["status"]?.stringValue == "learning")
        let rate = num(song["practice"]?["rate"])
        let bpm = num(song["bpm"])
        let beats = num(song["beats"])
        self.init(length: length, fixedSpeed: byLength ? nil : num(song["speed"]) * 0.6,
                  bpm: bpm > 0 ? bpm : 90, beats: beats >= 1 && beats <= 32 ? Int(beats) : 4,
                  rate: practicing ? min(1, max(0.5, rate > 0 ? rate : 1)) : 1)
        if practicing, let l = song["loop"], let a = l["a"]?.intValue, let b = l["b"]?.intValue, a >= 0, b >= a {
            loop = Loop(first: a, last: b, build: l["build"]?.boolValue == true)
        }
        if byLength && recorded > 0 { beatPace = min(1.5, max(0.5, recorded / length)) }
        if withRecording {
            let words = song["timed"]?["w"]
            let timed: [TimedRow] = (song["timed"]?["at"]?.arrayValue ?? []).compactMap { x in
                guard let row = x[0]?.intValue, row >= 0, let sec = x[1]?.numberValue, sec.isFinite else { return nil }
                return TimedRow(row: row, seconds: sec, words: words?[String(row)]?.arrayValue?.compactMap { $0.numberValue })
            }
            recording = Recording(length: recorded > 0 ? recorded : length, timed: timed, syncs: cleanSyncs(song["syncs"]))
        }
    }
}

/// What the app should do after a tick.
public enum PageEvent: Equatable {
    /// A count-in beat, from 1.
    case count(Int)
    /// The count-in is over and the page starts to move: start the metronome.
    case started
    /// The section goes around again. The page is back at its first line.
    case around(pass: Int)
    /// The song was played far enough to count as a play.
    case played
    /// The song is over and the page has stopped.
    case finished
    /// Move the recording to this second.
    case seek(Double)
    /// The player corrected the page while the recording played: keep these marks with the song.
    case marks([Mark])
}

/// The moving page. Times are milliseconds on any steady clock.
public final class PageMover {
    public var page: PageLayout
    public var pace: SongPace
    public private(set) var playing = false
    /// The number showing in the count-in, or nil.
    public private(set) var counting: Int?
    /// Whether this play begins with a count-in, or is in one now.
    public var countsIn: Bool { countFrom != nil }
    /// Times the practiced section has gone around since Play.
    public private(set) var pass = 0

    private var countFrom: Double?
    private var last: Double?
    private var carry = 0.0
    // a hand on the page, or the page's own glide: the song waits
    private var touching = false
    private var holdUntil: Double?
    private var handFrom: Double?
    // following a recording
    private var clockSeen = -1.0
    private var clockAt = 0.0
    private var seekTo: Double?
    private var seekUntil = 0.0
    // what a play is judged on
    private var cover = 0.0
    private var ran = 0.0
    private var credited = false
    private var endSince: Double?
    private var loopEndSince: Double?
    private var trail: [(t: Double, y: Double)] = []

    public init(page: PageLayout, pace: SongPace) { self.page = page; self.pace = pace }

    /// The speed of this time around: the practice speed, and Build up's.
    public var speed: Double {
        pace.rate * (pace.loop?.build == true ? min(1, 0.8 + 0.05 * Double(pass)) : 1)
    }

    /// Seconds from one beat to the next at the pace the song plays now.
    public var beatSeconds: Double { 60 / (max(1, pace.bpm) * speed * pace.beatPace) }

    public var pointsPerSecond: Double {
        if let s = pace.fixedSpeed { return s }
        return max(4, page.range / max(1, pace.length))
    }

    /// Begins to play from where the page is. Returns a place to glide to first, when playing starts at a chosen row
    /// or the practiced section is off the reading line.
    @discardableResult
    public func start(at now: Double, scrollY: Double, countIn: Bool, fromRow: Int? = nil) -> Double? {
        let first = page.rows.firstIndex { $0.played }
        let atTop = first.map { page.bottom($0, scrollY) > 0 && page.top($0, scrollY) < page.screen } ?? true
        playing = true
        last = nil
        carry = 0
        endSince = nil
        loopEndSince = nil
        pass = 0
        trail = []
        touching = false
        holdUntil = nil
        handFrom = nil
        clockSeen = -1
        seekTo = nil
        if credited { cover = 0; ran = 0; credited = false }
        var target: Int?
        if let l = loopRows {
            if page.top(l.first, scrollY) > page.line + 4 || page.bottom(l.last, scrollY) < page.line { target = l.first }
        } else {
            target = fromRow
        }
        countFrom = countIn && atTop ? now : nil
        counting = nil
        guard let row = target, page.rows.indices.contains(row) else { return nil }
        holdUntil = now + 800
        return page.scroll(toRow: row)
    }

    public func stop() {
        playing = false
        counting = nil
        countFrom = nil
        touching = false
        holdUntil = nil
        handFrom = nil
    }

    /// Another song is on the page: what was played so far doesn't count toward it.
    public func forgetRun() { cover = 0; ran = 0; credited = false }

    /// Where the page was a moment before the app was left, since the swipe away starts before the app hears of it.
    public func placeBeforeLeaving(now: Double) -> Double? { trail.last { $0.t <= now - 700 }?.y }

    // MARK: A hand on the page

    public func handDown(scrollY: Double) {
        if !touching && holdUntil == nil { handFrom = scrollY }
        touching = true
    }

    public func handUp(now: Double) {
        touching = false
        holdUntil = now + 180
    }

    /// The page is still gliding after the hand let go.
    public func handGliding(now: Double) {
        if !touching && holdUntil != nil { holdUntil = now + 180 }
    }

    /// The place in the recording for a place on the page.
    public func recordingSecond(forScroll y: Double) -> Double? {
        pace.recording.map { syncSeconds(marks, y / max(1, page.range), $0.length) }
    }

    // MARK: Each frame

    /// Moves the page on. Give it the time, where the page is, and the recording's second when one plays.
    public func tick(now: Double, scrollY: Double, clock: Double? = nil) -> (scrollY: Double, events: [PageEvent]) {
        var events: [PageEvent] = []
        guard playing else { return (scrollY, events) }
        if countFrom != nil {
            count(now, &events)
            if countFrom != nil { return (scrollY, events) }
        }
        trail.append((now, scrollY))
        while trail.count > 2 && trail[0].t < now - 2000 { trail.removeFirst() }
        if last == nil { events.append(.started) }
        release(now, scrollY, clock, &events)
        guard let before = last, !touching, holdUntil == nil else {
            last = now
            return (scrollY, events)
        }
        last = now
        // a long gap (the phone was busy) is time that passed, but not all of it was played
        ran += min(250, now - before)
        var y = scrollY
        if let back = around(now, y, clock, &events) { return (back, events) }
        let moved = step(now, before, y, clock)
        y = min(max(0, y + moved), max(y, page.limit))
        cover += moved
        end(now, y, &events)
        return (y, events)
    }

    private func count(_ now: Double, _ events: inout [PageEvent]) {
        guard let from = countFrom else { return }
        let beat = beatSeconds * 1000
        let gone = now - from
        let target = min(pace.beats, safeInt((gone / beat).rounded(.down)) + 1)
        while (counting ?? 0) < target {
            counting = (counting ?? 0) + 1
            events.append(.count(counting ?? 0))
        }
        if gone >= Double(pace.beats) * beat {
            counting = nil
            countFrom = nil
        }
    }

    /// The hand has let go for long enough: work out what it meant, and carry on.
    private func release(_ now: Double, _ y: Double, _ clock: Double?, _ events: inout [PageEvent]) {
        guard !touching, let until = holdUntil, now >= until else { return }
        holdUntil = nil
        defer { handFrom = nil }
        guard let from = handFrom, let clock = clock, let rec = pace.recording else { return }
        switch handMove(y0: from, y1: y, musicY: musicY(clock), screen: page.screen) {
        case "mark":
            pace.recording?.syncs = addSync(rec.syncs, y / max(1, page.range), clock, rec.length)
            events.append(.marks(pace.recording?.syncs ?? []))
        case "jump":
            seek(recordingSecond(forScroll: y) ?? clock, now, &events)
        default: break
        }
    }

    private func seek(_ second: Double, _ now: Double, _ events: inout [PageEvent]) {
        seekTo = second
        seekUntil = now + 3000
        clockSeen = -1
        events.append(.seek(second))
    }

    private var loopRows: SongPace.Loop? {
        guard let l = pace.loop, page.rows.indices.contains(l.first), page.rows.indices.contains(l.last) else { return nil }
        return l
    }

    /// When the section's last line has passed the reading line, back to its first.
    private func around(_ now: Double, _ y: Double, _ clock: Double?, _ events: inout [PageEvent]) -> Double? {
        guard let l = loopRows else { return nil }
        // the song's very last line may not get past the reading line; give it a few seconds at the bottom
        let stuck = y >= page.limit - 2
        if !stuck { loopEndSince = nil } else if loopEndSince == nil { loopEndSince = now }
        let waited = loopEndSince.map { now - $0 > 3000 } ?? false
        if page.bottom(l.last, y) > page.line - 4 && !waited { return nil }
        loopEndSince = nil
        pass += 1
        holdUntil = now + 180
        let back = page.scroll(toRow: l.first)
        events.append(.around(pass: pass))
        if clock != nil, let sec = recordingSecond(forScroll: back) { seek(sec, now, &events) }
        return back
    }

    /// The whole points to move in this frame.
    private func step(_ now: Double, _ before: Double, _ y: Double, _ clock: Double?) -> Double {
        guard let clock = clock, pace.recording != nil else {
            carry += (now - before) / 1000 * pointsPerSecond * speed
            let px = carry.rounded(.down)
            carry -= px
            return px
        }
        carry = 0
        if let target = seekTo {
            // just moved the recording: wait for it to arrive before following it again
            if abs(clock - target) >= 2 && now <= seekUntil { return 0 }
            seekTo = nil
        }
        // the clock moves in steps: fill in between
        if clock != clockSeen { clockSeen = clock; clockAt = now }
        let diff = musicY(clock + (now - clockAt) / 1000) - y
        return abs(diff) > page.screen ? jsRound(diff) : jsRound(diff * 0.25)
    }

    private var marks: [Mark] {
        guard let rec = pace.recording else { return [] }
        let range = max(1, page.range)
        let auto: [Mark] = rec.timed.compactMap { page.rows.indices.contains($0.row) ? [page.scroll(toRow: $0.row) / range, $0.seconds] : nil }
        return mergeSyncs(auto, rec.syncs)
    }

    private func musicY(_ second: Double) -> Double {
        syncWhere(marks, second, pace.recording?.length ?? pace.length) * page.range
    }

    /// The last line has reached the reading line: count the play, wait a few seconds, then stop.
    private func end(_ now: Double, _ y: Double, _ events: inout [PageEvent]) {
        guard pace.loop == nil || loopRows == nil, let end = page.endScroll, y >= end - 2 else { endSince = nil; return }
        let expected = (end < 40 ? pace.length : end / (pointsPerSecond * speed)) * 1000
        if !credited && playCredited(end: end, cover: cover, ms: ran, expectedMs: expected) {
            credited = true
            events.append(.played)
        }
        // a sheet that fits the screen has only the clock to go by, so it plays on until it counts
        guard credited || end >= 40 else { return }
        if endSince == nil { endSince = now }
        if let since = endSince, now - since > 4000 {
            stop()
            events.append(.finished)
        }
    }
}
