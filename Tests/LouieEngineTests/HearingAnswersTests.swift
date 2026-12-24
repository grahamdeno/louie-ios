import XCTest
import LouieEngine

final class HearingAnswersTests: XCTestCase {
    func testEveryHearingAnswerMatches() throws {
        let file = try loadAnswers("hearing")
        let share = file.tolerance["share"] ?? 0
        let chordDir = repoRoot.appendingPathComponent("answers/sound/chords")
        func r6(_ v: Double) -> Double { jsRoundForTest(v * 1e6) / 1e6 }
        runAll(file, expectedCount: 28, tol: { c, path in
            // the counts must match exactly; the shares of the sound may differ by the file's tolerance
            if c.fn == "chordLead" { return share }
            return path.contains(".chroma") || path.contains(".fit") ? share : 0
        }) { c, _ in
            let a = c.args
            switch c.fn {
            case "chordLead":
                let chroma = (try a.argAt(0).arrayValue ?? []).compactMap { $0.numberValue }
                return numOrNull(chordLead(chroma, try a.strAt(1), try a.strAt(2)))
            case "chroma, strumFit, chordLeadOver":
                let o = a
                let wav = try readWav(chordDir.appendingPathComponent(o["file"]?.stringValue ?? ""))
                let me = o["chord"]?.stringValue ?? ""
                let among = (o["among"]?.arrayValue ?? []).compactMap { $0.stringValue }
                let frames = hearingFrames(wav.samples, sampleRate: wav.rate)
                let right = frames.filter { f in
                    (strumFit(f, me) ?? -1) >= chordFit && chordLeadOver(f, me, among).lead > 0
                }.count
                var every: [Json] = []
                for (i, f) in frames.enumerated() where i % 10 == 0 {
                    var fit: [String: Json] = [:]
                    for n in among { fit[n] = numOrNull(strumFit(f, n).map(r6)) }
                    every.append(.object(["chroma": numsJson(f.map(r6)), "fit": .object(fit)]))
                }
                return .object(["readings": .num(frames.count), "right": .num(right), "every10th": .array(every)])
            default: throw NoSwiftMatch(fn: c.fn)
            }
        }
    }
}
