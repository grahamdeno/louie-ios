import XCTest
import LouieEngine

// The song page's movement, held to twelve runs recorded from the web app (answers/page.json).

/// A stand-in for the recording's player, as the web runs had one.
private struct Player {
    var at = 0.0
    var since = 0.0
    var on = false
    var held = false
    func second(_ now: Double) -> Double { on && !held ? at + (now - since) / 1000 : at }
    mutating func play(_ now: Double) { since = now; on = true }
    mutating func pause(_ now: Double) { at = second(now); on = false }
    mutating func seek(_ s: Double, _ now: Double) { at = s; since = now }
    mutating func hold(_ h: Bool, _ now: Double) { at = second(now); since = now; held = h }
}

final class PageMovementTests: XCTestCase {
    // Two sizes the web page takes on only while a song plays, so the recorded layout doesn't have them. Both were
    // measured on the same page as the answers.
    /// The note under a song played through ("Played through for the first time").
    private let noteHeight = 46.0
    /// The row being played is bolder and grows by this much, which moves the bottom of a practiced section's last row.
    private let playedRowGrows = 9.5

    func testTwelveRecordedRuns() throws {
        let url = repoRoot.appendingPathComponent("answers/page.json")
        let file = try Json.parse(String(contentsOf: url, encoding: .utf8))
        XCTAssertEqual(file["readAt"]?.numberValue, readAt)
        let cases = file["cases"]?.arrayValue ?? []
        XCTAssertEqual(cases.count, 12)
        // the same layouts before they were rounded to a tenth: a tenth is enough to move the page by a whole point
        let fine = try Json.parse(String(contentsOf: repoRoot.appendingPathComponent("answers/page-layout.json"), encoding: .utf8))
        for (c, exact) in zip(cases, fine["cases"]?.arrayValue ?? []) {
            XCTAssertEqual(c["id"], exact["id"])
            try hold(c, exact)
        }
    }

    private func hold(_ c: Json, _ exact: Json) throws {
        let id = c["id"]?.stringValue ?? "?"
        let song = c["song"] ?? .null
        let recorded = song["listen"] != nil
        var full = song.objectValue ?? [:]
        if recorded { full["timed"] = .object(["at": c["timed"] ?? .null]) }
        let l = c["layout"] ?? .null
        func num(_ j: Json?, _ k: String) -> Double { j?[k]?.numberValue ?? .nan }

        // the words and chords come from the engine's own reading of the sheet; only the places are the recording's
        let blocks = parseBlocks(song["body"]?.stringValue ?? "")
        let chords = chordsOnSheet(blocks)
        let webRows = l["rows"]?.arrayValue ?? []
        let webChords = l["chords"]?.arrayValue ?? []
        XCTAssertEqual(blocks.count, webRows.count, id)
        XCTAssertEqual(chords.map { $0.name }, webChords.map { $0["name"]?.stringValue ?? "" }, id)
        func same(_ a: Json?, _ rounded: Double) -> Double {
            let v = a?.numberValue ?? .nan
            XCTAssertEqual(v, rounded, accuracy: 0.0501, id)
            return v
        }
        let rows = blocks.indices.map { i -> PageLayout.Row in
            var name: String?
            if case .section(let t) = blocks[i] { name = t }
            let e = exact["rows"]?[i]
            return PageLayout.Row(y: same(e?[0], num(webRows[i], "y")), height: same(e?[1], num(webRows[i], "h")),
                                  played: isPlayedRow(blocks[i]), section: name)
        }
        var page = PageLayout(screen: l["screen"]?[1]?.numberValue ?? 0, sheetTop: same(exact["sheetTop"], num(l, "sheetTop")), rows: rows,
                              chords: chords.indices.map {
                                  PageLayout.Chord(name: chords[$0].name, row: chords[$0].row, at: same(exact["chords"]?[$0], num(webChords[$0], "at")))
                              })
        for (a, b) in zip(chords, webChords) { XCTAssertEqual(rows[a.row].y, num(b, "y"), accuracy: 0.0501, id) }

        let pace = SongPace(song: .object(full), settings: .object([:]), withRecording: recorded)
        // the web page's own scroll limit: it adds room under the last line when the page runs out
        var room = 0.0
        var note = 0.0
        func limit() -> Double { num(l, "pageHeight") - page.screen + room + note }
        if let last = pace.loop?.last { page.rows[last].height += playedRowGrows }
        page.limit = limit()
        let mover = PageMover(page: page, pace: pace)
        let times = recorded ? chordTimes(chords, blocks, pace.recording?.timed ?? [], beats: pace.beats) : []
        var finder = PlaceFinder()
        var player = Player()
        var y = 0.0
        var handUntil: Double?
        // the web run stepped 40 ms at a time here, and heard of its own jump back on the first frame after a step
        var settle: Double?
        var now = 0.0
        let countIn = c["countIn"]?.boolValue ?? false

        func tapPlay() {
            if mover.playing { mover.stop(); if recorded { player.pause(now) } } else {
                if let to = mover.start(at: now, scrollY: y, countIn: countIn) { y = to }
                if recorded { player.play(now) }
            }
        }
        func place() -> SongPlace? {
            finder.place(page, scrollY: y, clock: recorded && player.on ? player.second(now) : nil, times: times, end: pace.length)
        }
        func check(_ f: Json) {
            let at = "\(id) at \(f[0]?.intValue ?? -1) ms"
            guard let p = place() else { return XCTFail(at) }
            XCTAssertEqual(y, f[1]?.numberValue ?? .nan, accuracy: 2, "scroll, \(at)")
            XCTAssertEqual(p.row, f[2]?.intValue, "line, \(at)")
            XCTAssertEqual(p.chord, f[3]?.intValue, "chord, \(at)")
            XCTAssertEqual(p.next, f[4]?.intValue, "next chord, \(at)")
            XCTAssertEqual(p.chordShare, f[5]?.numberValue ?? .nan, accuracy: 0.02, "share of the chord, \(at)")
            XCTAssertEqual(p.songShare, f[6]?.numberValue ?? .nan, accuracy: 0.02, "share of the song, \(at)")
            XCTAssertEqual(p.section, f[7]?.stringValue, "section, \(at)")
            XCTAssertEqual(mover.counting, f[8]?.intValue, "count-in, \(at)")
            XCTAssertEqual(mover.playing, f[9]?.boolValue, "playing, \(at)")
        }

        // where the screen's frames (every 16 ms) fell between the looks: the runs with a recording began after a
        // warm-up, so not on a frame
        let phase = recorded ? 8.0 : 16.0
        let frames = c["frames"]?.arrayValue ?? []
        XCTAssertGreaterThan(frames.count, 30, id)
        check(frames[0])
        tapPlay()
        var tick = phase - 16
        for f in frames.dropFirst() {
            let until = f[0]?.numberValue ?? 0
            while tick + 16 <= until {
                tick += 16
                now = tick
                if let u = handUntil, now >= u { mover.handUp(now: now); handUntil = nil }
                if let s = settle, now >= s { mover.handGliding(now: now); settle = nil }
                let r = mover.tick(now: now, scrollY: y, clock: recorded && player.on ? player.second(now) : nil)
                y = r.scrollY
                for e in r.events {
                    if case .seek(let s) = e { player.seek(s, now) }
                    if case .played = e { note = noteHeight }
                    if case .around = e { settle = (now / 40).rounded(.up) * 40 }
                    if case .finished = e { room = 0; y = min(y, limit()) }
                }
                if mover.playing, let end = page.endScroll, y < end - 2, y >= limit() - 2 { room += (end - y).rounded(.up) + 4 }
                mover.page.limit = limit()
                _ = place()
            }
            now = until
            // the web counts in on a timer, not on the screen's frames
            if mover.counting != nil { _ = mover.tick(now: now, scrollY: y) }
            check(f)
            guard let act = c["acts"]?[String(Int(until))] else { continue }
            if act.stringValue == "tapPlay" { tapPlay() }
            switch act[0]?.stringValue {
            case "wheel": mover.handDown(scrollY: y); y += act[1]?.numberValue ?? 0; handUntil = now
            case "stall": player.hold(act[1]?.boolValue ?? false, now)
            case "seek": player.seek(act[1]?.numberValue ?? 0, now)
            default: break
            }
        }
    }

    private func smallPage(_ rows: Int = 6) -> PageLayout {
        PageLayout(screen: 800, sheetTop: 300, rows: (0..<rows).map { PageLayout.Row(y: Double($0) * 100, height: 60, played: true) },
                   chords: (0..<rows).map { PageLayout.Chord(name: $0 % 2 == 0 ? "G" : "C", row: $0, at: Double($0) * 100) })
    }

    private func run(_ m: PageMover, _ y: inout Double, from: Double, to: Double, clock: ((Double) -> Double)? = nil) -> [PageEvent] {
        var out: [PageEvent] = []
        var t = from
        while t < to {
            t += 16
            let r = m.tick(now: t, scrollY: y, clock: clock?(t))
            y = r.scrollY
            out += r.events
        }
        return out
    }

    func testAHandHoldsThePageUntilItLetsGo() {
        let m = PageMover(page: smallPage(), pace: SongPace(length: 20))
        var y = 0.0
        m.start(at: 0, scrollY: 0, countIn: false)
        _ = run(m, &y, from: 0, to: 1000)
        m.handDown(scrollY: y)
        let held = y
        _ = run(m, &y, from: 1000, to: 4000)
        XCTAssertEqual(y, held)
        m.handUp(now: 4000)
        _ = run(m, &y, from: 4000, to: 5000)
        XCTAssertGreaterThan(y, held)
    }

    func testPlayingFromAChosenRowGlidesThereFirst() {
        let m = PageMover(page: smallPage(), pace: SongPace(length: 20))
        XCTAssertEqual(m.start(at: 0, scrollY: 0, countIn: false, fromRow: 3), 280)
    }

    func testASongPlayedThroughCountsOnceAndStops() {
        let m = PageMover(page: smallPage(), pace: SongPace(length: 20))
        var y = 0.0
        m.start(at: 0, scrollY: 0, countIn: false)
        let events = run(m, &y, from: 0, to: 40_000)
        XCTAssertEqual(events, [.started, .played, .finished])
        XCTAssertFalse(m.playing)
    }

    func testAJumpToTheEndIsNotAPlay() {
        let m = PageMover(page: smallPage(), pace: SongPace(length: 20))
        var y = 470.0
        m.start(at: 0, scrollY: y, countIn: false)
        XCTAssertEqual(run(m, &y, from: 0, to: 20_000), [.started, .finished])
    }

    func testASmallHandMoveWithARecordingKeepsAMark() {
        let m = PageMover(page: smallPage(), pace: SongPace(length: 40, recording: .init(length: 40)))
        var y = 0.0
        m.start(at: 0, scrollY: 0, countIn: false)
        _ = run(m, &y, from: 0, to: 10_000) { $0 / 1000 }
        m.handDown(scrollY: y)
        y += 60
        m.handUp(now: 10_000)
        let events = run(m, &y, from: 10_000, to: 11_000) { $0 / 1000 }
        XCTAssertEqual(events.count, 1)
        guard case .marks(let marks)? = events.first else { return XCTFail("\(events)") }
        XCTAssertEqual(marks.count, 1)
    }

    func testLeavingGoesBackToBeforeTheSwipe() {
        let m = PageMover(page: smallPage(), pace: SongPace(length: 5))
        var y = 0.0
        m.start(at: 0, scrollY: 0, countIn: false)
        _ = run(m, &y, from: 0, to: 3000)
        let back = m.placeBeforeLeaving(now: 3000) ?? -1
        XCTAssertEqual(back, y - 70, accuracy: 4)
    }

    /// Damaged or strange songs never stop the app.
    func testStrangeSongsAndPagesAreSafe() throws {
        let song = try Json.parse(#"{"duration":-5,"bpm":1e300,"beats":1e9,"speed":-1,"practice":{"on":true,"rate":-3},"loop":{"a":5,"b":900000},"timed":{"at":[["x",1],[-4,2],[99,3],[1]]},"syncs":"no"}"#)
        for page in [smallPage(), PageLayout(screen: 0, sheetTop: 0, rows: [], chords: [])] {
            let m = PageMover(page: page, pace: SongPace(song: song, settings: .null, withRecording: true))
            var y = 0.0
            m.start(at: 0, scrollY: 0, countIn: true)
            _ = run(m, &y, from: 0, to: 9000)
            XCTAssertTrue(y.isFinite)
            var f = PlaceFinder()
            _ = f.place(page, scrollY: y, clock: 3, times: [], end: nil)
        }
        XCTAssertEqual(chordsOnSheet([]), [])
        XCTAssertEqual(chordTimes([], [], []).count, 0)
    }

    func testARowsChordSharesAddUpToOne() {
        let blocks = parseBlocks("[Intro]\nG  D  Em  C\n\nG              D\nA line of made up words")
        let chords = chordsOnSheet(blocks)
        for row in Set(chords.map { $0.row }) {
            XCTAssertEqual(chords.filter { $0.row == row }.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-9)
        }
        XCTAssertEqual(chords.count, 6)
    }
}
