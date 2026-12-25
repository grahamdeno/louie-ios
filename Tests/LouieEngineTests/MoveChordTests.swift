import XCTest
@testable import LouieEngine

final class MoveChordTests: XCTestCase {
    private struct Move: Decodable { let body: String, line: Int, nth: Int, to: Int, out: String }

    func testAMovedChordLandsWhereTheWebAppPutsIt() throws {
        let cases = try JSONDecoder().decode([Move].self, from: Data(contentsOf: repoRoot.appendingPathComponent("answers/move.json")))
        XCTAssertGreaterThan(cases.count, 100)
        for c in cases { XCTAssertEqual(moveChord(c.body, line: c.line, nth: c.nth, to: c.to), c.out, "\(c.body) line \(c.line) chord \(c.nth) to \(c.to)") }
    }

    func testAMovedChordIsFollowedPastTheOnesItPushes() throws {
        let m = try XCTUnwrap(movedChord("Am7 Dm7 G\nOh my darling", line: 1, nth: 2, to: 3))
        XCTAssertEqual(m.body, "Am7 G Dm7\nOh my darling")
        XCTAssertEqual(m.nth, 1)
        XCTAssertNil(movedChord("G\nOh my", line: 1, nth: 0, to: 0))
    }

    func testTheWordsNeverChange() {
        let body = "G        D\nOver the hill\n[C]and [G]back"
        for (line, nth) in [(1, 0), (1, 1), (2, 0), (2, 1)] {
            for to in 0...13 {
                let words = chordModel(moveChord(body, line: line, nth: nth, to: to)).compactMap { l -> String? in if case .lyric(_, _, _, let t, _) = l { return t }; return nil }
                XCTAssertEqual(words, ["Over the hill", "and back"])
            }
        }
    }
}

final class ShownChordTests: XCTestCase {
    func testAChordIsNamedAsTheSheetShowsIt() throws {
        let s = SongSheet(try Json.parse(#"{"body":"G   D\nOver the hill","key":"G","transpose":2,"easier":{"on":true,"capo":0,"subs":{"A":"A7"}}}"#))
        XCTAssertEqual(s.chords, ["A7", "E"])
        XCTAssertEqual(["G", "D"].map(s.shown), ["A7", "E"])
        XCTAssertEqual(["(G)", "C-G", "C7-5"].map(s.shown), ["(A7)", "D-A7", "D7-5"])
        let plain = SongSheet(try Json.parse(#"{"body":"(G) C-G\nOver the hill","key":"G","transpose":2}"#))
        XCTAssertEqual(["(G)", "C-G"].map(plain.shown), ["(A)", "D-A"])
        XCTAssertEqual(plain.chords, ["A", "D"])
    }
}
