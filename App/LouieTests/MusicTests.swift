import XCTest
import LouieEngine
@testable import Louie

/// Playing with a recording, on a stand-in for Apple Music that starts late, steps and jumps.
@MainActor
final class MusicTests: XCTestCase {
    private var folder: URL!
    private var store: LibraryStore!
    override func setUp() async throws {
        folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = LibraryStore(folder: folder)
        store.add(try Json.parse(Demo.verses))
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private var boats: Json { store.song("boats") ?? .null }
    private func link() { store.editSong("boats") { linkRecording(&$0, FakeMusic.tracks[0], settings: .null) } }

    private func stage(_ box: FakeMusic) -> SongStage {
        let s = SongStage()
        s.sheet.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        let song = SongSheet(boats)
        s.show(song, size: 1, beatsInBar: 4)
        s.sheet.layoutIfNeeded()
        let pace = recordingPace(boats, settings: .null)
        s.set(pace: pace, countIn: true, beat: .kick, volume: 0, dropOut: false)
        s.set(recording: .init(box: box, id: boats.recordingId), chordTimes: chordTimes(chordsOnSheet(song.blocks), song.blocks, pace.recording?.timed ?? []))
        return s
    }
    private func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    func testLineTimesAreLearnedOnceAndKept() async throws {
        link()
        var web = FakeWeb()
        web.mode = ""
        let r = Recordings(box: FakeMusic(), source: LRCLIB(web: web))
        await r.learnTimes("boats", store)
        XCTAssertEqual(boats["timed"]?["at"]?.arrayValue?.count, 12)
        XCTAssertEqual(recordingPace(boats, settings: .null).recording?.timed.first?.seconds, 6)
        XCTAssertTrue(Recordings.timesKey(boats).hasSuffix("fit"))
        // it is in the next backup, with the link
        let back = try CheckedBackup.read(Data(store.backupText().utf8)).result.data["songs"]?[0]
        XCTAssertEqual(back?["timed"], boats["timed"])
        XCTAssertEqual(back?.recordingId, "101")
    }

    func testNothingIsKeptWhenTheLibraryIsOutOfReachAndNoneWhenItHasNoTimes() async {
        link()
        var web = FakeWeb()
        web.mode = "offline"
        await Recordings(box: FakeMusic(), source: LRCLIB(web: web)).learnTimes("boats", store)
        XCTAssertNil(boats["timed"])
        web.mode = "notimes"
        await Recordings(box: FakeMusic(), source: LRCLIB(web: web)).learnTimes("boats", store)
        XCTAssertEqual(boats["timed"]?["none"]?.intValue, 1)
    }

    func testNothingIsAskedBeforeApplesQuestionIsAnswered() async {
        link()
        let box = FakeMusic()
        box.allowed = false
        await Recordings(box: box, source: LRCLIB(web: FakeWeb())).learnTimes("boats", store)
        XCTAssertNil(boats["timed"])
    }

    func testThePageFollowsTheRecordingThroughPauseAndSkip() async {
        link()
        await Recordings(box: FakeMusic(), source: LRCLIB(web: FakeWeb())).learnTimes("boats", store)
        let box = FakeMusic()
        let s = stage(box)
        func off() -> Double {
            let m = PageMover(page: s.sheet.page, pace: recordingPace(boats, settings: .null))
            return abs((m.recordingSecond(forScroll: Double(s.sheet.contentOffset.y)) ?? -99) - box.second)
        }
        s.play()
        XCTAssertTrue(s.playing)
        XCTAssertTrue(s.waiting)
        XCTAssertNil(s.counting, "no count-in over a recording")
        await wait(1)
        XCTAssertFalse(s.beating, "Louie's beat is off, though the player has it on")
        XCTAssertFalse(s.waiting)
        box.seek(22)
        await wait(1.5)
        XCTAssertLessThan(off(), 0.8, "the page went where the recording went")
        s.stop()
        XCTAssertEqual(box.state, .still, "pausing the page pauses the recording")
        let at = box.second
        await wait(0.5)
        s.play()
        await wait(0.5)
        XCTAssertGreaterThanOrEqual(box.second, at - 0.15, "and it carries on from there")
        XCTAssertLessThan(box.second, at + 0.7)
        XCTAssertLessThan(off(), 0.8)
        s.close()
        XCTAssertNil(box.loaded)
    }

    func testACallStopsThePageAndPlayOutsideBringsItBack() async {
        link()
        let box = FakeMusic()
        box.mode = "cut"
        let s = stage(box)
        s.play()
        box.lag = 0.7
        await wait(4.8)
        XCTAssertFalse(s.playing, "the call paused the recording, so the page stopped too")
        XCTAssertNil(s.musicProblem)
        await wait(0.8)
        XCTAssertFalse(s.playing, "and it stays stopped")
        box.pressPlayOutside()
        await wait(1)
        XCTAssertTrue(s.playing)
        s.close()
    }

    func testStoppingWhileItStartsLeavesNothingPlaying() async {
        link()
        let box = FakeMusic()
        let s = stage(box)
        s.play()
        await wait(0.1)
        s.stop()
        await wait(0.7)
        XCTAssertFalse(s.playing)
        XCTAssertNotEqual(box.state, .playing)
        XCTAssertNil(s.musicProblem)
        // and stopping, then playing at once, plays
        s.play(); s.stop(); s.play()
        await wait(0.9)
        XCTAssertTrue(s.playing)
        XCTAssertEqual(box.state, .playing)
        s.stop()
        // the same once the first start is on its way
        s.play()
        await wait(0.1)
        s.stop(); s.play()
        await wait(0.9)
        XCTAssertTrue(s.playing)
        XCTAssertEqual(box.state, .playing)
        s.close()
    }

    func testALinkTakenAwayLeavesNothingToPlay() async {
        link()
        let box = FakeMusic()
        let s = stage(box)
        s.play()
        await wait(0.8)
        XCTAssertTrue(s.playing)
        s.set(recording: nil, chordTimes: [])
        XCTAssertFalse(s.playing)
        XCTAssertNil(box.loaded, "the lock screen can't start it any more")
        // leaving the page while the recording is starting
        let t = stage(box)
        t.play()
        await wait(0.1)
        t.close()
        await wait(0.8)
        XCTAssertNil(box.loaded)
        XCTAssertNotEqual(box.state, .playing)
    }

    func testAnotherRecordingLetsTheOldOneGo() async {
        link()
        let box = FakeMusic()
        let s = stage(box)
        s.play()
        await wait(0.8)
        s.set(recording: .init(box: box, id: "102"), chordTimes: [])
        XCTAssertFalse(s.playing)
        XCTAssertNil(box.loaded)
        s.close()
    }

    func testAPlaceThatTakesAWhileToLoadDoesNotStopTheSong() async {
        link()
        let box = FakeMusic()
        box.load = 1.2
        let s = stage(box)
        s.play()
        await wait(0.8)
        box.seek(30)
        await wait(2)
        XCTAssertTrue(s.playing)
        XCTAssertEqual(box.state, .playing)
        s.close()
    }

    /// The player may still say it plays for a moment after a pause, and the tuner may be open over the page.
    func testThePageDoesNotStartItself() async {
        link()
        let box = FakeMusic()
        box.lag = 0.7
        let s = stage(box)
        s.play()
        await wait(0.8)
        s.stop()
        await wait(1.6)
        XCTAssertFalse(s.playing)
        s.covered = { true }
        box.pressPlayOutside()
        await wait(1.6)
        XCTAssertFalse(s.playing)
        XCTAssertNotEqual(box.state, .playing, "nothing plays behind the tuner")
        s.close()
    }

    /// Apple's player may never answer. Pressing stop, then Play, still works.
    func testAStartThatNeverAnswersHoldsNothingUp() async {
        let line = OneStart()
        let settled = Count()
        let first = Task { try await line.run(patience: 0.2, settle: { settled.n += 1 }) { _ in await Task.detached { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }.value } }
        await wait(0.1)
        line.quiet()
        let was = await first.result
        XCTAssertThrowsError(try was.get()) { XCTAssertTrue($0 is CancellationError) }
        let played = Count()
        do { try await line.run(patience: 0.2, settle: { settled.n += 1 }) { _ in played.n += 1 } } catch { XCTFail("\(error)") }
        XCTAssertEqual(played.n, 1)
        // and one that is still wanted says so after a while
        do {
            try await line.run(limit: 0.3, patience: 0.2, settle: {}) { _ in await Task.detached { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }.value }
            XCTFail("it should give up")
        } catch { XCTAssertEqual(error as? MusicProblem, .slow) }
        XCTAssertEqual(settled.n, 0)
    }

    /// A sound that arrives after the player stopped waiting for it is quieted, unless a later start wants it.
    func testALateSoundIsQuieted() async {
        let line = OneStart()
        let settled = Count()
        func late() -> Task<Void, Error> { Task { try await line.run(settle: { settled.n += 1 }) { _ in await Task.detached { try? await Task.sleep(for: .seconds(0.4)) }.value } } }
        let a = late()
        await wait(0.1)
        line.quiet()
        _ = await a.result
        await wait(0.5)
        XCTAssertEqual(settled.n, 1)
        let b = late()
        await wait(0.1)
        let c = late()
        _ = await b.result
        let end = await c.result
        XCTAssertNoThrow(try end.get())
        XCTAssertEqual(settled.n, 1)
    }

    func testLeavingTheAppPausesTheRecording() async {
        link()
        let box = FakeMusic()
        let s = stage(box)
        s.play()
        await wait(0.8)
        s.left()
        XCTAssertFalse(s.playing)
        XCTAssertEqual(box.state, .still)
        s.close()
    }

    /// The last part of a song goes around although the recording ends there.
    func testAPartAtTheEndGoesAround() async {
        link()
        await Recordings(box: FakeMusic(), source: LRCLIB(web: FakeWeb())).learnTimes("boats", store)
        let last = SongSheet(boats).blocks.indices.last { isPlayedRow(SongSheet(boats).blocks[$0]) } ?? 0
        store.editSong("boats") { $0["loop"] = .object(["a": .num(last), "b": .num(last)]); $0["practice"] = .object(["on": .bool(true)]) }
        let box = FakeMusic()
        let s = stage(box)
        s.play()
        for _ in 0..<150 where s.pass == 0 { await wait(0.1) }
        XCTAssertGreaterThan(s.pass, 0)
        await wait(1.5)
        XCTAssertTrue(s.playing)
        XCTAssertEqual(box.state, .playing)
        XCTAssertEqual(box.second, 55, accuracy: 2.5)
        s.close()
    }

    func testEachProblemIsSaidAndTheSongIsUnchanged() async {
        link()
        let was = boats
        for (mode, why) in [("offline", MusicProblem.offline), ("denied", .denied), ("nosubscription", .noSubscription), ("missing", .missing)] {
            let box = FakeMusic()
            box.mode = mode
            let s = stage(box)
            s.play()
            await wait(0.7)
            XCTAssertEqual(s.musicProblem, why)
            XCTAssertFalse(s.playing)
            s.close()
        }
        XCTAssertEqual(boats, was)
    }

    func testTheTimingCheckReports() async {
        link()
        let m = MusicTiming()
        m.watch = 1.5
        m.slowWatch = 1.5
        let box = FakeMusic()
        box.step = 0.01
        m.check(boats, box)
        await wait(6)
        XCTAssertEqual(m.lines.count, 3, "\(m.lines)")
        XCTAssertTrue(m.lines.last?.contains("speed 0.7") == true, "\(m.lines)")
        XCTAssertNil(box.loaded)
    }
}

@MainActor
private final class Count { var n = 0 }
