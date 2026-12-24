import Foundation
import XCTest
import LouieEngine

// Reads the frozen answers in answers/ and holds the engine to them.

struct Case {
    let id: String
    let fn: String
    let args: Json
    let out: Json
}

struct AnswerFile {
    let name: String
    let now: Double
    let zone: String
    let tolerance: [String: Double]
    let passMark: Double?
    let cases: [Case]

    var clock: Clock { Clock(now: now, zone: TimeZone(identifier: zone) ?? TimeZone(secondsFromGMT: 0)!) }
}

struct NoSwiftMatch: Error, CustomStringConvertible {
    let fn: String
    var description: String { "no Swift function for \"\(fn)\"" }
}

struct BadArgs: Error, CustomStringConvertible {
    let text: String
    var description: String { "bad arguments: \(text)" }
}

/// The folder of the repository, found from this file's place.
let repoRoot: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

func loadAnswers(_ name: String) throws -> AnswerFile {
    let url = repoRoot.appendingPathComponent("answers").appendingPathComponent(name + ".json")
    let text = try String(contentsOf: url, encoding: .utf8)
    let j = try Json.parse(text)
    var tol: [String: Double] = [:]
    for (k, v) in j["tolerance"]?.objectValue ?? [:] { if let d = v.numberValue { tol[k] = d } }
    var cases: [Case] = []
    for c in j["cases"]?.arrayValue ?? [] {
        cases.append(Case(id: c["id"]?.stringValue ?? "?", fn: c["fn"]?.stringValue ?? "?", args: c["args"] ?? .null, out: c["out"] ?? .null))
    }
    return AnswerFile(name: name, now: j["now"]?.numberValue ?? 0, zone: j["zone"]?.stringValue ?? "UTC",
                      tolerance: tol, passMark: j["passMark"]?.numberValue, cases: cases)
}

/// The first difference between two values, or nil when they match. `tol` gives the allowed difference at a path.
func firstDifference(_ e: Json, _ a: Json, path: String = "", tol: (String) -> Double = { _ in 0 }) -> String? {
    switch (e, a) {
    case (.number(let x), .number(let y)):
        let t = tol(path)
        if x == y { return nil }
        if t > 0 && abs(x - y) <= t { return nil }
        return "\(path.isEmpty ? "value" : path): expected \(x), got \(y)"
    case (.array(let x), .array(let y)):
        if x.count != y.count { return "\(path): expected \(x.count) items, got \(y.count)" }
        for i in 0..<x.count {
            if let d = firstDifference(x[i], y[i], path: path + "[\(i)]", tol: tol) { return d }
        }
        return nil
    case (.object(let x), .object(let y)):
        for k in x.keys.sorted() where y[k] == nil { return "\(path).\(k): missing" }
        for k in y.keys.sorted() where x[k] == nil { return "\(path).\(k): not expected" }
        for k in x.keys.sorted() {
            if let d = firstDifference(x[k]!, y[k]!, path: path + "." + k, tol: tol) { return d }
        }
        return nil
    default:
        if e == a { return nil }
        let es = e.stringify()
        let gs = a.stringify()
        return "\(path.isEmpty ? "value" : path): expected \(es.prefix(200)), got \(gs.prefix(200))"
    }
}

/// Runs every case. A case with no matching Swift function fails; nothing is skipped.
func runAll(_ file: AnswerFile, expectedCount: Int, file fileName: StaticString = #filePath, line: UInt = #line,
            tol: (Case, String) -> Double = { _, _ in 0 },
            _ run: (Case, AnswerFile) throws -> Json) {
    XCTAssertEqual(file.cases.count, expectedCount, "\(file.name): number of cases", file: fileName, line: line)
    var failed = 0
    for c in file.cases {
        do {
            let got = try run(c, file)
            if let d = firstDifference(c.out, got, tol: { tol(c, $0) }) {
                failed += 1
                XCTFail("[\(file.name)] \(c.id) (\(c.fn)): \(d)", file: fileName, line: line)
            }
        } catch {
            failed += 1
            XCTFail("[\(file.name)] \(c.id) (\(c.fn)): \(error)", file: fileName, line: line)
        }
    }
    print("[\(file.name)] \(file.cases.count - failed) of \(file.cases.count) cases match")
}

// MARK: Argument helpers

extension Json {
    func argAt(_ i: Int) throws -> Json {
        guard let v = self[i] else { throw BadArgs(text: "missing argument \(i)") }
        return v
    }
    func strAt(_ i: Int) throws -> String {
        guard let s = try argAt(i).stringValue else { throw BadArgs(text: "argument \(i) is not text") }
        return s
    }
    func numAt(_ i: Int) throws -> Double {
        guard let d = try argAt(i).numberValue else { throw BadArgs(text: "argument \(i) is not a number") }
        return d
    }
    func flagAt(_ i: Int, _ fallback: Bool = false) -> Bool { self[i]?.boolValue ?? fallback }
    var marks: [[Double]] {
        (arrayValue ?? []).map { ($0.arrayValue ?? []).compactMap { $0.numberValue } }
    }
}

func marksJson(_ m: [[Double]]) -> Json { .array(m.map { .array($0.map { .number($0) }) }) }
func numsJson(_ a: [Double]) -> Json { .array(a.map { .number($0) }) }
func numOrNull(_ d: Double?) -> Json { d.map { .number($0) } ?? .null }

// MARK: Sound files

/// A WAV file as 32-bit samples, channels averaged, the way the web app's measuring tool reads it.
func readWav(_ url: URL) throws -> (samples: [Float], rate: Double) {
    let b = [UInt8](try Data(contentsOf: url))
    func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
    func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
    var o = 12
    var ch = 1, sr = 44100, bits = 16
    var dataStart = 0, dataLen = 0
    while o + 8 <= b.count {
        let id = String(decoding: b[o..<(o + 4)], as: UTF8.self)
        let n = u32(o + 4)
        if id == "fmt " { ch = u16(o + 10); sr = u32(o + 12); bits = u16(o + 22) }
        if id == "data" { dataStart = o + 8; dataLen = min(n, b.count - o - 8) }
        o += 8 + n + (n & 1)
    }
    let size = bits / 8
    let frames = dataLen / size / ch
    var out = [Float](repeating: 0, count: frames)
    for i in 0..<frames {
        var v = 0.0
        for c in 0..<ch {
            let p = dataStart + (i * ch + c) * size
            if size == 2 {
                let raw = Int16(bitPattern: UInt16(b[p]) | UInt16(b[p + 1]) << 8)
                v += Double(raw) / 32768
            } else {
                let raw = UInt32(b[p]) | UInt32(b[p + 1]) << 8 | UInt32(b[p + 2]) << 16 | UInt32(b[p + 3]) << 24
                v += Double(Float(bitPattern: raw))
            }
        }
        out[i] = Float(v / Double(ch))
    }
    return (out, Double(sr))
}
