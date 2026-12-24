import XCTest
import LouieEngine
@testable import Louie

/// The page as the phone lays it out, held to the engine's needs.
private final class Head: UIView { override func sizeThatFits(_ s: CGSize) -> CGSize { CGSize(width: s.width, height: 390) } }

@MainActor
final class SheetTests: XCTestCase {
    private func sheet(_ id: String, width: CGFloat = 393, size: CGFloat = 1) throws -> SheetView {
        let b = try CheckedBackup.read(Data(Demo.backup.utf8))
        let song = try XCTUnwrap(b.result.data["songs"]?.arrayValue?.first { $0.songId == id })
        let v = SheetView(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        v.set(head: Head()) // as on the phone, the song starts below its title and chords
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
        let v = try sheet("lantern")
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
