import XCTest
@testable import LouieEngine

/// Playing along with a recording. The words here are made up. Values marked "web" came from running the web app's own code.
final class RecordingTests: XCTestCase {
    private let body = "[Verse 1]\nG             C\nPaper boats along the gutter\nEvery one without a name\n\n[Chorus]\nOh, rain\nCome and carry me\n\n[Verse 2]\nPaper stars along the ceiling\n\n[Chorus]\nOh, rain\nCome and carry me\nSomething nobody sings"
    private let lrc = "[00:10.04] Paper boats along the gutter\n[00:14.26]Every one, without a name!\n[00:20.00] Oh rain\n[00:23.55] <00:23.55>Come <00:24.00>and <00:24.40>carry <00:24.90>me\n[00:29.00] an extra line here\n[00:31.00] Paper stars along the ceiling\n[00:40.00][00:50.00] Oh, rain\n[00:43.10] Come & carry me"

    func testLinksAreReadAsTheWebAppReadsThem() { // web
        for (u, id) in [("https://music.apple.com/us/album/x/123?i=456", "456"), ("https://music.apple.com/us/song/some-name/789", "789"), ("https://music.apple.com/us/song/789/", "789"),
                        ("https://geo.music.apple.com/us/album/x/1?i=2", "2"), ("https://open.spotify.com/track/1", ""), ("https://evilmusic.apple.com.example.com/song/1", ""),
                        ("https://music.apple.com/us/album/x/123", ""), ("", ""), ("not a link", "")] { XCTAssertEqual(appleTrackId(u), id, u) }
    }

    func testFingerprintsMatchTheWebApps() { // web
        XCTAssertEqual(["", "G C\nla", "Zo\u{EB}\u{2019}s \u{1F3B8} song\r\n\u{FC}ber"].map(bodyKey), ["45h", "14zyiee", "14fy25y"])
    }

    func testLinesFindTheirTimesAndRepeatsKeepTheirOwn() { // web
        let sheet = ["Paper boats along the gutter", "Every one without a name", "Oh, rain", "Come and carry me", "Paper stars along the ceiling", "Oh, rain", "Come and carry me", "Something nobody sings"]
        let got = matchLines(sheet.enumerated().map { ($0.offset * 2 + 1, $0.element) }, parseLrc(lrc))
        XCTAssertEqual(got.map { [Double($0.row), $0.seconds, Double($0.line)] }, [[1, 10, 0], [3, 14.3, 1], [5, 20, 2], [7, 23.6, 3], [9, 31, 5], [11, 40, 6], [13, 43.1, 7]])
    }

    func testOnlyNumbersAreKeptAndAWrongVersionIsNot() {
        let t = lineTimes(body: body, lyrics: lrc, id: 7)
        XCTAssertEqual(t["at"]?.arrayValue?.count, 7)
        XCTAssertEqual(t["id"]?.intValue, 7)
        XCTAssertEqual(t["w"]?.objectValue?.count, 1)
        XCTAssertFalse(t.stringify().lowercased().contains("paper"), "no words are kept")
        XCTAssertEqual(lineTimes(body: body, lyrics: "[00:01.00] nothing\n[00:02.00] like it", id: 8)["none"]?.intValue, 1)
        XCTAssertEqual(lineTimes(body: body, lyrics: nil, id: nil)["none"]?.intValue, 1)
    }

    func testTimesStayWhenAChordMovesAndGoWhenTheWordsChange() {
        var song: [String: Json] = ["id": .string("b"), "body": .string(body), "timed": lineTimes(body: body, lyrics: lrc, id: 7), "listen": .object(["url": .string("https://music.apple.com/us/song/5"), "length": .num(60)])]
        XCTAssertTrue(timesFit(.object(song)))
        XCTAssertEqual(recordingPace(.object(song), settings: .null).recording?.timed.count, 7)
        song["body"] = .string(body.replacingOccurrences(of: "G             C", with: "G                   C"))
        XCTAssertTrue(timesFit(.object(song)), "only a chord moved")
        song["body"] = .string(body.replacingOccurrences(of: "[Chorus]\nOh, rain", with: "[Chorus]\nA new line\nOh, rain"))
        XCTAssertFalse(timesFit(.object(song)))
        XCTAssertEqual(recordingPace(.object(song), settings: .null).recording, .init(length: 60), "an even pace, not the wrong lines")
        // times made by the web app carry only its own fingerprint
        song["body"] = .string(body)
        song["timed"] = .object(["h": .string(bodyKey(body)), "at": .array([])])
        XCTAssertTrue(timesFit(.object(song)))
    }

    func testLinkingKeepsTheWordsAndDropsAnotherRecordingsTimes() {
        var s: [String: Json] = ["id": .string("b"), "body": .string(body), "syncs": .array([.array([.number(0.5), .num(30)])]), "timed": .object([:]), "extra": .num(3)]
        linkRecording(&s, Track(id: "5", title: "Paper Boats", artist: "Harbour Band", seconds: 192.4, url: "https://music.apple.com/us/album/x/1?i=5"), settings: .null)
        XCTAssertNil(s["syncs"]); XCTAssertNil(s["timed"])
        XCTAssertEqual(s["body"], .string(body)); XCTAssertEqual(s["extra"], .num(3))
        XCTAssertEqual(s["duration"]?.numberValue, 192)
        XCTAssertEqual(s["listen"]?["length"]?.numberValue, 192)
        let kept = cleanSong(.object(s))
        XCTAssertEqual(kept?.recordingId, "5", "it survives a backup")
        s["syncs"] = .array([.array([.number(0.5), .num(30)])])
        s["durationSet"] = .bool(true)
        linkRecording(&s, Track(id: "5", title: "", artist: "", seconds: 200, url: "https://example.com/5"), settings: .null)
        XCTAssertNotNil(s["syncs"], "the same recording keeps its corrections")
        XCTAssertEqual(s["duration"]?.numberValue, 192, "a length the player set stays")
        XCTAssertEqual(Json.object(s).recordingId, "5")
        unlinkRecording(&s)
        XCTAssertEqual(Json.object(s).recordingId, "")
        XCTAssertEqual(s["body"], .string(body))
        let video = Json.object(["url": .string("https://www.youtube.com/watch?v=abc")])
        s["listen"] = video
        linkRecording(&s, Track(id: "5", title: "", artist: "", seconds: 200), settings: .null)
        linkRecording(&s, Track(id: "6", title: "", artist: "", seconds: 200), settings: .null)
        XCTAssertEqual(cleanSong(.object(s))?["listenWas"], video)
        unlinkRecording(&s)
        XCTAssertEqual(s["listen"], video, "another service's link comes back")
    }

    func testClosestLengthComesFirstAndLiveLast() {
        let list = [Track(id: "1", title: "Paper Boats (Live)", artist: "Harbour Band", album: "At the Pier", seconds: 193), Track(id: "2", title: "Paper Boats", artist: "Harbour Band", album: "Tapes", seconds: 168),
                    Track(id: "3", title: "Paper Boats", artist: "Harbour Band", album: "Low Tide", seconds: 192), Track(id: "4", title: "Something Else", artist: "Nobody", seconds: 192)]
        XCTAssertEqual(rankTracks(list, title: "Paper Boats", artist: "Harbour Band", seconds: 190).map { $0.id }, ["3", "1", "2"])
        XCTAssertEqual(rankTracks(list, title: "Unknown", artist: "", seconds: 0).map { $0.id }, ["1", "2", "3", "4"])
    }

    // MARK: The clock

    func testTheClockStaysSmoothThroughStepsAndSmallJumps() {
        var c = RecordingClock()
        var last = 0.0
        for f in 0..<3600 { // a minute, on a player that steps every 0.2 s and jumps 0.3 s ahead for a while
            let t = Double(f) / 60
            let raw = (t * 5).rounded(.down) / 5 + (t > 20 && t < 30 ? 0.3 : 0)
            let s = c.read(raw, now: t * 1000)!
            if f > 0 { XCTAssertGreaterThan(s, last); XCTAssertLessThan(s - last, 1.2 / 60) }
            XCTAssertEqual(s, t, accuracy: 0.45)
            last = s
        }
    }

    func testASkipIsTakenAtOnceAndAStuckPlayerHoldsThePage() {
        var c = RecordingClock()
        XCTAssertEqual(c.read(10, now: 0), 10)
        XCTAssertEqual(c.read(60, now: 16), 60)
        var now = 16.0
        var held: Double?
        for _ in 0..<120 { now += 16; held = c.read(60, now: now) }
        XCTAssertNil(held)
        let back = c.read(60.02, now: now + 16)
        XCTAssertEqual(back ?? 0, 60.7, accuracy: 0.2)
        XCTAssertNil(c.read(.nan, now: now + 32))
    }

    func testThePageFollowsARecordingThatStartsMidSong() {
        let rows = (0..<20).map { PageLayout.Row(y: Double($0) * 100, height: 60, played: true) }
        let page = PageLayout(screen: 800, sheetTop: 300, rows: rows, chords: [])
        let timed = (0..<20).map { TimedRow(row: $0, seconds: 10 + Double($0) * 5) }
        let m = PageMover(page: page, pace: SongPace(length: 120, recording: .init(length: 120, timed: timed)))
        let y0 = m.start(at: 0, scrollY: 0, countIn: false, fromRow: 6)!
        XCTAssertEqual(m.recordingSecond(forScroll: y0) ?? 0, 40, accuracy: 0.1)
        var y = y0
        for f in 0..<1200 { y = m.tick(now: 900 + Double(f) * 16, scrollY: y, clock: 40 + Double(f) * 0.016).scrollY }
        XCTAssertEqual(m.recordingSecond(forScroll: y) ?? 0, 40 + 1200 * 0.016, accuracy: 0.4)
    }

    func testTheTimingCheckFindsJumpsAndPace() {
        let steady = (0..<200).map { (at: Double($0) * 0.05, second: 5 + Double($0) * 0.05) }
        let r = clockReport(steady)!
        XCTAssertEqual(r.pace, 1, accuracy: 1e-6); XCTAssertEqual(r.jumps, 0); XCTAssertLessThan(r.most, 0.01)
        let jumpy = steady.map { (at: $0.at, second: $0.second + ($0.at > 6 ? 0.2 : 0)) }
        XCTAssertEqual(clockReport(jumpy)?.jumps, 1)
        XCTAssertEqual(clockReport(steady.map { ($0.at, $0.second * 0.75) })?.pace ?? 0, 0.75, accuracy: 1e-6)
        XCTAssertNil(clockReport([]))
        let clicks = (0..<12).map { Double($0) * 0.6 }
        XCTAssertEqual(tapDelay(clicks: clicks, taps: clicks.dropFirst(2).map { $0 + 0.08 })?.middle ?? 0, 0.08, accuracy: 1e-6)
        XCTAssertNil(tapDelay(clicks: clicks, taps: [0.1]))
    }
}
