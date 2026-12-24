import XCTest
import LouieEngine

final class SheetsAnswersTests: XCTestCase {
    func testEverySheetAnswerMatches() throws {
        let file = try loadAnswers("sheets")
        runAll(file, expectedCount: 594) { c, _ in
            let a = c.args
            switch c.fn {
            case "isChord": return .bool(isChord(try a.strAt(0)))
            case "transposeChord": return .string(transposeChord(try a.strAt(0), Int(try a.numAt(1)), a.flagAt(2)))
            case "chordShape": return chordShape(try a.strAt(0))?.json ?? .null
            case "chordNotes": return chordNotes(try a.strAt(0)).map { .array($0.map { .num($0) }) } ?? .null
            case "detectPaste": return pasteJson(detectPaste(try a.strAt(0)))
            case "guessKey": return .string(guessKey(try a.strAt(0)))
            case "looksLikeTab": return .bool(looksLikeTab(try a.strAt(0)))
            case "bodyCapo": return .num(bodyCapo(try a.strAt(0)))
            case "detectTuning": return .string(detectTuning(try a.strAt(0)))
            case "chordsUsed": return .array(chordsUsed(try a.strAt(0)).map { .string($0) })
            case "sheetChords": return .array(sheetChords(try a.strAt(0)).map { .string($0) })
            case "chordModel": return .array(chordModel(try a.strAt(0)).map(modelLineJson))
            case "parseBlocks":
                return .array(parseBlocks(try a.strAt(0), Int(try a.numAt(1)), a.flagAt(2)).map(blockJson))
            default: throw NoSwiftMatch(fn: c.fn)
            }
        }
    }
}
