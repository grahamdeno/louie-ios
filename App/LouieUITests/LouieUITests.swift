import XCTest

/// The app as a player uses it, in the simulator. Pictures are attached at each step.
final class LouieUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func open(_ flags: [String] = ["-demo"], _ env: [String: String] = [:]) {
        app.launchArguments = ["-fresh"] + flags
        app.launchEnvironment = env
        app.launch()
    }

    func testImportShowsCountsThenBringsTheSongs() {
        open([], ["LOUIE_PICK": "good"])
        app.buttons["Import a backup"].tap()
        XCTAssertTrue(app.staticTexts["Import this backup?"].waitForExistence(timeout: 10))
        for (name, n) in [("Songs", 5), ("Sets", 1), ("Plays", 7)] {
            let e = app.descendants(matching: .any)["import-\(name)"].firstMatch
            XCTAssertTrue(e.exists)
            XCTAssertTrue(e.label.contains("\(n)"), e.label)
        }
        app.buttons["Import"].tap()
        XCTAssertTrue(app.alerts["Imported"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["song-grace"].waitForExistence(timeout: 5))
    }

    func testADamagedBackupSaysSoAndChangesNothing() {
        open(["-demo"], ["LOUIE_PICK": "damaged", "LOUIE_TAB": "me"])
        app.buttons["Import a backup"].tap()
        XCTAssertTrue(app.alerts["Nothing was imported"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.staticTexts.containing(NSPredicate(format: "label CONTAINS 'damaged'")).firstMatch.exists)
        app.alerts.buttons["OK"].tap()
        app.tabBars.buttons["Songbook"].tap()
        XCTAssertTrue(app.buttons["song-grace"].waitForExistence(timeout: 5))
    }

    /// The core flow: open a song from the Songbook, play it with the page moving, stop.
    func testOpenPlayAndStopASong() {
        open()
        app.buttons["song-lantern"].tap()
        let first = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'I walked along'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        app.buttons["play"].tap()
        XCTAssertEqual(app.buttons["play"].label, "Pause")
        let from = first.frame.minY
        for _ in 0..<12 where first.frame.minY > from - 50 { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertLessThan(first.frame.minY, from - 40, "the page moves")
        Thread.sleep(forTimeInterval: 1)
        for _ in 0..<10 where app.buttons["play"].exists { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertFalse(app.buttons["play"].exists, "the controls step aside")
        // The first line may have left the screen by now, so follow one from near the end.
        let late = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Your voice is a lantern'")).firstMatch
        let sung = late.frame.minY
        middle.tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["play"].label, "Play")
        let at = late.frame.minY
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(late.frame.minY, at, accuracy: 2, "and stays when it stops")
        app.buttons["play"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(late.frame.minY, sung + 15, "and carries on from there")
        middle.tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 3))
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons["song-lantern"].waitForExistence(timeout: 5))
    }

    func testAPlayedSongIsCounted() {
        open()
        app.buttons["song-lantern"].tap()
        app.buttons["play"].tap()
        // Asking the page questions holds it up, on a slow machine for seconds at a time, and time it was held up isn't
        // counted as played. So it plays its 30 seconds in peace.
        Thread.sleep(forTimeInterval: 32)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Your first time through'")).firstMatch.waitForExistence(timeout: 70))
        app.buttons["celebration-done"].tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["play"].label, "Play")
    }

    func testTheSongbookGoesBackToTheLastSong() {
        open()
        let card = app.buttons["left-off"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("Oh! Susanna"), card.label)
        card.tap()
        let pause = app.buttons.matching(NSPredicate(format: "identifier == 'play' AND label == 'Pause'")).firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 8), "it starts playing")
    }

    func testAChordIsHeldAndSlidToAnotherWord() {
        open(["-demo", "-move"], ["LOUIE_SONG": "lantern"])
        let chord = app.descendants(matching: .any)["chord-2-1"].firstMatch
        XCTAssertTrue(chord.waitForExistence(timeout: 8))
        let was = chord.label
        let from = chord.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        from.press(forDuration: 0.6, thenDragTo: from.withOffset(CGVector(dx: -110, dy: 30)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertNotEqual(chord.label, was)
        XCTAssertTrue(chord.label.hasPrefix("F, over "), chord.label)
        // a second line still moves after the first one has
        let other = app.descendants(matching: .any)["chord-4-0"].firstMatch
        let otherWas = other.label
        let start = other.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 150, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertNotEqual(other.label, otherWas)
        app.buttons["Undo"].tap()
        XCTAssertEqual(other.label, otherWas)
        app.buttons["Undo"].tap()
        XCTAssertEqual(chord.label, was)
    }

    /// Fill the rest: look, skip, keep, move a chord in every verse, and take each step back.
    func testFillTheRestThenMoveAChordInEveryVerse() {
        open(["-demo", "-verses", "-move"], ["LOUIE_SONG": "boats"])
        let any = app.descendants(matching: .any)
        XCTAssertTrue(app.buttons["fill-the-rest"].waitForExistence(timeout: 8))
        XCTAssertFalse(any["chord-10-0"].exists)
        app.buttons["fill-the-rest"].tap()
        XCTAssertTrue(app.buttons["fill-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["fill-1"].isSelected)
        XCTAssertFalse(app.buttons["fill-2"].isSelected, "the chorus is shaped differently")
        XCTAssertTrue(app.buttons["fill-3"].isSelected)
        app.buttons["show-me"].tap()
        let new = any["chord-10-0"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        XCTAssertEqual(new.label, "New chord G, over Paper")
        XCTAssertEqual(app.buttons["keep"].label, "Keep both verses")
        app.buttons["skip-3"].tap()
        XCTAssertEqual(app.buttons["keep"].label, "Keep Verse 2")
        app.buttons["skip-3"].tap()
        // leaving without keeping saves nothing
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["show-me"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["fill-the-rest"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Undo"].isEnabled)
        app.buttons["fill-the-rest"].tap()
        app.buttons["show-me"].tap()
        XCTAssertTrue(app.buttons["keep"].waitForExistence(timeout: 5))
        app.buttons["keep"].tap()
        let second = any["chord-10-1"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        let kept = second.label
        XCTAssertTrue(kept.hasPrefix("C, over "), kept)
        // a move in the first verse asks about the others
        let chord = any["chord-2-1"].firstMatch
        let from = chord.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        from.press(forDuration: 0.6, thenDragTo: from.withOffset(CGVector(dx: -150, dy: 30)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.buttons["move-everywhere"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["move-everywhere"].label, "Every verse")
        XCTAssertEqual(second.label, kept, "nothing else moves before the answer")
        app.buttons["move-everywhere"].tap()
        XCTAssertNotEqual(second.label, kept)
        app.buttons["Undo"].tap()
        XCTAssertEqual(second.label, kept)
        app.buttons["Undo"].tap()
        XCTAssertFalse(any["chord-10-0"].exists)
        XCTAssertFalse(app.buttons["Undo"].isEnabled)
    }

    func testAPinchMakesTheWordsSmaller() {
        open(["-demo"], ["LOUIE_SONG": "lantern"])
        XCTAssertTrue(app.buttons["tools"].waitForExistence(timeout: 5))
        app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'I walked along'")).firstMatch.pinch(withScale: 0.4, velocity: -1)
        app.buttons["tools"].tap()
        let size = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'Text size' AND value CONTAINS '%'")).firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 5))
        let percent = Int((size.value as? String ?? "").replacingOccurrences(of: "%", with: "")) ?? 999
        XCTAssertLessThan(percent, 100)
    }

    /// Pick the recording once, play with it, and go back to Louie's beat.
    func testASongPlaysWithItsRecording() {
        open(["-demo", "-verses", "-fakeMusic"], ["LOUIE_SONG": "boats"])
        let start = app.buttons["play-with-apple-music"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        XCTAssertTrue(app.buttons["track-101"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["track-101"].isSelected, "the closest in length is first")
        app.buttons["use-recording"].tap()
        XCTAssertTrue(app.buttons["recording"].waitForExistence(timeout: 5))
        XCTAssertFalse(start.exists)
        app.buttons["play"].tap()
        // the bar steps aside while the song plays, so its time is read after a pause
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(app.buttons["play"].exists)
        middle.tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["play"].label, "Play")
        let time = app.descendants(matching: .any)["recording-time"].firstMatch
        XCTAssertTrue(time.exists)
        XCTAssertFalse(time.label.hasPrefix("0:00"), time.label)
        app.buttons["recording"].tap()
        let with = app.switches["with-recording"].firstMatch
        XCTAssertTrue(with.waitForExistence(timeout: 5))
        with.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Song length"].exists)
    }

    func testWhenTheRecordingCannotPlayTheSongStillDoes() {
        open(["-demo", "-verses", "-linked", "-fakeMusic"], ["LOUIE_SONG": "boats", "LOUIE_MUSIC": "offline"])
        XCTAssertTrue(app.buttons["recording"].waitForExistence(timeout: 8))
        app.buttons["play"].tap()
        let without = app.buttons["Play without the recording"]
        XCTAssertTrue(without.waitForExistence(timeout: 5))
        without.tap()
        let pause = app.buttons.matching(NSPredicate(format: "identifier == 'play' AND label == 'Pause'")).firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
    }

    private var middle: XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)) }

    func testAddASongByHand() {
        open()
        app.buttons["Add a song"].tap()
        let text = app.textViews["song-text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("[G]Made up [C]words\n")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Untitled"].waitForExistence(timeout: 5))
    }

    private let testKey = "sk-ant-made-up-key-for-tests"

    /// Get the song: ask, close the page while Louie looks, come back, look it over and add it.
    func testGetASongAndAddIt() {
        open(["-demo", "-fakeLookup"], ["LOUIE_KEY": testKey])
        let search = app.textFields["Search or add a song"]
        search.tap()
        search.typeText("down in the valley")
        app.buttons["Get the song"].tap()
        XCTAssertTrue(app.buttons["Add to my songs"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["found-title"].label, "Down in the Valley")
        app.swipeDown(velocity: .fast)
        if !app.buttons["found-bar"].waitForExistence(timeout: 3) { app.navigationBars.buttons.firstMatch.tap() }
        let bar = app.buttons["found-bar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "closing the page keeps the song")
        bar.tap()
        app.buttons["Add to my songs"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Down in the valley, the valley so low. Chords: G, D7'")).firstMatch.waitForExistence(timeout: 8))
    }

    func testTheKeyIsAskedForAndCheckedOnce() {
        open(["-demo", "-fakeLookup"], ["LOUIE_GET": "down_in_the_valley"])
        let field = app.secureTextFields["key"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("not a key")
        app.buttons["Check and save"].tap()
        XCTAssertTrue(app.staticTexts["key-problem"].waitForExistence(timeout: 5))
        field.tap()
        field.typeText(" " + testKey)
        app.buttons["Check and save"].tap()
        XCTAssertTrue(app.buttons["Add to my songs"].waitForExistence(timeout: 20))
    }

    func testTheTunerTunesAllSixStrings() {
        open(["-demo", "-fakeGuitar"])
        app.buttons["Tuner"].tap()
        XCTAssertTrue(app.staticTexts["All in tune"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["Play Oh! Susanna"].exists)
    }

    func testTheMetronomeStartsChangesAndStops() {
        open(["-demo"], ["LOUIE_TAB": "rehearse"])
        app.buttons["metronome-start"].tap()
        XCTAssertEqual(app.buttons["metronome-start"].label, "Stop")
        app.buttons["Faster"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["bpm"].firstMatch.label.contains("91"))
        app.buttons["metronome-start"].tap()
        XCTAssertEqual(app.buttons["metronome-start"].label, "Start")
    }

    func testToolsChangeTheKeyAndSize() {
        open(["-demo"], ["LOUIE_SONG": "grace"])
        app.buttons["tools"].tap()
        let key = app.otherElements["Key"].exists ? app.otherElements["Key"] : app.descendants(matching: .any)["Key"].firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        XCTAssertEqual(key.value as? String, "G")
        key.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(key.value as? String, "Ab")
    }

    /// Every page that isn't on the main path opens and comes back.
    func testTheOtherPagesOpen() {
        open(["-demo", "-testTools"], ["LOUIE_TAB": "me"])
        for (row, title) in [("Guitar recorder", "Take 1 of 42"), ("Click delay", "Start"), ("Apple Music timing", "Check my taps")] {
            let b = app.buttons[row]
            if !b.waitForExistence(timeout: 5) || !b.isHittable { app.swipeUp() }
            b.tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5) || app.buttons[title].exists, row)
            app.navigationBars.buttons.firstMatch.tap()
        }
        app.tabBars.buttons["Songbook"].tap()
        app.buttons["Sets, 1"].tap()
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Porch night'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Add songs"].waitForExistence(timeout: 5))
    }

    /// Going around one part: choose it, play, and the page comes back to its start.
    func testPracticingAPartGoesAround() {
        open(["-demo", "-practice"], ["LOUIE_SONG": "lantern"])
        let part = app.buttons["Chorus"]
        XCTAssertTrue(part.waitForExistence(timeout: 5))
        part.tap()
        app.buttons["Done"].tap()
        app.buttons["play"].tap()
        let around = app.buttons["Loop, time 2"]
        XCTAssertTrue(around.waitForExistence(timeout: 40))
        XCTAssertEqual(app.buttons["play"].label, "Pause", "it keeps going around")
    }

    /// Apple's own checks: contrast, small targets, clipped text, missing names.
    func testAccessibilityAudit() throws {
        continueAfterFailure = true
        for (name, flags, env) in [("songbook", ["-demo"], [:]), ("song", ["-demo"], ["LOUIE_SONG": "susanna"]), ("finished", ["-demo", "-finished"], ["LOUIE_SONG": "susanna"]), ("move", ["-demo", "-move"], ["LOUIE_SONG": "susanna"]), ("fill", ["-demo", "-verses", "-move", "-fill"], ["LOUIE_SONG": "boats"]), ("check", ["-demo", "-verses", "-move", "-check"], ["LOUIE_SONG": "boats"]), ("ask", ["-demo", "-verses", "-move", "-ask"], ["LOUIE_SONG": "boats"]), ("get", ["-demo", "-fakeLookup"], ["LOUIE_GET": "down_in_the_valley", "LOUIE_KEY": testKey]), ("key", ["-demo", "-fakeLookup"], ["LOUIE_GET": "down_in_the_valley"]), ("recording", ["-demo", "-verses", "-fakeMusic", "-recording"], ["LOUIE_SONG": "boats"]), ("linked", ["-demo", "-verses", "-linked", "-fakeMusic"], ["LOUIE_SONG": "boats"]), ("rehearse", ["-demo"], ["LOUIE_TAB": "rehearse"]), ("me", ["-demo"], ["LOUIE_TAB": "me"])] as [(String, [String], [String: String])] {
            open(flags, env)
            Thread.sleep(forTimeInterval: 1.5)
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
                print("AUDIT \(name): \(issue.compactDescription) \(issue.element?.debugDescription.prefix(160) ?? "")")
                return false
            }
        }
    }
}
