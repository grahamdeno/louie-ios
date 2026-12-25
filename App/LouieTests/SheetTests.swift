import XCTest
import LouieEngine
@testable import Louie

/// The page as the phone lays it out, held to the engine's needs.
private final class Head: UIView { override func sizeThatFits(_ s: CGSize) -> CGSize { CGSize(width: s.width, height: tall) }; var tall: CGFloat = 390 }

@MainActor
final class SheetTests: XCTestCase {
    private func sheet(_ id: String, width: CGFloat = 393, size: CGFloat = 1, head: CGFloat = 390) throws -> SheetView {
        let b = try CheckedBackup.read(Data(Demo.backup.utf8))
        let song = try XCTUnwrap(b.result.data["songs"]?.arrayValue?.first { $0.songId == id })
        let v = SheetView(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        let h = Head()
        h.tall = head
        v.set(head: h) // as on the phone, the song starts below its title and chords
        v.set(blocks: SongSheet(song).blocks, beats: 4, size: size)
        v.layoutIfNeeded()
        return v
    }

    func testFontsAreInTheApp() {
        for f in [Face.title, .heading, .text, .medium, .semibold, .bold, .mono] { XCTAssertNotNil(UIFont(name: f.rawValue, size: 12), f.rawValue) }
    }

    func testRowsRunDownThePageWithoutOverlapping() throws {
        for id in ["grace", "susanna", "lantern", "tab"] {
            for size in [0.5, 1, 1.6] as [CGFloat] {
                let p = try sheet(id, size: size).page
                XCTAssertFalse(p.rows.isEmpty)
                for (a, b) in zip(p.rows, p.rows.dropFirst()) { XCTAssertGreaterThanOrEqual(b.y, a.y + a.height, "\(id) at \(size)") }
                for (a, b) in zip(p.chords, p.chords.dropFirst()) { XCTAssertGreaterThan(b.at, a.at, "\(id): chords come in order") }
            }
        }
    }

    func testChordBarsStayInsideThePage() throws {
        for width in [320, 393, 440] as [CGFloat] {
            let v = try sheet("grace", width: width)
            for r in v.rows { for s in r.subviews.flatMap({ $0.subviews }) { XCTAssertLessThanOrEqual(s.convert(s.bounds, to: r).maxX, r.bounds.width + 0.5) } }
        }
    }

    func testALongTabIsCutIntoPiecesThatFit() throws {
        let v = try sheet("tab", width: 320, size: 1.6)
        let l = try XCTUnwrap(v.rows.flatMap { $0.subviews }.compactMap { $0 as? UILabel }.last)
        for line in (l.text ?? "").split(separator: "\n") { XCTAssertLessThanOrEqual(("0" as NSString).size(withAttributes: [.font: l.font!]).width * CGFloat(line.count), l.bounds.width + 1) }
    }

    /// A whole song on the phone's own layout: every line is lit once, in order, and the page can reach the end.
    func testASongRunsThroughEveryLineInOrder() throws {
        for (id, size, head) in [("lantern", 1, 390), ("susanna", 0.5, 330)] as [(String, CGFloat, CGFloat)] { try run(id, size, head) }
    }

    private func run(_ id: String, _ size: CGFloat, _ head: CGFloat) throws {
        let v = try sheet(id, size: size, head: head)
        v.setPlaying(true)
        let m = PageMover(page: v.page, pace: SongPace(length: 30))
        var f = PlaceFinder()
        var seen: [Int] = []
        var y = 0.0
        var t = 0.0
        m.start(at: 0, scrollY: 0, countIn: false)
        var events: [PageEvent] = []
        while m.playing && t < 60_000 {
            t += 16
            let r = m.tick(now: t, scrollY: y)
            y = r.scrollY
            events += r.events
            if let p = f.place(v.page, scrollY: y) { v.paint(p); if seen.last != p.row { seen.append(p.row) } }
        }
        XCTAssertEqual(seen, v.page.rows.indices.filter { v.page.rows[$0].played })
        XCTAssertEqual(events, [.started, .played, .finished])
        XCTAssertGreaterThan(t, 29_000, "and it takes the song's length")
        v.setPlaying(false)
        XCTAssertEqual(v.rows[0].center.y, head, accuracy: 1, "and the words go back under the song's name")
    }

    func testPlayCarriesOnFromAPause() throws {
        let v = try sheet("lantern")
        let end = CGFloat(try XCTUnwrap(v.page.endScroll))
        XCTAssertGreaterThan(end, v.restingLimit, "the last line plays further up than the page rests")
        for place in [60, end] {
            v.setPlaying(true)
            v.contentOffset.y = place
            v.setPlaying(false)
            XCTAssertEqual(v.contentOffset.y, min(place, v.restingLimit), accuracy: 0.5)
            v.setPlaying(true)
            XCTAssertEqual(v.contentOffset.y, place, accuracy: 0.5, "it carries on from the same words")
            v.setPlaying(false)
            v.contentOffset.y = 0 // the player went back to the start
        }
        v.setPlaying(true)
        XCTAssertEqual(v.contentOffset.y, 0)
        v.contentOffset.y = 300
        v.setPlaying(false, at: 200) // the app went away, and the song stopped a little earlier
        v.setPlaying(true)
        XCTAssertEqual(v.contentOffset.y, 200, accuracy: 0.5)
    }

    /// Verse 1 of this song ends on the chord verse 2 starts with. The mark still moves on to the line being sung.
    func testTheLineBeingSungIsMarkedAndHoldsTheLitChord() throws {
        let v = try sheet("grace")
        v.setPlaying(true)
        var f = PlaceFinder()
        var seen: [Int] = []
        let end = CGFloat(try XCTUnwrap(v.page.endScroll))
        for y in Array(stride(from: 0, to: end, by: 2)) + [end] {
            v.contentOffset.y = y
            v.paint(try XCTUnwrap(f.place(v.page, scrollY: Double(y))))
            let now = try XCTUnwrap(v.lastPainted)
            if seen.last != now.row { seen.append(now.row) }
            XCTAssertEqual(now.row, now.chordRow)
            XCTAssertEqual(v.rows[now.row].litChords, 1)
        }
        XCTAssertEqual(seen, v.page.rows.indices.filter { v.page.rows[$0].played })
    }

    func testASongThatOpensWithoutChordsMarksItsOwnFirstLine() throws {
        let song = try Json.parse(#"{"id":"a","format":"chords","body":"Nothing here\nNor here\nG\nNow a chord"}"#)
        let v = SheetView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        v.set(head: Head())
        v.set(blocks: SongSheet(song).blocks, beats: 4, size: 1)
        v.layoutIfNeeded()
        v.setPlaying(true)
        var f = PlaceFinder()
        v.paint(try XCTUnwrap(f.place(v.page, scrollY: 0)))
        XCTAssertEqual(v.lastPainted?.row, v.page.rows.firstIndex { $0.played })
        XCTAssertEqual(v.rows.map { $0.litChords }.reduce(0, +), 0)
    }

    func testALevelSlideGoesToTheWordBeside() {
        // the first word has a chord above it, so its place is taller; a second row wraps above and below
        let words = [0: CGRect(x: 0, y: 0, width: 200, height: 40), 1: CGRect(x: 0, y: 48, width: 60, height: 84), 2: CGRect(x: 70, y: 92, width: 60, height: 40), 3: CGRect(x: 0, y: 140, width: 60, height: 40)]
        XCTAssertEqual(ChordPart.nearest(in: words, to: CGPoint(x: 100, y: 53)), 2)
        XCTAssertEqual(ChordPart.nearest(in: words, to: CGPoint(x: 30, y: 165)), 3)
        XCTAssertNil(ChordPart.nearest(in: [:], to: .zero))
    }

    func testOnlyTheChordToHoldIsLit() throws {
        let v = try sheet("lantern")
        v.setPlaying(true)
        var f = PlaceFinder()
        v.paint(try XCTUnwrap(f.place(v.page, scrollY: 200)))
        XCTAssertEqual(v.rows.map { $0.litChords }.reduce(0, +), 1)
        v.setPlaying(false)
        XCTAssertEqual(v.rows.map { $0.litChords }.reduce(0, +), 0)
    }

    func testAChordIsShownOverTheWordItBelongsTo() {
        let l = ChordPart.read("G   C      D\nOver the hill").flatMap { $0.lines }
        XCTAssertEqual(l.count, 1)
        XCTAssertEqual(l[0].words.map { $0.chords.map { $0.name } }, [["G"], ["C"], ["D"]])
        let moved = ChordPart.read("[C]Up and [Am]over", named: { $0 + "!" }).flatMap { $0.lines }
        XCTAssertEqual(moved[0].words.map { $0.chords.map { $0.name } }, [["C!"], [], ["Am!"]])
    }

    func testAWeekCountsEachDay() throws {
        let c = Clock(now: 1_766_600_000_000, zone: TimeZone(identifier: "UTC")!)
        let song = try Json.parse("{\"id\":\"a\",\"playLog\":{\"total\":5,\"days\":{\"\(c.dayKey(c.now))\":2,\"\(c.dayKey(c.now - 6 * 86_400_000))\":1,\"2020-01-01\":2}}}")
        XCTAssertEqual(WeekCard.days([song], c).map { $0.plays }, [1, 0, 0, 0, 0, 0, 2])
    }

    func testDrawingAFrameIsQuick() throws {
        let v = try sheet("grace")
        v.setPlaying(true)
        var f = PlaceFinder()
        let t0 = Date()
        for i in 0..<600 { if let p = f.place(v.page, scrollY: Double(i)) { v.paint(p) } }
        XCTAssertLessThan(Date().timeIntervalSince(t0) / 600, 0.004)
    }
}
