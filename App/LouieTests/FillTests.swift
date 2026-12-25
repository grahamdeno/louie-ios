import XCTest
import LouieEngine
@testable import Louie

/// Fill the rest, on the app's side: what starts out chosen, what the pages say, and what is saved.
@MainActor final class FillTests: XCTestCase {
    private var parts: [SongPart] { songParts((try? Json.parse(Demo.verses))?["body"]?.stringValue ?? "") }

    func testPartsShapedAlikeStartOutChosen() throws {
        let from = try XCTUnwrap(FillRestView.best(parts))
        XCTAssertEqual(from.name, "Verse 1")
        XCTAssertFalse(FillRestView.oneLine(from))
        XCTAssertEqual(FillRestView.usual(parts, from), [1, 3])
        XCTAssertEqual(MoveChordsView.offer(parts), "Verse 1 is set. Two more verses can use it.")
    }

    func testAPartWithOneChordedLineRepeatsIt() throws {
        let p = songParts("[Verse 1]\n[G]Made up [C]words\nMore made up words\n\n[Verse 2]\nOther made up words")
        let from = try XCTUnwrap(FillRestView.best(p))
        XCTAssertTrue(FillRestView.oneLine(from))
        XCTAssertTrue(FillRestView.usual(p, from).contains(0), "its own empty line is filled too")
        XCTAssertEqual(FillRestView.about(from, like: from, on: true, same: true), "Its one line without chords")
    }

    func testNothingIsOfferedWithoutChordsOrRoom() {
        XCTAssertNil(MoveChordsView.offer(songParts("[Verse 1]\nMade up words\n\n[Verse 2]\nOther words")))
        XCTAssertNil(MoveChordsView.offer(songParts("[G]Made up words")))
    }

    func testEachPartSaysWhyItIsOnOrOff() {
        let p = parts
        XCTAssertEqual(FillRestView.about(p[1], like: p[0], on: true, same: false), "3 lines, same as Verse 1")
        XCTAssertEqual(FillRestView.about(p[2], like: p[0], on: false, same: false), "Looks different, so it is off")
        XCTAssertEqual(FillRestView.about(p[3], like: p[0], on: true, same: false), "One extra line, left for you")
        XCTAssertEqual(FillRestView.about(p[0], like: p[1], on: false, same: false), "Has chords already, so it is off")
        XCTAssertEqual(FillRestView.about(p[0], like: p[1], on: true, same: false), "Its chords will be replaced")
    }

    func testTheQuestionNamesTheParts() {
        XCTAssertEqual(MoveChordsView.ask("D", ["Verse 2", "Verse 3"], in: "Verse 1"), "Move D in the other verses too?")
        XCTAssertEqual(MoveChordsView.sharing(["Verse 2", "Verse 3"], in: "Verse 1"), "Verse 2 and Verse 3 use this pattern.")
        XCTAssertEqual(MoveChordsView.everywhere(["Verse 2"], in: "Verse 1"), "Every verse")
        XCTAssertEqual(MoveChordsView.everywhere(["Bridge"], in: "Verse 1"), "Every part")
        XCTAssertEqual(MoveChordsView.everywhere([], in: "Verse 1"), "Every line")
    }

    func testThePatternSurvivesABackupAndComingBack() throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(folder: folder)
        XCTAssertTrue(store.take(try CheckedBackup.read(Data(Demo.backup.utf8))))
        store.add(try Json.parse(Demo.verses))
        let f = fillRest(store.song("boats")?["body"]?.stringValue ?? "", pattern: nil, from: 0, .lineByLine, to: [1, 3])
        XCTAssertNotNil(f.pattern)
        store.editSong("boats") { s in s["body"] = .string(f.body); s["pattern"] = f.pattern }
        store.flush()
        XCTAssertEqual(LibraryStore(folder: folder).song("boats")?["pattern"], f.pattern, "after closing the app")
        let copy = try CheckedBackup.read(Data(store.backupText().utf8))
        store.deleteSong("boats")
        XCTAssertTrue(store.take(copy))
        XCTAssertEqual(store.song("boats")?["pattern"], f.pattern)
        XCTAssertEqual(store.song("boats")?["body"], .string(f.body))
        XCTAssertNil(store.song("grace")?["pattern"], "older songs gain nothing")
    }
}
