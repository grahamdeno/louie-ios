import XCTest
import LouieEngine

final class LibraryAnswersTests: XCTestCase {
    func testEveryLibraryAnswerMatches() throws {
        let file = try loadAnswers("library")
        runAll(file, expectedCount: 22) { c, f in
            let a = c.args
            let clock = f.clock
            switch c.fn {
            case "cleanImport":
                guard let r = cleanImport(try a.argAt(0), clock) else { return .null }
                return .object(["data": r.data, "covers": r.covers, "skipped": .num(r.skipped)])
            case "pickLibrary":
                let m = a[0]
                let main: SavedLibrary? = (m?.isNull ?? true) ? nil
                    : SavedLibrary(json: m?["json"]?.stringValue, at: m?["at"]?.stringValue, lsOk: m?["lsOk"]?.boolValue)
                let copy = a[1]?.stringValue
                let r = pickLibrary(main: main, copyJson: copy, clock)
                return .object(["lib": r.lib, "from": .string(r.from), "mainBroken": .bool(r.mainBroken)])
            case "streakOf":
                return streakOf(try a.argAt(0).arrayValue ?? [], Clock(now: try a.numAt(1), zone: clock.zone))
            case "compactPlays":
                let log: Json? = (a[1]?.isNull ?? true) ? nil : a[1]
                return compactPlays(try a.argAt(0).arrayValue ?? [], log, Clock(now: try a.numAt(2), zone: clock.zone))
            case "playsThisWeek":
                return .num(playsThisWeek(try a.argAt(0), Clock(now: try a.numAt(1), zone: clock.zone)))
            default: throw NoSwiftMatch(fn: c.fn)
            }
        }
    }
}
