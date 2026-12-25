import Foundation
import LouieEngine

/// How hard the chart should be.
enum ChartLevel: String, CaseIterable, Identifiable {
    case easy, mine, rec
    var id: String { rawValue }
    var name: String { switch self { case .easy: return "Easy"; case .mine: return "My level"; case .rec: return "As recorded" } }
}

/// A song's chart as it came back: chords and section names only.
struct SongChart: Equatable {
    var title: String
    var artist: String
    var album = ""
    var seconds = 0.0
    var key = ""
    var capo = 0
    var tuning = ""
    var bpm = 0.0
    var confidence = ""
    var body: String
    var sources: [Source] = []

    struct Source: Equatable, Identifiable { let url: URL; let title: String; var id: URL { url } }
}

/// Reads chord sites through Claude, with the player's own key. It never writes lyrics: it answers with chords, section names and positions.
struct ChordFinder {
    let web: Web
    let key: String
    /// The model and the search are the ones the web app uses.
    static let model = "claude-sonnet-5-5"
    static let api = URL(string: "https://api.anthropic.com/v1")!

    /// Asks whether the key works. This costs nothing.
    func check() async throws {
        var r = URLRequest(url: Self.api.appendingPathComponent("models"))
        r.timeoutInterval = 20
        try await _ = send(r)
    }

    func chart(title: String, artist: String, level: ChartLevel, player: PlayerLevel) async throws -> SongChart {
        var ask = "Song: \(title)" + (artist.isEmpty ? "" : " by \(artist)")
        if level == .mine {
            ask += "\nChords I play: " + (player.plays.isEmpty ? "a few open chords" : player.plays.joined(separator: " "))
            if !player.learning.isEmpty { ask += "\nChords I'm learning: " + player.learning.joined(separator: " ") }
            if !player.work.isEmpty { ask += "\nChanges I'm working on: " + player.work.joined(separator: ", ") }
        }
        let (text, sources) = try await self.ask(Self.chartRules + "\n" + Self.levelRules(level), ask, tokens: 6000, searches: 4)
        guard let j = jsonInReply(text) else { throw LookupProblem.unclear }
        guard j["found"] == .bool(true) else { throw LookupProblem.notFound }
        let body = buildChart(j)
        guard body.contains("[") else { throw LookupProblem.unclear }
        func short(_ k: String, _ n: Int) -> String { String((j[k]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(n)) }
        func number(_ k: String, _ top: Double) -> Double { let d = j[k]?.numberValue ?? 0; return d.isFinite ? min(top, max(0, d)) : 0 }
        let t = short("title", 80), a = short("artist", 80), k = short("key", 4), tuning = short("tuning", 12)
        return SongChart(title: t.isEmpty ? String(title.prefix(80)) : t, artist: a.isEmpty ? String(artist.prefix(80)) : a, album: short("album", 80), seconds: number("duration", 1800),
                         key: isChord(k) ? k : "", capo: bodyCapo(body), tuning: tunings[tuning] != nil ? tuning : "", bpm: number("bpm", 400), confidence: short("confidence", 6), body: body, sources: sources)
    }

    /// Where each of the chart's chords falls in the words, or nil when the chord sites don't say.
    func place(_ chart: SongChart, words: String) async throws -> Placed? {
        let num = numberLyrics(words)
        if num.lines.count < 2 { return nil }
        let plain = chartOfSheet(chart.body)
        let ask = "Song: \(chart.title)" + (chart.artist.isEmpty ? "" : " by \(chart.artist)") + "\n\nChord chart:\n\(plain.isEmpty ? chart.body : plain)\n\nLyrics:\n\(num.prompt)"
        let (text, _) = try await self.ask(Self.placeRules, ask, tokens: 8000, searches: 3)
        return cleanPlaced(jsonInReply(text), num, Set(chordsUsed(chart.body)))
    }

    // MARK: The request

    private func ask(_ rules: String, _ content: String, tokens: Int, searches: Int) async throws -> (String, [SongChart.Source]) {
        var messages: [Json] = [.object(["role": .string("user"), "content": .string(content)])]
        var blocks: [Json] = []
        // a long search can pause; send back what came so far and it carries on
        for _ in 0..<4 {
            var r = URLRequest(url: Self.api.appendingPathComponent("messages"))
            r.httpMethod = "POST"
            r.timeoutInterval = 300
            r.setValue("application/json", forHTTPHeaderField: "content-type")
            r.httpBody = Data(Json.object([
                "model": .string(Self.model), "max_tokens": .num(tokens), "system": .string(rules), "messages": .array(messages),
                "tools": .array([.object(["type": .string("web_search_20250305"), "name": .string("web_search"), "max_uses": .num(searches)])])
            ]).stringify().utf8)
            let j = try await send(r)
            let c = j["content"]?.arrayValue ?? []
            blocks += c
            let stop = j["stop_reason"]?.stringValue
            if stop == "refusal" { throw LookupProblem.refused }
            guard stop == "pause_turn" else { break }
            messages.append(.object(["role": .string("assistant"), "content": .array(c)]))
        }
        let text = blocks.filter { $0["type"]?.stringValue == "text" }.compactMap { $0["text"]?.stringValue }.joined()
        var sources: [SongChart.Source] = []
        for b in blocks where b["type"]?.stringValue == "web_search_tool_result" {
            for x in b["content"]?.arrayValue ?? [] {
                guard let s = x["url"]?.stringValue, let u = URL(string: s), u.scheme == "https", u.host != nil, !sources.contains(where: { $0.url == u }) else { continue }
                sources.append(.init(url: u, title: String((x["title"]?.stringValue ?? u.host ?? "").prefix(60))))
            }
        }
        return (text, Array(sources.prefix(3)))
    }

    private func send(_ request: URLRequest) async throws -> Json {
        var r = request
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        let (d, h) = try await web.send(r)
        let j = try? Json.parse(String(decoding: d, as: UTF8.self))
        if h.statusCode == 200 { if let j { return j }; throw LookupProblem.unclear }
        let said = (j?["error"]?["message"]?.stringValue ?? "").lowercased()
        switch h.statusCode {
        case 400 where said.contains("web search"): throw LookupProblem.searchOff
        case 400 where said.contains("credit") || said.contains("billing") || said.contains("balance"), 402: throw LookupProblem.noCredit
        case 401: throw LookupProblem.badKey
        case 403: throw LookupProblem.notAllowed
        case 429: throw LookupProblem.limit
        case 500...: throw LookupProblem.busy
        default: throw LookupProblem.failed(h.statusCode)
        }
    }
}

// MARK: What Claude is asked, word for word as in the web app

extension ChordFinder {
    static let chartRules = #"""
    You find how to play one song on guitar, using web search (chord and tab sites, songbooks), and reply with JSON only, no other text:
    {"found": boolean, "title": string, "artist": string, "album": string, "duration": number, "key": string, "capo": number, "tuning": "standard"|"dropd"|"halfdown"|"wholedown"|"dadgad"|"openg"|"opend", "bpm": number, "strum": string, "sections": [{"name": string, "chords": string, "repeat": number}], "confidence": "high"|"medium"|"low"}
    - Never include lyrics or any words from the song, not even a short phrase. Only chord names and section names.
    - "sections": in the order played, each occurrence listed (Intro, Verse, Pre-Chorus, Chorus, Bridge, Solo, Outro). "chords": the chord names for one pass, space separated, like "G D Em C". "repeat": how many times that pass is played in a row.
    - "key": the key the song sounds in. "capo": use one when the recording, or the common way to play it, does; 0 otherwise.
    - "strum": one bar of the rhythm in eighth notes, with D (down), U (up), x (a muted strum) and - (a held beat), like "D-DU-UDU" or "DxUxDxUx". If the song is fingerpicked, "Fingerpicked: " and the pattern in a few words. "" if unsure. "bpm": the tempo, or 0 if unsure.
    - "album": the studio album (or single) the song first came out on, or "". "duration": that recording's length in seconds, or 0 if unsure.
    - If you can't find the song, set "found" to false.
    """#

    static func levelRules(_ l: ChartLevel) -> String {
        switch l {
        case .easy: return #"- Level: easy. The simplest common version: open chords, a capo where it keeps the shapes open, and easy stand-ins for hard chords (for example Fmaj7 or a small F for F). A plain strum. Write the plain chord where most sites do (D, not D/F# or Dsus4)."#
        case .mine: return #"- Level: the player's own, with a small stretch. Keep the song in chords they play wherever the recording allows. Where the recording uses a barre chord (F, Bm, B, F#m, C#m, Gm), use it instead of an easy stand-in. At most two chords they don't play yet. Write the plain chord where most sites do (D, not D/F# or Dsus4); a slash, sus or add chord only where most sites write it. The strum as the recording has it, with its muted strums and pushes."#
        case .rec: return #"- Level: as recorded. The chords the recording actually uses, barre chords, sevenths, sus, add9 and slash chords included, in the key it sounds in. The rhythm as played."#
        }
    }

    static let placeRules = #"""
    You place a song's chords over its lyrics the way guitar chord sites show them: each chord written over the word where the change happens. Use web search to read chord sites for this song. You get the song's chord chart (its sections and the chords each one plays, in order, with no positions) and its lyrics as numbered lines, with each word numbered in brackets. Reply with JSON only, no other text:
    {"found": boolean, "sheet": [{"section": string, "chords": string, "repeat": number} or {"section": string, "stanza": number, "from": number, "to": number}], "lines": [{"n": number, "c": [[number, string]]}], "confidence": "high"|"medium"|"low"}
    - Refer to the words only by line number and word number. Don't write any of the lyrics in your reply.
    - "sheet": the whole song in the order it's played, every section the chord sites show (Intro, Verse, Pre-Chorus, Chorus, Bridge, Solo, Outro). A part with no singing is {"section", "chords", "repeat"}: the chords of one pass, space separated, and how many passes are played in a row (an intro the sites write out four times is "repeat": 4). A sung part is {"section", "stanza"} with the stanza number you were given; a stanza can appear more than once only if it's sung again. When one stanza holds two sections (a Pre-Chorus and then the Chorus), give each its own part with "from" and "to", the first and last line numbers of that part; leave them out for a whole stanza.
    - "lines": for each sung line, the chords played on it, as [word number, chord name], in the order they're played. Several chords can share a word number: a line the chord sites write as "F Am G" over empty space, with the words indented after it, is [[0, "F"], [0, "Am"], [0, "G"]]. Never spread such chords over the first words, and keep the whole run on its own line: don't move its first chord to the end of the line before.
    - Timing matters, so mark where nobody is singing. Use word 0 for a chord played before the singing on that line starts (chord sites show it over empty space with the words indented, or at the start of a line that begins after a pause). Use the word number after the line's last word for a chord played after the line is sung, in the gap before the next line. Otherwise use the word the change lands on.
    - A row of chords alone between two sung lines belongs to the line before it, after its last word.
    - Leave out a line only when no chord is played on it at all (the chord before keeps ringing). A line that plays the same chords as the line before still lists them.
    - The chart gives one pass of each section's chords. How many times they go round, and how many chords fall on each line, come from the chord sites, not from the chart.
    - Use the chord names from the chart exactly (its key and capo). Don't add, swap or respell chords.
    - Where sources disagree, follow Ultimate Guitar's official or highest-rated version, then most of the others. If you can't tell where the chords fall, set "found" to false.
    """#
}
