import XCTest
import LouieEngine

final class TunerAnswersTests: XCTestCase {
    func testEveryTunerAnswerMatches() throws {
        let file = try loadAnswers("tuner")
        let hz = file.tolerance["hz"] ?? 0
        let soundDir = repoRoot.appendingPathComponent("answers/sound")
        runAll(file, expectedCount: 51, tol: { c, path in
            // only the pitch itself may differ, never the place in the recording it was read at
            c.fn == "detectPitch" && (path.isEmpty || path.hasSuffix("[1]")) ? hz : 0
        }) { c, _ in
            let a = c.args
            switch c.fn {
            case "detectPitch":
                let o = a
                if let f = o["file"]?.stringValue {
                    let wav = try readWav(soundDir.appendingPathComponent(f))
                    let n = Int(o["samples"]?.numberValue ?? 4096)
                    let step = Int(jsRoundForTest(wav.rate / 10))
                    var reads: [Json] = []
                    var i = 0
                    while i + n <= wav.samples.count {
                        let hzRead = detectPitch(Array(wav.samples[i..<(i + n)]), wav.rate,
                                                 minRms: o["minRms"]?.numberValue ?? 0.01, clarity: o["clarity"]?.numberValue ?? 0.35)
                        reads.append(.array([.num(i), .number(hzRead)]))
                        i += step
                    }
                    return .array(reads)
                }
                let tone = o["tone"]?.numberValue ?? 0
                let rate = o["rate"]?.numberValue ?? 48000
                let n = Int(o["samples"]?.numberValue ?? 4096)
                let p = (o["partials"]?.arrayValue ?? []).compactMap { $0.numberValue }
                var buf = [Float](repeating: 0, count: n)
                for i in 0..<n {
                    let t = Double(i)
                    let v = p[0] * sin(2 * Double.pi * tone * t / rate) + p[1] * sin(4 * Double.pi * tone * t / rate) + p[2] * sin(6 * Double.pi * tone * t / rate)
                    buf[i] = Float(v)
                }
                return .number(detectPitch(buf, rate))
            case "nearestNote":
                guard let r = nearestNote(try a.numAt(0)) else { return .null }
                return .object(["name": .string(r.name), "octave": .num(r.octave), "cents": .num(r.cents)])
            case "nearestString":
                guard let r = nearestString(try a.numAt(0), try a.strAt(1)) else { return .null }
                return .object(["index": .num(r.index), "note": .string(r.note), "cents": .num(r.cents)])
            case "tuneAdvice":
                let r = tuneAdvice(try a.numAt(0))
                return .object(["say": .string(r.say), "tone": .string(r.tone)])
            case "meterPos": return .number(meterPos(try a.numAt(0)))
            default: throw NoSwiftMatch(fn: c.fn)
            }
        }
    }
}

func jsRoundForTest(_ x: Double) -> Double {
    let f = x.rounded(.down)
    return x - f >= 0.5 ? f + 1 : f
}
