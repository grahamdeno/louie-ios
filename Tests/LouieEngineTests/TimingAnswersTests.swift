import XCTest
import LouieEngine

final class TimingAnswersTests: XCTestCase {
    func testEveryTimingAnswerMatches() throws {
        let file = try loadAnswers("timing")
        runAll(file, expectedCount: 39) { c, _ in
            let a = c.args
            switch c.fn {
            case "syncSeconds": return .number(syncSeconds(try a.argAt(0).marks, try a.numAt(1), try a.numAt(2)))
            case "syncWhere": return .number(syncWhere(try a.argAt(0).marks, try a.numAt(1), try a.numAt(2)))
            case "addSync": return marksJson(addSync(try a.argAt(0).marks, try a.numAt(1), try a.numAt(2), try a.numAt(3)))
            case "mergeSyncs": return marksJson(mergeSyncs(try a.argAt(0).marks, try a.argAt(1).marks))
            case "handMove":
                let o = try a.argAt(0)
                return .string(handMove(y0: o["y0"]?.numberValue ?? 0, y1: o["y1"]?.numberValue ?? 0,
                                        musicY: o["musicY"]?.numberValue ?? 0, screen: o["screen"]?.numberValue ?? 0,
                                        wheel: o["wheel"]?.boolValue ?? false))
            case "tapTempo": return .num(tapTempo((try a.argAt(0).arrayValue ?? []).compactMap { $0.numberValue }))
            case "beatsLate": return .num(beatsLate(try a.numAt(0), try a.numAt(1)))
            case "parseLrc":
                return .array(parseLrc(try a.strAt(0)).map { l in
                    var row: [Json] = [.number(l.seconds), .string(l.words)]
                    if let w = l.wordTimes { row.append(numsJson(w)) }
                    return .array(row)
                })
            case "playCredited":
                let o = try a.argAt(0)
                return .bool(playCredited(end: o["end"]?.numberValue ?? 0, cover: o["cover"]?.numberValue ?? 0,
                                          ms: o["ms"]?.numberValue ?? 0, expectedMs: o["expectedMs"]?.numberValue ?? 0))
            default: throw NoSwiftMatch(fn: c.fn)
            }
        }
    }
}
