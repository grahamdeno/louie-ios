import XCTest
import LouieEngine

/// Review findings 1 to 4: bad numbers and damaged files never stop the program, and kept fields come back.
final class RobustnessTests: XCTestCase {
    let clock = Clock(now: 1797778800000, zone: TimeZone(identifier: "America/New_York") ?? TimeZone(secondsFromGMT: 0)!)

    // Finding 1: no pitch
    func testNoPitchGivesNilNotACrash() {
        for f in [-1.0, 0.0, -0.0, Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertNil(nearestNote(f), "nearestNote(\(f))")
            XCTAssertNil(nearestString(f), "nearestString(\(f))")
            XCTAssertNil(nearestString(f, "dropD"), "nearestString(\(f), dropD)")
        }
        XCTAssertNotNil(nearestNote(440))
        XCTAssertNotNil(nearestString(82.4))
    }

    func testDetectPitchOnEmptyOrQuietSoundIsMinusOne() {
        XCTAssertEqual(detectPitch([], 48000), -1)
        XCTAssertEqual(detectPitch([Float](repeating: 0, count: 4096), 48000), -1)
        XCTAssertEqual(detectPitch([0.5, 0.5], 48000), -1)
        XCTAssertEqual(detectPitch([Float](repeating: 0.5, count: 4096), 0), -1)
        XCTAssertEqual(detectPitch([Float](repeating: 0.5, count: 4096), Double.nan), -1)
    }

    // Finding 2: huge numbers become whole numbers safely
    func testHugePlayCountDoesNotStopTheProgram() throws {
        let song = try Json.parse(#"{"playLog":{"days":{"2026-12-19":1e300}}}"#)
        XCTAssertEqual(playsThisWeek(song, clock), 1_000_000_000)
        let neg = try Json.parse(#"{"playLog":{"days":{"2026-12-19":-1e300}}}"#)
        _ = playsThisWeek(neg, clock)
    }

    func testOtherWholeNumbersFromOddInputsDoNotStopTheProgram() {
        XCTAssertEqual(beatsLate(1e300, 1e-300), 1_000_000_000)
        XCTAssertEqual(beatsLate(Double.infinity, 1), 1_000_000_000)
        _ = beatsLate(Double.nan, 1)
        XCTAssertEqual(tapTempo([0, 0, 0]), 260)
        _ = tapTempo([0, Double.nan, 1, 2])
        _ = tapTempo([0, 1e300, 2e300])
        XCTAssertEqual(hearingFrames([], sampleRate: Double.nan).count, 0)
        XCTAssertEqual(hearingFrames([], sampleRate: 1e300).count, 0)
        XCTAssertNil(chromaOf([1, 2, 3], 48000, 0))
        XCTAssertNil(chromaOf([1, 2, 3], Double.nan, 16384))
    }

    // Finding 3: a damaged file is refused
    func testDeeplyNestedFileIsRefusedWithAnError() {
        let bad = String(repeating: "[", count: 100_000)
        XCTAssertThrowsError(try Json.parse(bad)) { XCTAssertTrue($0 is JsonError) }
        let badObj = String(repeating: #"{"a":"#, count: 100_000)
        XCTAssertThrowsError(try Json.parse(badObj)) { XCTAssertTrue($0 is JsonError) }
    }

    func testDepthLimitIsExactly512() throws {
        let ok = String(repeating: "[", count: jsonMaxDepth) + String(repeating: "]", count: jsonMaxDepth)
        XCTAssertNoThrow(try Json.parse(ok))
        let over = String(repeating: "[", count: jsonMaxDepth + 1) + String(repeating: "]", count: jsonMaxDepth + 1)
        XCTAssertThrowsError(try Json.parse(over)) { XCTAssertTrue($0 is JsonError) }
    }

    // Finding 4: kept fields
    func testKeptFieldsComeBackUnchanged() throws {
        let file = #"""
        {"songs":[{"id":"a1","title":"Test","body":"C G","futureSongField":{"x":[1,2,{"y":"z"}]}}],
         "sets":[],"trash":[],"settings":{},"sizes":2,
         "tour":{"v":1,"futureTourField":{"k":[true,null,3.5]}},
         "futureTopField":{"a":1,"b":["c"]},
         "_savedAt":"2026-12-19T10:00:00.000Z"}
        """#
        let parsed = try Json.parse(file)
        guard let imported = cleanImport(parsed, clock) else { return XCTFail("the backup was refused") }
        XCTAssertEqual(imported.skipped, 0)
        let out = backupOf(imported.data, extras: imported.extras)

        XCTAssertEqual(out["futureTopField"], parsed["futureTopField"], "unknown top-level field")
        XCTAssertEqual(out["songs"]?[0]?["futureSongField"], parsed["songs"]?[0]?["futureSongField"], "unknown song field")
        XCTAssertEqual(out["tour"]?["futureTourField"], parsed["tour"]?["futureTourField"], "unknown Tour field")
        XCTAssertNil(imported.extras["_savedAt"], "_savedAt is not an extra")
        XCTAssertNil(out["_savedAt"], "_savedAt is not written to a backup")
    }
}
