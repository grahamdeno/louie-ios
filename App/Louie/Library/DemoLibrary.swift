import Foundation
import LouieEngine

// Songs for pictures and tests: old songs in the public domain and one with made-up words. Only a test launch loads them.

#if DEBUG
enum Demo {
    static let backup = #"""
    {"songs":[
    {"id":"grace","title":"Amazing Grace","artist":"John Newton (1779)","key":"G","bpm":80,"beats":3,"duration":150,"format":"chords","size":0.5,"favorite":true,"body":"[Verse 1]\nG                  C        G\nAmazing grace, how sweet the sound\n                         D\nThat saved a wretch like me\nG                  C        G\nI once was lost, but now am found\n           D            G\nWas blind, but now I see\n\n[Verse 2]\nG                      C        G\n'Twas grace that taught my heart to fear\n                         D\nAnd grace my fears relieved\nG                     C      G\nHow precious did that grace appear\n            D          G\nThe hour I first believed"},
    {"id":"susanna","title":"Oh! Susanna","artist":"Stephen Foster (1848)","key":"G","bpm":112,"duration":60,"format":"chords","size":0.6,"status":"learning","playLog":{"total":7,"last":1766000000000,"days":{}},"body":"[Verse 1]\nG                                         D\nI come from Alabama with my banjo on my knee\nG                                    D        G\nI'm going to Louisiana, my true love for to see\n\n[Chorus]\nC                G                 D\nOh, Susanna, oh, don't you cry for me\nG                                      D            G\nFor I come from Alabama with my banjo on my knee"},
    {"id":"river","title":"Red River Valley","artist":"Traditional","key":"G","bpm":96,"duration":150,"format":"chords","size":0.5,"body":"[Verse 1]\nG                                D\nFrom this valley they say you are going\nG                                      D\nWe will miss your bright eyes and sweet smile"},
    {"id":"lantern","title":"Lantern","artist":"Harbour Band","key":"Am","bpm":90,"duration":30,"format":"chords","size":1,"body":"[Verse]\nAm                      F\nI walked along the harbour in the grey of the morning\nC                       G\nWhen the boats came in and the gulls were calling\nFmaj7                   Am\nIt seemed the perfect time to leave the town behind me\nG                       C\nWith the lamps still burning in the upstairs windows\n\n[Chorus]\nAm                      F\nYour voice is a lantern in the window\nC                       G\nYour hands are a map of the shore"},
    {"id":"tab","title":"Six Open Strings","artist":"Test tab","format":"tab","duration":30,"size":0.6,"body":"[Intro]\ne|--0-----------0-----------0-----------0--|\nB|----0-------0---0-------0---0-------0----|\nG|------0---0-------0---0-------0---0------|\nD|--------0-----------0-----------0--------|\nA|-----------------------------------------|\nE|-----------------------------------------|"}
    ],
    "sets":[{"id":"porch","name":"Porch night","songIds":["grace","river","susanna"],"created":"2026-12-01T00:00:00.000Z"}],
    "settings":{"countIn":false},"sizes":2,"tourProgress":{"stage":3}}
    """#
    /// A song with made-up words and chords on its first verse only, for filling the rest.
    static let verses = #"""
    {"id":"boats","title":"Paper Boats","artist":"Harbour Band","key":"G","bpm":92,"duration":60,"format":"chords","size":0.6,"body":"[Verse 1]\nG                     C\nPaper boats along the gutter\nD                   G\nEvery one without a name\nC              D        G\nSailing off to find the river\n\n[Verse 2]\nPaper planes above the rooftops\nEvery one without a crew\nSailing down to find a window\n\n[Chorus]\nOh, rain\nCome and carry me\n\n[Verse 3]\nPaper stars along the ceiling\nEvery one a little torn\nSailing on to find the morning\nAnd the boats come home"}
    """#
    static let cutShort = String(backup.prefix(900))
    static let notABackup = #"{"hello":"world"}"#

    static var on: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    static func flag(_ name: String) -> Bool { ProcessInfo.processInfo.arguments.contains(name) }
    static func value(_ name: String) -> String? { ProcessInfo.processInfo.environment[name] }
}
#endif
