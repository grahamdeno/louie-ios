import XCTest
import LouieEngine
@testable import Louie

@MainActor
final class LibraryStoreTests: XCTestCase {
    private var folder: URL!
    override func setUp() async throws { folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func demo() throws -> CheckedBackup { try CheckedBackup.read(Data(Demo.backup.utf8)) }
    private var saved: URL { folder.appendingPathComponent("library.json") }

    func testABackupIsCountedBeforeAnythingIsSaved() throws {
        let store = LibraryStore(folder: folder)
        let b = try demo()
        XCTAssertEqual([b.songs, b.sets, b.plays], [5, 1, 7])
        XCTAssertTrue(store.songs.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))
    }

    func testAnImportIsStillThereNextTime() throws {
        XCTAssertTrue(LibraryStore(folder: folder).take(try demo()))
        let again = LibraryStore(folder: folder)
        XCTAssertEqual(again.songs.count, 5)
        XCTAssertEqual(again.sets.count, 1)
        XCTAssertNil(again.problem)
    }

    func testPartsLouieDoesNotKnowComeBackInTheNextBackup() throws {
        XCTAssertTrue(LibraryStore(folder: folder).take(try demo()))
        let store = LibraryStore(folder: folder)
        store.editSong("grace") { $0["favorite"] = .bool(false) }
        let out = try Json.parse(store.backupText())
        XCTAssertEqual(out["tourProgress"]?["stage"]?.intValue, 3)
        XCTAssertEqual(try CheckedBackup.read(Data(store.backupText().utf8)).songs, 5)
    }

    func testDamagedAndUnrelatedFilesChangeNothingAndSayWhy() throws {
        let store = LibraryStore(folder: folder)
        XCTAssertTrue(store.take(try demo()))
        let was = store.data
        func why(_ s: String) -> ImportProblem? { do { _ = try CheckedBackup.read(Data(s.utf8)); return nil } catch { return error as? ImportProblem } }
        XCTAssertEqual(why(Demo.cutShort), .damaged)
        XCTAssertEqual(why(Demo.notABackup), .notABackup)
        XCTAssertEqual(why(""), .damaged)
        XCTAssertEqual(why(#"{"songs":[]}"#), .empty)
        XCTAssertThrowsError(try CheckedBackup.read(Data([0xFF, 0xD8, 0xFF])))
        XCTAssertEqual(store.data, was)
        XCTAssertEqual(LibraryStore(folder: folder).songs.count, 5)
    }

    func testGoingBackBringsTheOldLibraryAndCanBeUndone() throws {
        let store = LibraryStore(folder: folder)
        XCTAssertTrue(store.take(try demo()))
        XCTAssertTrue(store.copies.isEmpty, "an empty library needs no copy")
        XCTAssertTrue(store.take(try CheckedBackup.read(Data(#"{"songs":[{"id":"x","title":"Only","body":"G C\nla"}]}"#.utf8))))
        XCTAssertEqual(store.songs.count, 1)
        let kept = try XCTUnwrap(store.copies.first)
        XCTAssertEqual([kept.songs, kept.sets], [5, 1])
        XCTAssertTrue(store.goBack(to: kept))
        XCTAssertEqual(store.songs.count, 5)
        XCTAssertEqual(try Json.parse(store.backupText())["tourProgress"]?["stage"]?.intValue, 3)
        XCTAssertEqual(store.copies.first?.songs, 1)
        XCTAssertEqual(LibraryStore(folder: folder).songs.count, 5)
    }

    func testOnlyTheNewestFiveCopiesStay() throws {
        let store = LibraryStore(folder: folder)
        for _ in 0..<8 { XCTAssertTrue(store.take(try demo())); Thread.sleep(forTimeInterval: 0.005) }
        XCTAssertEqual(store.copies.count, 5)
    }

    func testADamagedSaveOpensTheCopyAndKeepsTheDamagedFile() throws {
        XCTAssertTrue(LibraryStore(folder: folder).take(try demo()))
        _ = LibraryStore(folder: folder) // opening it safely makes the copy
        try Data("{\"library\":{\"songs\":[".utf8).write(to: saved)
        let store = LibraryStore(folder: folder)
        XCTAssertEqual(store.songs.count, 5)
        XCTAssertNotNil(store.problem)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("library-damaged") })
    }

    func testAnImportThatCannotBeSavedLeavesTheLibraryAsItWas() throws {
        let store = LibraryStore(folder: folder)
        XCTAssertTrue(store.take(try demo()))
        // a folder where the file should go makes every write fail
        try FileManager.default.removeItem(at: saved)
        try FileManager.default.createDirectory(at: saved.appendingPathComponent("in the way"), withIntermediateDirectories: true)
        XCTAssertFalse(store.take(try CheckedBackup.read(Data(#"{"songs":[{"id":"x","title":"Only","body":"G C\nla"}]}"#.utf8))))
        XCTAssertEqual(store.songs.count, 5)
        XCTAssertNotNil(store.problem)
    }

    func testDeletingAndPuttingBackASong() throws {
        let store = LibraryStore(folder: folder)
        XCTAssertTrue(store.take(try demo()))
        store.deleteSong("river")
        XCTAssertNil(store.song("river"))
        XCTAssertEqual(store.set("porch")?["songIds"]?.arrayValue?.count, 2)
        store.restore(try XCTUnwrap(store.trash.first))
        XCTAssertNotNil(store.song("river"))
        XCTAssertEqual(store.set("porch")?["songIds"], .array([.string("grace"), .string("river"), .string("susanna")]))
        XCTAssertTrue(store.trash.isEmpty)
    }

    func testAChangeIsSavedWhenTheAppGoesAway() throws {
        let store = LibraryStore(folder: folder)
        store.add(newSong(id: "n", title: "New", artist: "", body: "G C\nla", settings: store.settings, created: isoNow()))
        store.flush()
        XCTAssertEqual(LibraryStore(folder: folder).songs.first?["title"]?.stringValue, "New")
    }

    func testABigLibraryOpensAndSortsQuickly() throws {
        let body = String(repeating: "G            C\\nMade up words for a long song\\n", count: 40)
        let songs = (0..<300).map { #"{"id":"s\#($0)","title":"Song \#($0)","artist":"Band \#($0 % 40)","body":"\#(body)"}"# }.joined(separator: ",")
        let store = LibraryStore(folder: folder)
        XCTAssertTrue(store.take(try CheckedBackup.read(Data("{\"songs\":[\(songs)]}".utf8))))
        let t0 = Date()
        let again = LibraryStore(folder: folder)
        XCTAssertEqual(sortSongs(again.songs, "artist").count, 300)
        XCTAssertLessThan(Date().timeIntervalSince(t0), 3)
    }
}
