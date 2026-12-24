import XCTest
import LouieEngine

// The parts the app's screens are built on, beyond the frozen answers.

final class AppPartsTests: XCTestCase {
    private func song(_ t: String, _ a: String = "", _ body: String = "la la", _ more: [String: Json] = [:]) -> Json {
        .object(more.merging(["id": .string(t), "title": .string(t), "artist": .string(a), "body": .string(body)]) { a, _ in a })
    }
    private func titles(_ s: [Json]) -> [String] { s.map { $0["title"]?.stringValue ?? "" } }
    private let clock = Clock(now: 1_766_592_000_000, zone: TimeZone(identifier: "America/New_York")!)

    func testSorting() {
        let s = [song("beta", "The Wanderers", "", ["playLog": .object(["total": .num(3), "last": .num(5)])]),
                 song("Alpha", "Zed", "", ["opened": .num(9)]), song("Émile"), song("delta", "Abel")]
        XCTAssertEqual(titles(sortSongs(s, "title")), ["Alpha", "beta", "delta", "Émile"])
        XCTAssertEqual(titles(sortSongs(s, "artist")), ["delta", "beta", "Alpha", "Émile"])
        XCTAssertEqual(titles(sortSongs(s, "recent")), ["Alpha", "beta", "delta", "Émile"])
        XCTAssertEqual(titles(sortSongs(s, "most")).first, "beta")
    }

    func testSearchFindsNamesThenWords() {
        let s = [song("One", "X", "G            C\nThe lamps are burning low"), song("Lamps", "Y")]
        let r = searchSongs(s, " LAMPS ")
        XCTAssertEqual(titles(r.map { $0.song }), ["Lamps", "One"])
        XCTAssertEqual(r.last?.line, "The lamps are burning low")
        XCTAssertEqual(searchSongs(s, "").count, 2)
        XCTAssertEqual(searchSongs(s, "nothing like it").count, 0)
    }

    func testTheSheetFollowsTheKeyCapoAndEasierChords() {
        let body = "Capo 2\nG            C\nMade up words here"
        XCTAssertEqual(SongSheet(song("s", "", body)).chords, ["G", "C"])
        let up = SongSheet(song("s", "", body, ["transpose": .num(2), "key": .string("G")]))
        XCTAssertEqual(up.chords, ["A", "D"])
        XCTAssertEqual(up.key, "A")
        XCTAssertEqual(SongSheet(song("s", "", body, ["capoOff": .bool(true)])).chords, ["A", "D"])
        let easy = SongSheet(song("s", "", body, ["easier": .object(["on": .bool(true), "capo": .num(0), "subs": .object(["C": .string("Cadd9")])])]))
        XCTAssertEqual(easy.chords, ["G", "Cadd9"])
    }

    func testAPlayIsCountedOnceForToday() {
        let s = recordPlay(recordPlay(song("a"), clock), clock)
        XCTAssertEqual(playCount(s), 2)
        XCTAssertEqual(playsThisWeek(s, clock), 2)
        XCTAssertEqual(lastPlayed(s), clock.now)
    }

    func testANewSongIsAFullSong() {
        let s = newSong(id: "n", title: "  ", artist: "", body: "G  C\nwords", settings: .null, created: "2026-12-24T00:00:00.000Z")
        XCTAssertEqual(s["title"]?.stringValue, "Untitled")
        XCTAssertEqual(s["format"]?.stringValue, "chords")
        XCTAssertEqual(s["duration"]?.numberValue, 210)
        XCTAssertNotNil(cleanSong(s))
    }

    /// A made-up plucked string.
    private func string(_ hz: Double, _ seconds: Double, rate: Double = 48000) -> [Float] {
        (0..<Int(seconds * rate)).map { i in
            let t = Double(i) / rate
            let w = (1...4).reduce(0.0) { $0 + sin(2 * .pi * hz * Double($1) * t) / Double($1 * $1) }
            return Float(0.2 * w * exp(-t * 0.6))
        }
    }

    private func play(_ ear: inout TunerEar, _ hz: Double, from t: inout Double, seconds: Double = 1.6) -> [TunerEar.Moment] {
        let x = string(hz, seconds)
        var out: [TunerEar.Moment] = []
        var at = 0
        while at + 4096 <= x.count {
            out += ear.hear(Array(x[at..<(at + 4096)]), sampleRate: 48000, now: t)
            at += 2160
            t += 45
        }
        for _ in 0..<20 { _ = ear.hear([Float](repeating: 0, count: 4096), sampleRate: 48000, now: t); t += 45 }
        return out
    }

    func testTuningAllSixStringsGuided() {
        var ear = TunerEar()
        var t = 1000.0
        var moments: [TunerEar.Moment] = []
        for n in ear.notes { moments += play(&ear, noteFreq(n), from: &t) }
        XCTAssertTrue(ear.finished)
        XCTAssertEqual(moments.last, .allDone)
        XCTAssertEqual(moments.filter { if case .stringDone = $0 { return true }; return false }.count, 5)
        ear.again()
        XCTAssertFalse(ear.finished)
        XCTAssertEqual(ear.current, 0)
    }

    func testAFlatStringSaysTightenAndIsNotDone() {
        var ear = TunerEar()
        var t = 1000.0
        let x = string(noteFreq("E2") * pow(2, -25.0 / 1200), 1)
        for at in stride(from: 0, to: x.count - 4096, by: 2160) { _ = ear.hear(Array(x[at..<(at + 4096)]), sampleRate: 48000, now: t); t += 45 }
        XCTAssertEqual(ear.reading?.say, "Tighten the E string")
        XCTAssertEqual(ear.reading?.cents ?? 0, -25, accuracy: 3)
        XCTAssertFalse(ear.done[0])
    }

    func testChromaticReadsAnyNote() {
        var ear = TunerEar(mode: .chromatic)
        var t = 1000.0
        let x = string(233.08, 1)
        for at in stride(from: 0, to: x.count - 4096, by: 2160) { _ = ear.hear(Array(x[at..<(at + 4096)]), sampleRate: 48000, now: t); t += 45 }
        XCTAssertTrue(["B\u{266D}", "A\u{266F}"].contains(ear.reading?.note ?? ""))
        XCTAssertEqual(ear.reading?.say, "In tune")
    }

    func testStrangeSoundIsSafe() {
        var ear = TunerEar(tuning: "no such tuning", a4: .nan)
        XCTAssertEqual(ear.hear([], sampleRate: 48000, now: 0), [])
        XCTAssertEqual(ear.hear([.nan, .infinity], sampleRate: 48000, now: 0), [])
        _ = ear.hear([Float](repeating: 1, count: 4096), sampleRate: 0, now: 0)
        ear.pick(99)
        XCTAssertNil(ear.reading)
    }

    func testTheTakeListIsTheWebs42() {
        XCTAssertEqual(takeList.count, 42)
        XCTAssertEqual(Set(takeList.map { $0.id }).count, 42)
        XCTAssertEqual(takeList.first?.id, "c:Am:1")
        XCTAssertEqual(takeList.last?.id, "ts:G-C")
        XCTAssertEqual(takeFileName(takeList[22], id: "ab12", day: "2026-12-24"), "2026-12-24-G-to-C-ab12")
    }

    func testAWavFileHasItsSizeAndSamples() {
        let d = wavFile([0, 1, -1, .nan], rate: 22050)
        XCTAssertEqual(d.count, 52)
        XCTAssertEqual(String(decoding: d.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(Array(d.suffix(8)), [0, 0, 0xFF, 0x7F, 0, 0x80, 0, 0])
        XCTAssertEqual(downsample([Float](repeating: 0.5, count: 48000), from: 48000, to: 22050).count, 22050)
    }

    func testClickDelayIsFoundInANoisyRoom() {
        var x = (0..<96000).map { i in Float(0.002 * sin(Double(i) * 0.37)) }
        let sent = [0.2, 0.7, 1.2, 1.7]
        for c in sent.dropLast() { for i in 0..<400 { x[Int((c + 0.083) * 48000) + i] += Float(0.2 * sin(Double(i) * 0.12) * exp(-Double(i) / 150)) } }
        let d = clickDelays(x, rate: 48000, clicks: sent)
        XCTAssertEqual(d.count, 3)
        XCTAssertEqual(middleAndSpread(d)?.middle ?? 0, 0.083, accuracy: 0.002)
        XCTAssertNil(middleAndSpread([]))
    }
}
