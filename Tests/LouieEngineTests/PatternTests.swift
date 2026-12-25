import XCTest
@testable import LouieEngine

/// Fill the rest, one test or more for each point of its story. All words are made up.
final class PatternTests: XCTestCase {
    static let song = """
    Capo 2 · Strum: D-DU-UDU

    [Verse 1]
    G              D
    Morning on the river road
          Em      C
    Every light is turning gold
    G                D
    Pack the car and tune it low
    Em            C
    Sing the only song I know

    [Verse 2]
    Evening on the mountain side
    Nothing left for me to hide
    Leave the window open wide
    Let the summer in to ride

    [Verse 3]
    Hold on
    Someone left the lantern on
    Half the night already gone
    Roads are open now for us
    Take me home before the dust

    [Chorus]
    Oh
    Carry me over, carry me over the long low water tonight
    """

    private func over(_ body: String, _ part: Int) -> [[String]] {
        songParts(body)[part].lines.map { l in
            let words = sungWords(l.text)
            return l.chords.map { "\($0.chord) \($0.pos >= words.last!.end ? "end" : words[wordUnder($0.pos, words)!].text)" }
        }
    }
    private func words(_ body: String) -> [[String]] { songParts(body).map { $0.lines.map { $0.text.trimmingCharacters(in: .whitespaces) } } }

    // MARK: 1. Which parts are chosen

    func testPartsShapedAlikeAreChosenAndTheOthersAreListedButOff() {
        let parts = songParts(Self.song)
        XCTAssertEqual(parts.map { $0.name }, ["Verse 1", "Verse 2", "Verse 3", "Chorus"])
        let fits = parts.dropFirst().map { partFit($0, like: parts[0]) }
        XCTAssertEqual(fits.map { $0.on }, [true, true, false])
        XCTAssertEqual(fits.map { $0.more }, [0, 1, -2])
        XCTAssertFalse(fits[2].alike)
    }

    func testAPartWithChordsOfItsOwnIsOff() {
        let parts = songParts("[Verse 1]\nG    D\nOver the hill\n\n[Verse 2]\nC\nUnder the hill")
        let f = partFit(parts[1], like: parts[0])
        XCTAssertTrue(f.alike)
        XCTAssertTrue(f.hasChords)
        XCTAssertFalse(f.on)
    }

    func testPartsAreFoundWithAndWithoutNames() {
        XCTAssertEqual(songParts("one two\nthree four\n\nfive six\nseven eight").map { $0.name }, ["Part 1", "Part 2"])
        XCTAssertEqual(songParts("[Verse]\na b\n[Chorus]\nc d\n[Verse]\ne f\n[Verse]\ng h").map { $0.name }, ["Verse 1", "Chorus", "Verse 2", "Verse 3"])
        XCTAssertEqual(songParts("[Verse 1]\na b\n[Verse 1]\nc d").map { $0.name }, ["Verse 1", "Verse 1 (2)"])
        // couplets stay in the verse they are named in; a new verse after a whole one is its own part
        XCTAssertEqual(songParts("[Verse 1]\na b\nc d\n\ne f\ng h\n\ni j").map { $0.lines.count }, [4, 1])
        XCTAssertEqual(songParts("[Intro]\nG D\n\n[Outro]\ne|---0-----0---|\nB|---1-----1---|").count, 0)
        XCTAssertEqual(songParts("").count, 0)
        XCTAssertEqual(songParts("[Capo 2]\nTuning: Drop D\na b").map { $0.name }, ["Part 1"])
    }

    // MARK: 2. Line by line, and Same every line

    func testLineByLineGivesEachLineItsMatchingLinesChords() {
        let f = fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [1, 2])
        XCTAssertEqual(over(f.body, 1), [["G Evening", "D mountain"], ["Em left", "C me"], ["G Leave", "D open"], ["Em Let", "C in"]])
        XCTAssertEqual(over(f.body, 0), over(Self.song, 0))
        XCTAssertEqual(over(f.body, 3), over(Self.song, 3))
        XCTAssertEqual(f.fresh.count, 8)
    }

    func testSameEveryLineGivesEachLineOneLinesChords() {
        let f = fillRest(Self.song, pattern: nil, from: 0, .sameEveryLine(0), to: [1])
        XCTAssertEqual(over(f.body, 1).map { $0.map { $0.prefix(1) } }, Array(repeating: ["G", "D"], count: 4))
        XCTAssertEqual(over(f.body, 0), over(Self.song, 0), "chords already there stay")
        // the rest of its own part fills up too
        let one = fillRest("[Verse]\nG   D\nOver the hill\nUnder the hill\nPast the mill", pattern: nil, from: 0, .sameEveryLine(0), to: [0])
        XCTAssertEqual(over(one.body, 0), [["G Over", "D the"], ["G Under", "D the"], ["G Past", "D mill"]])
        XCTAssertTrue(one.empty.isEmpty)
        XCTAssertEqual(over(fillRest("[Verse 1]\nG\nOver\nUnder\n[Verse 2]\nPast", pattern: nil, from: 0, .sameEveryLine(0), to: [1]).body, 0), [["G Over"], []], "but only when it is asked for")
    }

    // MARK: 3. The word nearest the same syllable

    func testSyllablesAreCountedAboutRight() {
        let known: [(String, Int)] = [
            ("road", 1), ("Morning", 2), ("river", 2), ("Every", 2), ("evening", 2), ("mountain", 2), ("the", 1), ("me", 1), ("Take", 1), ("home", 1), ("little", 2),
            ("table", 2), ("whole", 1), ("walked", 1), ("wanted", 2), ("wishes", 2), ("times", 1), ("horses", 2), ("someone", 2), ("lonely", 2), ("somewhere", 2),
            ("going", 2), ("playing", 2), ("already", 3), ("beautiful", 3), ("yesterday", 3), ("nation", 2), ("radio", 3), ("I'm", 1), ("don't", 1), ("smile", 1),
            ("oh,", 1), ("long-lost", 2), ("—", 0), ("...", 0), ("caf\u{E9}", 2), ("7", 1), ("anyone", 3), ("lantern", 2), ("window", 2), ("fire", 1), ("hmm", 1)
        ]
        let wrong = known.filter { wordSyllables($0.0) != $0.1 }.map { "\($0.0): \(wordSyllables($0.0)), not \($0.1)" }
        XCTAssertEqual(wrong, [])
    }

    func testAChordLandsOnTheStartOfTheWordNearestItsSyllable() {
        let row = [Beat(chord: "G", at: 0), Beat(chord: "D", at: 4)]
        XCTAssertEqual(place(row, over: "Evening on the mountain side", apart: true).map { $0.pos }, [0, 15])
        // a tie goes to the earlier word
        XCTAssertEqual(place([Beat(chord: "D", at: 1)], over: "Morning road", apart: true).map { $0.pos }, [0])
        // a dash is never landed on, and an indent is passed over
        XCTAssertEqual(place([Beat(chord: "D", at: 1)], over: "  Oh — my", apart: true).map { $0.pos }, [7])
    }

    func testChordsKeepTheirOrderAndNeverShareAPlace() {
        let row = [Beat(chord: "Cmaj7", at: 0), Beat(chord: "G", at: 1), Beat(chord: "Am", at: 2), Beat(chord: "D", at: nil)]
        for text in ["I am", "I", "Oh my darling how I miss you", "a b c d e f g h i j"] {
            for apart in [true, false] {
                let p = place(row, over: text, apart: apart)
                XCTAssertEqual(p.map { $0.chord }, ["Cmaj7", "G", "Am", "D"])
                for (a, b) in zip(p, p.dropFirst()) { XCTAssertGreaterThanOrEqual(b.pos, a.pos + (apart ? a.chord.count + 1 : 1), "\(text) \(p)") }
                XCTAssertGreaterThanOrEqual(p[3].pos, text.count, "a chord after the last word stays after it")
            }
        }
    }

    // MARK: 4. Extra lines

    func testExtraLinesStayEmptyAndAreNamed() {
        let f = fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [1, 2])
        XCTAssertEqual(over(f.body, 2).map { $0.count }, [0, 2, 2, 2, 2], "the short line is the extra one")
        XCTAssertEqual(f.empty, [LineSpot(part: 2, line: 0)])
        let long = fillRest("[Verse 1]\nG\nOver the hill\n[Verse 2]\nUnder the hill\nPast the mill", pattern: nil, from: 0, .lineByLine, to: [1])
        XCTAssertEqual(over(long.body, 1), [["G Under"], []])
    }

    // MARK: 5. Nothing is kept until it is, and any part can be skipped

    func testASkippedPartIsLeftAlone() {
        let both = fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [1, 2])
        let one = fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [2])
        XCTAssertTrue(over(one.body, 1).allSatisfy { $0.isEmpty })
        XCTAssertEqual(over(one.body, 2), over(both.body, 2))
    }

    func testAChordSlidInThePreviewStaysWhereItWasPut() throws {
        let own = [ChordSpot(pos: 8, chord: "G"), ChordSpot(pos: 24, chord: "D")]
        let f = fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [1, 2], slid: [LineSpot(part: 1, line: 0): own])
        XCTAssertEqual(songParts(f.body)[1].lines[0].chords, own)
        XCTAssertEqual(PatternRecord(f.pattern, songParts(f.body)).groups[0].parts[1].hand, [0], "and is the player's own from then on")
    }

    // MARK: 6. Moving a chord later

    private func filled() -> Filled { fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [1, 2]) }
    private func line(_ body: String, _ part: Int, _ n: Int) -> Int { songParts(body)[part].lines[n].line }

    func testAMoveInARepeatedPartCanGoToEveryVerse() throws {
        let f = filled()
        let l = line(f.body, 0, 0)
        let after = moveChord(f.body, line: l, nth: 1, to: 11)
        XCTAssertEqual(over(after, 0)[0], ["G Morning", "D the"])
        let s = try XCTUnwrap(spreadMove(before: f.body, after: after, line: l, pattern: f.pattern))
        XCTAssertEqual(s.parts, ["Verse 2", "Verse 3"])
        XCTAssertEqual(over(s.body, 0)[0], ["G Morning", "D the"])
        XCTAssertEqual(over(s.body, 1)[0], ["G Evening", "D the"])
        XCTAssertEqual(over(s.body, 2)[1], ["G Someone", "D the"])
        XCTAssertEqual(Array(over(s.body, 1).dropFirst()), Array(over(f.body, 1).dropFirst()), "other lines stay")
        // and it can be moved again, from any of them
        let l2 = line(s.body, 1, 0)
        let again = moveChord(s.body, line: l2, nth: 1, to: 24)
        XCTAssertEqual(spreadMove(before: s.body, after: again, line: l2, pattern: s.pattern)?.parts, ["Verse 1", "Verse 3"])
    }

    func testALineChangedByHandIsNeverOverwritten() throws {
        let f = filled()
        // moved in Verse 2, just here
        let l2 = line(f.body, 1, 0)
        let body = moveChord(f.body, line: l2, nth: 1, to: 24)
        let pattern = keepJustHere(body, line: l2, pattern: f.pattern)
        // then in Verse 1, every verse, to where Verse 2's already is and on
        var (now, p) = (body, pattern)
        for to in [18, 11] {
            let l1 = line(now, 0, 0)
            let after = moveChord(now, line: l1, nth: 1, to: to)
            let s = try XCTUnwrap(spreadMove(before: now, after: after, line: l1, pattern: p))
            XCTAssertEqual(s.parts, ["Verse 3"])
            XCTAssertEqual(over(s.body, 1)[0], ["G Evening", "D side"])
            (now, p) = (s.body, s.pattern)
        }
        // filling it again keeps it too
        let again = fillRest(now, pattern: p, from: 0, .lineByLine, to: [1, 2])
        XCTAssertEqual(over(again.body, 1)[0], ["G Evening", "D side"])
        // a move on the line itself asks nothing
        XCTAssertNil(spreadMove(before: now, after: moveChord(now, line: line(now, 1, 0), nth: 1, to: 8), line: line(now, 1, 0), pattern: p))
    }

    func testALineChangedInEditSongIsNotOverwrittenEither() throws {
        let f = filled()
        let l2 = line(f.body, 1, 0)
        let edited = moveChord(f.body, line: l2, nth: 1, to: 24) // nothing noted in the record
        let l1 = line(edited, 0, 0)
        let s = try XCTUnwrap(spreadMove(before: edited, after: moveChord(edited, line: l1, nth: 1, to: 11), line: l1, pattern: f.pattern))
        XCTAssertEqual(over(s.body, 1)[0], ["G Evening", "D side"])
        XCTAssertEqual(over(s.body, 2)[1], ["G Someone", "D the"])
    }

    func testAnOldRecordIsIgnoredWhenTheWordsHaveChanged() {
        let f = filled()
        let changed = f.body.replacingOccurrences(of: "Evening on", with: "Sunrise on")
        let l1 = line(changed, 0, 0)
        XCTAssertEqual(spreadMove(before: changed, after: moveChord(changed, line: l1, nth: 1, to: 11), line: l1, pattern: f.pattern)?.parts, ["Verse 3"])
        // a new verse in front moves the parts along, and they are still found
        let longer = "[Verse 0]\nA brand new line\n\n" + f.body
        let l = line(longer, 1, 0)
        XCTAssertEqual(spreadMove(before: longer, after: moveChord(longer, line: l, nth: 1, to: 11), line: l, pattern: f.pattern)?.parts, ["Verse 2", "Verse 3"])
    }

    func testAPartThatSharesNoPatternAsksNothing() {
        let f = fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [])
        XCTAssertNil(f.pattern)
        let l = line(Self.song, 0, 0)
        XCTAssertNil(spreadMove(before: Self.song, after: moveChord(Self.song, line: l, nth: 1, to: 11), line: l, pattern: nil))
        for bad in ["7", "[]", "{}", "[{}]", #"[{"rows":[[["G",0]]],"parts":[{"i":0,"w":"x","take":[9]}]}]"#, #"[{"rows":"no","parts":[1,null,{"i":-4}]}]"#] {
            XCTAssertNil(spreadMove(before: Self.song, after: moveChord(Self.song, line: l, nth: 1, to: 11), line: l, pattern: try? Json.parse(bad)))
        }
    }

    func testPartsFilledLaterJoinTheSamePattern() throws {
        let first = fillRest(Self.song, pattern: nil, from: 0, .lineByLine, to: [1])
        let then = fillRest(first.body, pattern: first.pattern, from: 0, .lineByLine, to: [2])
        let l = line(then.body, 0, 0)
        XCTAssertEqual(spreadMove(before: then.body, after: moveChord(then.body, line: l, nth: 1, to: 11), line: l, pattern: then.pattern)?.parts, ["Verse 2", "Verse 3"])
    }

    func testSameEveryLineMovesTogether() throws {
        let f = fillRest("[Verse]\nG   D\nOver the hill\nUnder the hill\nPast the mill", pattern: nil, from: 0, .sameEveryLine(0), to: [0])
        let l = line(f.body, 0, 0)
        let s = try XCTUnwrap(spreadMove(before: f.body, after: moveChord(f.body, line: l, nth: 1, to: 9), line: l, pattern: f.pattern))
        XCTAssertEqual(s.parts, [])
        XCTAssertEqual(over(s.body, 0), [["G Over", "D hill"], ["G Under", "D hill"], ["G Past", "D mill"]])
    }

    // MARK: 7. The words never change

    func testTheWordsNeverChange() {
        let bodies = [
            Self.song,
            "[Verse 1]\n[G]Over the [D]hill\n[Verse 2]\nUnder the hill\n[Chorus]\nSing [low] and slow",
            "[V1]\n(G)  N.C.\nCaf\u{E9} on the \u{1F3B8} hill\n\n[V2]\n  Indented words here  \n\n[V3]\n[C]Inline [Am7]already\nA\n\n[V4]\nAm\nG",
            "One\u{A0}two\nG  C\nthree four\n\nfive\n\n\nsix seven\r\neight",
            "[Verse 1]\nBb/D       F#m7b5 G\nLa la la la la\n[Verse 2]\nMm\n[Verse 3]\nBe\n[A]\n[Verse 4]\n\u{30CF}\u{30ED}\u{30FC} world"
        ]
        for b in bodies {
            let parts = songParts(b)
            for from in parts.indices {
                for way in [FillWay.lineByLine] + parts[from].lines.indices.map({ .sameEveryLine($0) }) {
                    let f = fillRest(b, pattern: nil, from: from, way, to: Set(parts.indices))
                    XCTAssertEqual(words(f.body), words(b))
                    for s in f.fresh { XCTAssertFalse(songParts(f.body)[s.part].lines[s.line].chords.isEmpty) }
                    for p in parts { for l in songParts(f.body)[p.id].lines where !l.chords.isEmpty {
                        let after = moveChord(f.body, line: l.line, nth: 0, to: jsLen(l.text) / 2)
                        if let s = spreadMove(before: f.body, after: after, line: l.line, pattern: f.pattern) { XCTAssertEqual(words(s.body), words(b)) }
                    } }
                }
            }
        }
    }

    // MARK: The saved field

    func testThePatternSurvivesImportAndBackup() throws {
        let f = filled()
        let song = Json.object(["id": .string("a"), "title": .string("Made up"), "body": .string(f.body), "pattern": try XCTUnwrap(f.pattern)])
        let clock = Clock(now: 1_766_600_000_000, zone: TimeZone(identifier: "UTC")!)
        let file = Json.object(["songs": .array([song]), "sizes": .num(2)])
        let once = try XCTUnwrap(cleanImport(try Json.parse(file.stringify()), clock))
        XCTAssertEqual(once.data["songs"]?[0]?["pattern"], f.pattern)
        let back = try XCTUnwrap(cleanImport(try Json.parse(backupOf(once.data, extras: once.extras, [:]).stringify()), clock))
        XCTAssertEqual(back.data["songs"]?[0]?["pattern"], f.pattern)
        XCTAssertEqual(back.data["songs"]?[0]?["body"], song["body"])
        XCTAssertFalse(f.pattern!.stringify().contains("mountain"), "no words in the record")
        XCTAssertEqual(PatternRecord(f.pattern, songParts(f.body)).json, f.pattern, "it reads back as it was written")
    }

    func testAnOlderSongIsUnaffected() throws {
        let clock = Clock(now: 1_766_600_000_000, zone: TimeZone(identifier: "UTC")!)
        let r = try XCTUnwrap(cleanImport(try Json.parse(#"{"songs":[{"id":"a","body":"G\nOver the hill"}],"sizes":2}"#), clock))
        XCTAssertNil(r.data["songs"]?[0]?["pattern"])
        XCTAssertNil(keepJustHere("G\nOver the hill", line: 1, pattern: nil))
    }

    func testAChordNeverLandsInsideAnEmoji() {
        let moved = moveChord("[G]🎸 hill [C]road", line: 0, nth: 1, to: 0)
        XCTAssertEqual(moved, "[G]🎸[C] hill road")
        XCTAssertEqual(songParts(moved)[0].lines[0].text, "🎸 hill road")
    }

    func testHostileNumbersAreHarmless() throws {
        let body = "[Verse 1]\n[G]Made up [C]words\n\n[Verse 2]\nOther made up words"
        let good = try XCTUnwrap(fillRest(body, pattern: nil, from: 0, .lineByLine, to: [1]).pattern)
        XCTAssertNotNil(good)
        for n in ["-1", "1e300", "9007199254740991", "-9e15", "0.5", "null", "\"x\"", "[]"] {
            let bad = try Json.parse("[{\"rows\":[[[\"G\",\(n)]]],\"parts\":[{\"i\":\(n),\"w\":\"x\",\"take\":[\(n)],\"hand\":[\(n)]}]}]")
            let f = fillRest(body, pattern: bad, from: 0, .lineByLine, to: [1])
            XCTAssertEqual(songParts(f.body).map { $0.lines.map { $0.text } }, songParts(body).map { $0.lines.map { $0.text } })
            _ = spreadMove(before: f.body, after: moveChord(f.body, line: 1, nth: 1, to: 5), line: 1, pattern: bad)
            _ = keepJustHere(f.body, line: 1, pattern: bad)
        }
    }
}
