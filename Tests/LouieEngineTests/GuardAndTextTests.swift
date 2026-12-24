import XCTest
import LouieEngine

/// The imports a source text asks for, other than Foundation. Also names Apple-only code.
func forbiddenImports(in source: String) -> [String] {
    var bad: [String] = []
    let apple = ["Accelerate", "UIKit", "AppKit", "SwiftUI", "AVFoundation", "CoreGraphics", "CoreAudio", "CoreML", "Combine", "os", "Darwin"]
    for raw in source.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("import ") || line.hasPrefix("@testable import ") || line.hasPrefix("@_exported import ") {
            let name = line.split(separator: " ").last.map(String.init) ?? ""
            if name != "Foundation" { bad.append(name) }
        }
        if line.hasPrefix("#if canImport") || line.hasPrefix("#if os(") {
            bad.append(line)
        }
        for a in apple where line.contains("import \(a)") && !bad.contains(a) { bad.append(a) }
    }
    return bad
}

final class GuardTests: XCTestCase {
    /// Criterion 3: the engine imports Foundation only, and holds no Apple-only code.
    func testEngineImportsOnlyFoundation() throws {
        let dir = repoRoot.appendingPathComponent("Sources/LouieEngine")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }
        XCTAssertFalse(files.isEmpty, "no engine files found")
        for f in files {
            let text = try String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8)
            XCTAssertEqual(forbiddenImports(in: text), [], "\(f) imports something other than Foundation")
        }
    }

    /// The guard itself: it must notice an Accelerate import, a screen import and a platform switch.
    func testGuardNoticesOtherImports() {
        XCTAssertEqual(forbiddenImports(in: "import Foundation\nimport Accelerate\n"), ["Accelerate"])
        XCTAssertEqual(forbiddenImports(in: "import SwiftUI"), ["SwiftUI"])
        XCTAssertFalse(forbiddenImports(in: "#if canImport(Accelerate)\nimport Foundation\n#endif").isEmpty)
        XCTAssertEqual(forbiddenImports(in: "import Foundation\nlet x = 1\n"), [])
    }

    func testPackageHasNoOutsideDependencies() throws {
        let text = try String(contentsOf: repoRoot.appendingPathComponent("Package.swift"), encoding: .utf8)
        XCTAssertFalse(text.contains(".package("), "the engine takes no packages")
    }
}

/// Criterion 2: with accents or emoji in the lyric, each chord stays over the same letter.
/// The expected rows were taken from the web app (Louie 5.22.5) for the same text.
final class TextPositionTests: XCTestCase {
    private func words(_ text: String) -> Json {
        .array(parseBlocks(text).map(blockJson))
    }

    private func expect(_ text: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let e = try Json.parse(expected)
        XCTAssertNil(firstDifference(e, words(text)), "chords moved for: \(text)", file: file, line: line)
    }

    func testEmojiBeforeAChordKeepsItOverTheSameLetter() throws {
        try expect("G      D\nHi \u{1F600} there friend",
                   #"[{"kind":"pair","words":[{"parts":[{"chord":"G","text":"Hi","free":true}]},{"space":true},{"parts":[{"chord":"","text":"😀","free":false}]},{"space":true},{"parts":[{"chord":"","text":"t","free":false},{"chord":"D","text":"here","free":true}]},{"space":true},{"parts":[{"chord":"","text":"friend","free":false}]}]}]"#)
    }

    func testAccentsWrittenAsTwoPartsKeepTheChordOverTheSameLetter() throws {
        try expect("C          G\nCre\u{0301}me br\u{FB}l\u{E9}e and Zo\u{EB}",
                   #"[{"kind":"pair","words":[{"parts":[{"chord":"C","text":"Cre\u0301me","free":true}]},{"space":true},{"parts":[{"chord":"","text":"brûl","free":false},{"chord":"G","text":"ée","free":true}]},{"space":true},{"parts":[{"chord":"","text":"and","free":false}]},{"space":true},{"parts":[{"chord":"","text":"Zoë","free":false}]}]}]"#)
    }

    func testTwoEmojiCountAsFourPositions() throws {
        try expect("     Am\nna\u{EF}ve \u{1F600}\u{1F600} caf\u{E9}",
                   #"[{"kind":"pair","words":[{"parts":[{"chord":"","text":"naïve","free":false}]},{"space":true},{"parts":[{"chord":"Am","text":"😀😀","free":true}]},{"space":true},{"parts":[{"chord":"","text":"café","free":false}]}]}]"#)
    }

    func testEditorModelCountsUtf16Positions() {
        let model = chordModel("[G]Hi \u{1F600} [D]there")
        guard case .lyric(_, _, _, _, let chords)? = model.first else { return XCTFail("no lyric line") }
        XCTAssertEqual(chords.map { $0.pos }, [0, 6])
    }
}
