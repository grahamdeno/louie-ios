import XCTest
@testable import LouieEngine

final class MoveChordTests: XCTestCase {
    private struct Move: Decodable { let body: String, line: Int, nth: Int, to: Int, out: String }

    func testAMovedChordLandsWhereTheWebAppPutsIt() throws {
        let cases = try JSONDecoder().decode([Move].self, from: Data(contentsOf: repoRoot.appendingPathComponent("answers/move.json")))
        XCTAssertGreaterThan(cases.count, 100)
        for c in cases { XCTAssertEqual(moveChord(c.body, line: c.line, nth: c.nth, to: c.to), c.out, "\(c.body) line \(c.line) chord \(c.nth) to \(c.to)") }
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

    func testAPageCanSetItsReadingLineLower() {
        var p = PageLayout(screen: 800, sheetTop: 0, rows: [], chords: [])
        XCTAssertEqual(p.line, 320)
        p.readShare = 0.56
        XCTAssertEqual(p.line, 448, accuracy: 0.001)
    }
}

final class ShownChordTests: XCTestCase {
    func testAChordIsNamedAsTheSheetShowsIt() throws {
        let s = SongSheet(try Json.parse(#"{"body":"G   D\nOver the hill","key":"G","transpose":2,"easier":{"on":true,"capo":0,"subs":{"A":"A7"}}}"#))
        XCTAssertEqual(s.chords, ["A7", "E"])
        XCTAssertEqual(["G", "D"].map(s.shown), ["A7", "E"])
        XCTAssertEqual(["(G)", "C-G"].map(s.shown), ["(A7)", "D-A7"])
        let plain = SongSheet(try Json.parse(#"{"body":"(G) C-G\nOver the hill","key":"G","transpose":2}"#))
        XCTAssertEqual(["(G)", "C-G"].map(plain.shown), ["(A)", "D-A"])
        XCTAssertEqual(plain.chords, ["A", "D"])
    }
}
