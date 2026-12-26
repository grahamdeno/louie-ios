import SwiftUI
import LouieEngine

/// Finds a song's recording and when each of its lines is sung.
@MainActor
final class Recordings: ObservableObject {
    let box: MusicBox
    /// Where line times come from: the same replaceable library as the words. Nil when there is none.
    let source: LyricsSource?
    init(box: MusicBox, source: LyricsSource?) { self.box = box; self.source = source }

    static func forThisLaunch() -> Recordings {
        #if DEBUG
        if Demo.flag("-fakeMusic") { return Recordings(box: FakeMusic(), source: Lyrics.source(FakeWeb())) }
        #endif
        return Recordings(box: AppleMusic(), source: Lyrics.source(Internet()))
    }

    /// What decides whether a song's line times need looking up.
    static func timesKey(_ song: Json) -> String { [song.songId, song.recordingId, song["listen"]?["length"]?.numberValue.map { "\($0)" } ?? "", timesFit(song) ? "fit" : linesKey(parseBlocks(song["body"]?.stringValue ?? ""))].joined(separator: "|") }

    /// Looks up when each line is sung, once, and keeps only the times. Nothing is kept when the library can't be reached,
    /// or when the song or its recording changed meanwhile.
    func learnTimes(_ id: String, _ store: LibraryStore) async {
        guard box.allowed, let song = store.song(id), !song.recordingId.isEmpty, song["format"]?.stringValue != "tab" else { return }
        var length = song["listen"]?["length"]?.numberValue ?? 0
        if length <= 0 { // an old link without its length
            guard let t = try? await box.find(song.recordingId), t.seconds > 0, !Task.isCancelled else { return }
            length = t.seconds
            store.editSong(id) { s in if Json.object(s).recordingId == t.id { setRecordingLength(&s, t.seconds, settings: store.settings) } }
        }
        guard let source, !timesFit(song), let body = song["body"]?.stringValue else { return }
        let title = song["listen"]?["title"]?.stringValue ?? song["title"]?.stringValue ?? ""
        let artist = song["listen"]?["artist"]?.stringValue ?? song["artist"]?.stringValue ?? ""
        guard !title.isEmpty, let hit = try? await source.times(title: title, artist: artist, seconds: length) else { return }
        let found = await Task.detached { lineTimes(body: body, lyrics: hit.lyrics, id: hit.id) }.value
        if Task.isCancelled { return }
        store.editSong(id) { s in
            if s["body"]?.stringValue == body, Json.object(s).recordingId == song.recordingId { s["timed"] = found }
        }
    }
}

/// Lyrics with the time of each line, as a library has them. Empty when it has none for that recording.
struct TimedLyrics: Equatable { var id: Int?; var lyrics: String? }

extension LRCLIB {
    /// The words with times for one recording: the same names, and within three seconds of its length.
    func times(title: String, artist: String, seconds: Double) async throws -> TimedLyrics {
        func fits(_ j: Json) -> Bool { j["syncedLyrics"]?.stringValue?.isEmpty == false && abs((j["duration"]?.numberValue ?? 0) - seconds) <= 3 }
        let names = [("track_name", title), ("artist_name", artist)]
        var hit = try await ask("get", names + [("duration", String(Int(seconds.rounded())))]).flatMap { fits($0) ? $0 : nil }
        if hit == nil { hit = try await ask("search", names)?.arrayValue?.prefix(100).first(where: fits) }
        return TimedLyrics(id: hit?["id"]?.intValue, lyrics: hit?["syncedLyrics"]?.stringValue)
    }
}
