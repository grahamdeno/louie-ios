import XCTest
@testable import LouieEngine

/// Get the song's rules, held to the web app's answers.
final class LookupTests: XCTestCase {
    func testTheAnswersOfTheWebApp() throws {
        let f = try loadAnswers("lookup")
        runAll(f, expectedCount: 599) { c, f in
            func text(_ s: String?) -> Json { s.map { .string($0) } ?? .null }
            func list(_ a: [String]) -> Json { .array(a.map { .string($0) }) }
            switch c.fn {
            case "buildChart": return .string(buildChart(try c.args.argAt(0)))
            case "mergeWords": return text(mergeWords(try c.args.strAt(0), try c.args.strAt(1)))
            case "chartOfSheet": return .string(chartOfSheet(try c.args.strAt(0)))
            case "lyricsOfSheet": return .string(lyricsOfSheet(try c.args.strAt(0)))
            case "numberLyrics": return .string(numberLyrics(try c.args.strAt(0)).prompt)
            case "nameRepeats": return .string(nameRepeats(try c.args.strAt(0)))
            case "plainTitle": return .string(plainTitle(try c.args.strAt(0)))
            case "firstArtist": return .string(firstArtist(try c.args.strAt(0)))
            case "parseJSON": return jsonInReply(try c.args.strAt(0)) ?? .null
            case "placed":
                let (chart, words) = (try c.args.strAt(0), try c.args.strAt(1))
                return text(cleanPlaced(try c.args.argAt(2), numberLyrics(words), Set(chordsUsed(chart))).flatMap { placedSheet(chart, words, $0) })
            case "pickVersions":
                let all = (try c.args.argAt(0).arrayValue ?? []).map { v in
                    LyricsVersion(id: v["id"]?.numberValue.map { jsNumberString($0) } ?? "", track: v["trackName"]?.stringValue ?? "", artist: v["artistName"]?.stringValue ?? "", album: v["albumName"]?.stringValue ?? "",
                                  seconds: v["duration"]?.numberValue ?? 0, words: v["plainLyrics"]?.stringValue ?? "", timed: v["syncedLyrics"]?.stringValue?.isEmpty == false)
                }
                let q = try c.args.argAt(1)
                return .array(pickVersions(all, title: q["title"]?.stringValue ?? "", artist: q["artist"]?.stringValue ?? "", seconds: q["duration"]?.numberValue ?? 0).map { .number(Double($0.id) ?? -1) })
            case "playerLevel":
                let p = playerLevel(try c.args.argAt(0).arrayValue ?? [], f.clock)
                return .object(["plays": list(p.plays), "learning": list(p.learning), "work": list(p.work)])
            default: throw NoSwiftMatch(fn: c.fn)
            }
        }
    }

    func testNoLineOfTheWordsIsEverLost() throws {
        var tried = 0
        for c in try loadAnswers("lookup").cases where c.fn == "placed" {
            let words = try c.args.strAt(1)
            let num = numberLyrics(words)
            guard let p = cleanPlaced(try c.args.argAt(2), num), let sheet = placedSheet(try c.args.strAt(0), words, p) else { continue }
            tried += 1
            for l in num.lines { XCTAssertTrue(sheet.contains(l.text), "\(c.id): \(l.text)") }
        }
        XCTAssertGreaterThan(tried, 50)
    }

    func testStrangeRepliesNeverStopTheApp() {
        let words = numberLyrics("one two\nthree four\nfive")
        for t in ["{}", #"{"lines":7,"sheet":"x"}"#, #"{"lines":[{"n":1e300,"c":[[1e300,"G"]]},{"n":1,"c":[[-1e300,"G"],[null],[],7]}],"sheet":[{"stanza":1e300},{"stanza":0.5},{"section":"Solo","chords":"G","repeat":1e300},7,null]}"#] {
            XCTAssertNil(cleanPlaced(jsonInReply(t), words))
        }
        _ = buildChart(jsonInReply(#"{"capo":1e300,"strum":7,"sections":[7,null,{"name":[],"chords":{}},{"chords":"G","repeat":1e300}]}"#) ?? .null)
        XCTAssertEqual(pickVersions([LyricsVersion(id: "1", track: "A", artist: "", album: "", seconds: .infinity, words: "la", timed: false)], title: "A").count, 1)
        XCTAssertNil(jsonInReply(String(repeating: "{", count: 3000)))
    }
}
