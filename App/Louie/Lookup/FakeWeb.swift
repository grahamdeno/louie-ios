import Foundation
import LouieEngine

// Answers for pictures and tests, with an old song in the public domain. Only a test launch uses it, and nothing is sent.

#if DEBUG
struct FakeWeb: Web {
    /// What to pretend: "offline", "nowords", "nochords", "badkey", "slow", or nothing for a good answer.
    var mode = Demo.value("LOUIE_LOOKUP") ?? ""

    static let words = "Down in the valley, the valley so low\nHang your head over, hear the wind blow\n\nHear the wind blow, dear, hear the wind blow\nHang your head over, hear the wind blow\n\nRoses love sunshine, violets love dew\nAngels in heaven know I love you"
    /// When the made-up song's lines are sung.
    static let boats = "[00:06.00] Paper boats along the gutter\n[00:10.00] Every one without a name\n[00:14.00] Sailing off to find the river\n[00:20.00] Paper planes above the rooftops\n[00:24.00] Every one without a crew\n[00:28.00] Sailing down to find a window\n[00:34.00] Oh, rain\n[00:37.00] Come and carry me\n[00:42.00] Paper stars along the ceiling\n[00:46.00] Every one a little torn\n[00:50.00] Sailing on to find the morning\n[00:54.00] And the boats come home"
    static let chart = #"Here is the chart: {"found":true,"title":"Down in the Valley","artist":"Traditional","album":"Old Songs","duration":150,"key":"G","capo":2,"tuning":"standard","bpm":92,"strum":"D-DU-UDU","sections":[{"name":"Intro","chords":"G D7 G","repeat":1},{"name":"Verse","chords":"G D7 D7 G","repeat":2},{"name":"Chorus","chords":"G D7 D7 G","repeat":1}],"confidence":"high"}"#
    static let placed = #"{"found":true,"sheet":[{"section":"Intro","chords":"G D7 G","repeat":1},{"section":"Verse 1","stanza":1},{"section":"Chorus","stanza":2},{"section":"Verse 2","stanza":3}],"lines":[{"n":1,"c":[[1,"G"],[8,"D7"]]},{"n":2,"c":[[3,"D7"],[8,"G"]]},{"n":3,"c":[[1,"G"],[8,"D7"]]},{"n":4,"c":[[3,"D7"],[8,"G"]]},{"n":5,"c":[[1,"G"],[6,"D7"]]},{"n":6,"c":[[1,"D7"],[6,"G"]]}],"confidence":"high"}"#

    func send(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await Task.sleep(for: .milliseconds(mode == "slow" ? 60_000 : 300))
        if mode == "offline" { throw LookupProblem.offline }
        func answer(_ j: Json, _ code: Int = 200) -> (Data, HTTPURLResponse) { (Data(j.stringify().utf8), HTTPURLResponse(url: r.url!, statusCode: code, httpVersion: nil, headerFields: nil)!) }
        if r.url?.host == "lrclib.net" {
            if r.url?.path.hasSuffix("/get") == true {
                return mode == "notimes" || !(r.url?.query ?? "").contains("Paper") ? answer(.object([:]), 404)
                    : answer(.object(["id": .num(9), "duration": .num(62), "syncedLyrics": .string(Self.boats)]))
            }
            if mode == "nowords" { return answer(.array([])) }
            func version(_ id: Int, _ album: String, _ seconds: Int) -> Json {
                .object(["id": .num(id), "trackName": .string("Down in the Valley"), "artistName": .string("Traditional"), "albumName": .string(album), "duration": .num(seconds), "plainLyrics": .string(Self.words), "syncedLyrics": .string("")])
            }
            return answer(.array([version(1, "Porch Songs", 151), version(2, "Live at the Pier", 201)]))
        }
        if r.url?.path.hasSuffix("models") == true { return mode == "badkey" ? answer(.object([:]), 401) : answer(.object(["data": .array([])])) }
        let sent = String(decoding: r.httpBody ?? Data(), as: UTF8.self)
        let text = sent.contains("You place a song's chords") ? Self.placed : mode == "nochords" ? #"{"found":false}"# : Self.chart
        return answer(.object(["stop_reason": .string("end_turn"), "content": .array([
            .object(["type": .string("web_search_tool_result"), "content": .array([.object(["type": .string("web_search_result"), "url": .string("https://example.com/valley"), "title": .string("Down in the Valley chords")])])]),
            .object(["type": .string("text"), "text": .string(text)])
        ])]))
    }
}
#endif
