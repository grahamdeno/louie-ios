import XCTest
import LouieEngine
@testable import Louie

/// Answers requests from a list of rules, and remembers what was sent.
private final class Script: Web, @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [URLRequest] = []
    var sent: [URLRequest] { lock.withLock { kept } }
    let answer: @Sendable (URLRequest, Int) throws -> (Int, String)
    init(_ a: @escaping @Sendable (URLRequest, Int) throws -> (Int, String)) { answer = a }
    func send(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let n = lock.withLock { kept.append(r); return kept.count }
        let (code, text) = try answer(r, n)
        return (Data(text.utf8), HTTPURLResponse(url: r.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
}

private func said(_ text: String, stop: String = "end_turn") -> String {
    Json.object(["stop_reason": .string(stop), "content": .array([.object(["type": .string("text"), "text": .string(text)])])]).stringify()
}

@MainActor
final class LookupTests: XCTestCase {
    private let keys = KeyBox(service: "louie.unit-test")
    private let key = "sk-ant-made-up-key-for-tests"
    private let none = PlayerLevel(plays: [], learning: [], work: [])
    override func setUp() async throws { XCTAssertTrue(keys.save(key), "the simulator's keychain works") }
    override func tearDown() async throws { keys.remove() }

    private func finder(_ mode: String) -> SongFinder {
        var w = FakeWeb()
        w.mode = mode
        return SongFinder(web: w, keys: keys, source: LRCLIB(web: w))
    }
    private func settle(_ f: SongFinder) async throws {
        for _ in 0..<200 { try await Task.sleep(for: .milliseconds(50)); if f.phase != .working && f.placing != .working { return } }
        XCTFail("it never finished")
    }

    func testASongComesBackWithEachChordOverItsWord() async throws {
        let f = finder("")
        f.get("down in the valley", level: .easy, songs: [])
        XCTAssertEqual(f.phase, .working)
        try await settle(f)
        XCTAssertEqual(f.phase, .review)
        XCTAssertNil(f.note)
        XCTAssertEqual(f.version?.album, "Porch Songs", "the studio recording comes before the live one")
        let s = f.song(id: "x", settings: .object([:]))
        XCTAssertEqual(s["title"]?.stringValue, "Down in the Valley")
        XCTAssertEqual(s["spots"]?.stringValue, "placed")
        XCTAssertEqual(s["bpm"]?.intValue, 92)
        XCTAssertEqual(s["recLength"]?.intValue, 151)
        XCTAssertEqual(s["words"], .object(["src": .string("lrclib"), "id": .num(1)]))
        let body = s["body"]?.stringValue ?? ""
        XCTAssertTrue(body.contains("G                                 D7\nDown in the valley, the valley so low"), body)
        for l in FakeWeb.words.split(separator: "\n") { XCTAssertTrue(body.contains(l)) }
        f.clear()
        XCTAssertEqual(f.phase, .idle)
    }

    func testWithoutChordsTheWordsAreStillThere() async throws {
        let f = finder("nochords")
        f.get("down in the valley", level: .mine, songs: [])
        try await settle(f)
        XCTAssertEqual(f.phase, .review)
        XCTAssertEqual(f.sheet, FakeWeb.words)
        XCTAssertNotNil(f.note)
        XCTAssertNil(f.song(id: "x", settings: .object([:]))["ai"])
    }

    func testWithoutWordsTheChordsAreThereAndPastedWordsGoIn() async throws {
        let f = finder("nowords")
        f.get("down in the valley", level: .mine, songs: [])
        try await settle(f)
        XCTAssertEqual(f.phase, .review)
        XCTAssertEqual(f.song(id: "x", settings: .object([:]))["wordsMissing"], .bool(true))
        f.use(own: FakeWeb.words)
        try await settle(f)
        XCTAssertTrue(f.chordsPlaced)
        let s = f.song(id: "x", settings: .object([:]))
        XCTAssertNil(s["words"], "pasted words name no library")
        XCTAssertNil(s["wordsMissing"])
        XCTAssertTrue(s["body"]?.stringValue?.contains("the valley so low") == true)
    }

    /// Answers as FakeWeb does, until it is told to fail.
    private final class Switch: Web, @unchecked Sendable {
        var good = FakeWeb(), fail = false, slow = 0.0, librarySlow = 0.0, noLibrary = false
        private let lock = NSLock()
        private var n = 0
        var asked: Int { lock.withLock { n } }
        func send(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
            if r.url?.host == "api.anthropic.com" { lock.withLock { n += 1 }; if fail { throw LookupProblem.busy } }
            if r.url?.host == "lrclib.net" && noLibrary { throw LookupProblem.offline }
            if r.url?.host == "lrclib.net" && librarySlow > 0 { try await Task.sleep(for: .seconds(librarySlow)) }
            if slow > 0 { try await Task.sleep(for: .seconds(slow)) }
            return try await good.send(r)
        }
    }
    private func ready() async throws -> (SongFinder, Switch) {
        let w = Switch()
        w.good.mode = ""
        let f = SongFinder(web: w, keys: keys, source: LRCLIB(web: w))
        f.get("down in the valley", level: .easy, songs: [])
        try await settle(f)
        XCTAssertTrue(f.chordsPlaced)
        return (f, w)
    }

    func testALevelThatFailsBringsTheOldOneBack() async throws {
        let (f, w) = try await ready()
        f.pick("2")
        try await settle(f)
        let sheet = f.sheet
        w.fail = true
        f.change(.rec)
        try await settle(f)
        XCTAssertEqual(f.phase, .review)
        XCTAssertEqual(f.level, .easy)
        XCTAssertEqual(f.sheet, sheet)
        XCTAssertEqual(f.picked, "2", "the recording picked stays")
        XCTAssertTrue(f.note?.contains("As recorded") == true)
        w.fail = false
        f.change(.rec)
        try await settle(f)
        XCTAssertEqual(f.level, .rec)
        XCTAssertEqual(f.picked, "2")
        w.slow = 30
        f.change(.mine)
        XCTAssertEqual(f.phase, .working)
        f.stop()
        XCTAssertEqual(f.phase, .review)
        XCTAssertEqual(f.level, .rec)
        XCTAssertTrue(f.chordsPlaced)
    }

    func testChordsThatFailCanBeTriedAgainAndTheWordsStay() async throws {
        let w = Switch()
        w.good.mode = ""
        w.fail = true
        let f = SongFinder(web: w, keys: keys, source: LRCLIB(web: w))
        f.get("down in the valley", level: .easy, songs: [])
        try await settle(f)
        XCTAssertEqual(f.sheet, FakeWeb.words)
        XCTAssertTrue(f.trouble)
        w.fail = false
        f.again()
        try await settle(f)
        XCTAssertTrue(f.chordsPlaced)
        XCTAssertFalse(f.trouble)
    }

    func testAChartIsNotBoughtTwiceWhenOnlyTheWordsWereMissing() async throws {
        let w = Switch()
        w.good.mode = ""
        w.noLibrary = true
        let f = SongFinder(web: w, keys: keys, source: LRCLIB(web: w))
        f.get("down in the valley", level: .easy, songs: [])
        try await settle(f)
        XCTAssertTrue(f.trouble)
        XCTAssertNotNil(f.chart)
        XCTAssertEqual(w.asked, 1)
        f.again() // still no library: the chords stay
        try await settle(f)
        XCTAssertEqual(f.phase, .review)
        XCTAssertNotNil(f.chart)
        XCTAssertEqual(w.asked, 1)
        w.noLibrary = false
        f.again()
        try await settle(f)
        XCTAssertTrue(f.chordsPlaced)
        XCTAssertEqual(w.asked, 2, "one chart and one placing")
    }

    func testStoppingASecondLookKeepsPastedWords() async throws {
        let w = Switch()
        w.good.mode = ""
        (w.fail, w.noLibrary) = (true, true)
        let f = SongFinder(web: w, keys: keys, source: LRCLIB(web: w))
        f.get("down in the valley", level: .easy, songs: [])
        try await settle(f)
        guard case .failed = f.phase else { return XCTFail("\(f.phase)") }
        f.use(own: "la la\nlo lo")
        XCTAssertEqual(f.phase, .review)
        XCTAssertNotNil(f.note)
        w.fail = false
        w.slow = 30
        f.again()
        f.stop()
        XCTAssertEqual(f.phase, .review)
        XCTAssertEqual(f.sheet, "la la\nlo lo")
    }

    func testWithoutItsKeyAFoundSongStaysAndAGuessIsNamed() async throws {
        let (f, w) = try await ready()
        let sheet = f.sheet, n = w.asked
        f.forgetKey()
        f.change(.rec)
        XCTAssertEqual(f.phase, .review)
        XCTAssertEqual(f.level, .easy)
        XCTAssertEqual(f.sheet, sheet)
        f.pick("2")
        try await settle(f)
        XCTAssertFalse(f.chordsPlaced)
        XCTAssertTrue(f.note?.contains("best guess") == true)
        f.change(.rec)
        XCTAssertTrue(f.note?.contains("best guess") == true, "still named beside the message about the key")
        XCTAssertEqual(w.asked, n, "nothing was sent")
        XCTAssertTrue(keys.save(key))
        w.slow = 0.2
        f.again()
        f.change(.rec)
        f.stop()
        XCTAssertTrue(f.note?.contains("best guess") == true, "a guess is still named after stopping")
        XCTAssertTrue(f.trouble)
        XCTAssertNotEqual(f.placing, .working)
    }

    func testStoppingWhileChordsArePlacedKeepsTheChart() async throws {
        let (f, w) = try await ready()
        w.slow = 0.3
        f.change(.rec)
        for _ in 0..<300 where f.placing != .working { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(f.phase, .working)
        f.stop()
        XCTAssertEqual(f.phase, .review)
        XCTAssertEqual(f.level, .rec, "the chords that were paid for stay")
        XCTAssertNotNil(f.chart)
        XCTAssertFalse(f.chordsPlaced)
        XCTAssertTrue(f.note?.contains("best guess") == true)
        XCTAssertTrue(f.trouble, "placing can be tried again")
    }

    func testStoppingBeforeTheWordsAreFoundKeepsTheChart() async throws {
        let w = Switch()
        w.good.mode = ""
        w.librarySlow = 30
        let f = SongFinder(web: w, keys: keys, source: LRCLIB(web: w))
        f.get("down in the valley", level: .easy, songs: [])
        for _ in 0..<500 where f.chart == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(f.phase, .working)
        f.stop()
        XCTAssertEqual(f.phase, .review)
        XCTAssertNotNil(f.chart)
        XCTAssertNil(f.version)
        XCTAssertNotNil(f.note)
        w.librarySlow = 0
        f.again()
        try await settle(f)
        XCTAssertTrue(f.chordsPlaced)
        XCTAssertEqual(w.asked, 2, "one chart and one placing")
    }

    func testOnlyTheLastFailureIsNamed() async throws {
        let (f, w) = try await ready()
        w.fail = true
        f.change(.rec)
        try await settle(f)
        f.change(.mine)
        try await settle(f)
        XCTAssertFalse(f.note?.contains("As recorded") == true)
        XCTAssertTrue(f.note?.contains("My level") == true)
    }

    func testLettingGoStopsTheLookup() async throws {
        let (f, w) = try await ready()
        w.slow = 0.3
        f.get("another", level: .easy, songs: [])
        f.clear()
        try await Task.sleep(for: .seconds(1.2)) // longer than the whole lookup would have taken
        XCTAssertEqual(f.phase, .idle)
        XCTAssertNil(f.chart)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testTheKeyIsNotSentOnToAnotherAddress() async throws {
        let r = URLRequest(url: URL(string: "https://example.com")!)
        let task = URLSession.shared.dataTask(with: r)
        let next = await Internet().urlSession(.shared, task: task, willPerformHTTPRedirection: HTTPURLResponse(url: r.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!, newRequest: r)
        XCTAssertNil(next)
    }

    func testStrangeLibraryEntriesAreCutDownOrLeftOut() {
        func v(_ name: String, _ words: String) -> LyricsVersion? { LRCLIB.version(.object(["id": .num(1), "trackName": .string(name), "plainLyrics": .string(words)])) }
        XCTAssertEqual(v("x", "[a" + String(repeating: " ", count: 15_000) + "b]\r\nla")?.words, "[a b]\nla")
        XCTAssertNil(v("x", String(repeating: "a", count: 700)))
        XCTAssertNil(v("x", " \n "))
        XCTAssertEqual(v(String(repeating: "(", count: 60_000), "la")?.track.count, 200)
    }

    func testOfflineSaysSo() async throws {
        let f = finder("offline")
        f.get("down in the valley", level: .mine, songs: [])
        try await settle(f)
        XCTAssertEqual(f.phase, .failed(LookupProblem.offline.localizedDescription))
    }

    func testWithoutAKeyNothingIsSent() async throws {
        keys.remove()
        let web = Script { _, _ in (200, "[]") }
        let f = SongFinder(web: web, keys: keys, source: LRCLIB(web: web))
        f.get("a song", level: .mine, songs: [])
        XCTAssertEqual(f.phase, .needsKey)
        XCTAssertTrue(web.sent.isEmpty)
        let bad = await f.useKey(in: "hello")
        XCTAssertNotNil(bad)
        XCTAssertTrue(web.sent.isEmpty)
    }

    func testTheKeyGoesOnlyToAnthropicAndNeverIntoABackup() async throws {
        let web = Script { r, _ in
            if r.url?.host == "lrclib.net" { return (200, "[]") }
            return (200, said(String(decoding: r.httpBody ?? Data(), as: UTF8.self).contains("You place") ? FakeWeb.placed : FakeWeb.chart))
        }
        let f = SongFinder(web: web, keys: keys, source: LRCLIB(web: web, pause: { _ in }))
        f.get("down in the valley", level: .mine, songs: [])
        try await settle(f)
        XCTAssertFalse(web.sent.isEmpty)
        for r in web.sent {
            XCTAssertEqual(r.url?.scheme, "https")
            XCTAssertEqual(r.value(forHTTPHeaderField: "x-api-key") != nil, r.url?.host == "api.anthropic.com", r.url?.absoluteString ?? "")
            XCTAssertFalse(r.url?.absoluteString.contains("sk-ant") == true)
            XCTAssertFalse(String(decoding: r.httpBody ?? Data(), as: UTF8.self).contains("sk-ant"))
        }
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LibraryStore(folder: folder)
        store.add(f.song(id: "x", settings: store.settings))
        XCTAssertFalse(store.backupText().contains("sk-ant"))
    }

    func testAKeyIsFoundInWhatWasPasted() {
        XCTAssertEqual(KeyBox.find(in: " \(key) for Louie\n"), key)
        XCTAssertEqual(KeyBox.find(in: "KEY=\"\(key)\""), key)
        for t in ["", "sk-ant-", "hello", "sk-ant-short"] { XCTAssertNil(KeyBox.find(in: t), t) }
    }

    func testAPausedSearchCarriesOn() async throws {
        let web = Script { _, n in (200, n == 1 ? said("Looking. ", stop: "pause_turn") : said(FakeWeb.chart)) }
        let c = try await ChordFinder(web: web, key: key).chart(title: "x", artist: "", level: .easy, player: none)
        XCTAssertEqual(c.title, "Down in the Valley")
        XCTAssertEqual(c.capo, 2)
        let second = try Json.parse(String(decoding: web.sent[1].httpBody ?? Data(), as: UTF8.self))
        XCTAssertEqual(second["messages"]?.arrayValue?.count, 2)
    }

    func testEachProblemIsNamed() async throws {
        func error(_ m: String) -> String { #"{"error":{"message":"\#(m)"}}"# }
        let cases: [(Int, String, LookupProblem)] = [(401, "", .badKey), (403, "", .notAllowed), (429, "", .limit), (529, "", .busy), (404, "", .failed(404)), (400, error("Your credit balance is too low"), .noCredit),
                                                     (400, error("Web search is not enabled"), .searchOff), (200, "<html>", .unclear), (200, said("Sorry"), .unclear), (200, said("{\"found\":false}"), .notFound), (200, said("", stop: "refusal"), .refused)]
        for (code, text, want) in cases {
            do {
                _ = try await ChordFinder(web: Script { _, _ in (code, text) }, key: key).chart(title: "x", artist: "", level: .rec, player: none)
                XCTFail("\(want)")
            } catch { XCTAssertEqual(error as? LookupProblem, want) }
        }
    }

    func testTheLibraryIsAskedMoreLooselyUntilItHasTheSong() async throws {
        let one = #"[{"id":5,"trackName":"Lantern","artistName":"Harbour Band","albumName":"Pier","duration":180,"plainLyrics":"la la"}]"#
        let web = Script { r, n in n == 1 ? (429, "") : r.url!.absoluteString.contains("Remastered") ? (200, "[]") : (200, one) }
        let found = try await LRCLIB(web: web, pause: { _ in }).find(title: "Lantern (Remastered 2011)", artist: "Harbour Band & Friends", album: "", seconds: 180)
        XCTAssertEqual(found.first?.id, "5")
        XCTAssertEqual(web.sent.count, 4)
        do { _ = try await LRCLIB(web: Script { _, _ in (500, "") }, pause: { _ in }).find(title: "x", artist: "", album: "", seconds: 0); XCTFail("a broken library isn't an empty one") } catch {}
    }

    func testPreviewPutsChordsOverWords() {
        func p(_ body: String) -> [SheetPreview.Piece] { for case .lyric(_, _, _, let t, let c) in chordModel(body) { return SheetPreview.pieces(t, c) }; return [] }
        XCTAssertEqual(p("G C   D   Em    A\n      one two"), [.init(chord: "G", word: ""), .init(chord: "C", word: ""), .init(chord: "D", word: "one"), .init(chord: "Em", word: "two"), .init(chord: "A", word: "")])
        XCTAssertEqual(p("[G]one two").map { $0.word }, ["one", "two"])
    }
}
