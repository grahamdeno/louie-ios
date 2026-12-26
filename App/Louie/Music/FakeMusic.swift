import Foundation
import QuartzCore
import LouieEngine

// A stand-in for Apple Music, for pictures and tests: it makes no sound, starts late, and its clock moves in steps with a
// jump now and then, as Apple's has been reported to.

#if DEBUG
@MainActor
final class FakeMusic: MusicBox {
    /// What to pretend: "offline", "denied", "nosubscription", "missing", "cut" (a call after three seconds), or nothing.
    var mode = Demo.value("LOUIE_MUSIC") ?? ""
    var allowed = true
    var delay = 0.4
    var step = 0.1
    /// How long it still says it plays after a pause, and how long a new place takes to load.
    var lag = 0.0
    var load = 0.0
    private var quietAt = -1e9
    private var loadedAt = -1e9
    private(set) var loaded: String?
    private(set) var rate = 1.0
    private var from = 0.0
    private var since: Double?
    private var cuts = 0
    private var turn = 0

    static let tracks = [
        Track(id: "101", title: "Paper Boats", artist: "Harbour Band", album: "Low Tide", seconds: 62, url: "https://music.apple.com/us/album/low-tide/1?i=101"),
        Track(id: "102", title: "Paper Boats (Live)", artist: "Harbour Band", album: "At the Pier", seconds: 85, url: "https://music.apple.com/us/album/at-the-pier/2?i=102"),
        Track(id: "103", title: "Paper Boats (Demo)", artist: "Harbour Band", album: "First Tapes", seconds: 48, url: "https://music.apple.com/us/album/first-tapes/3?i=103")
    ]

    func ask() async throws { if mode == "denied" { throw MusicProblem.denied }; allowed = true }
    func search(_ words: String) async throws -> [Track] {
        try await Task.sleep(for: .milliseconds(200))
        if mode == "offline" { throw MusicProblem.offline }
        return words.lowercased().contains("boat") ? Self.tracks : []
    }
    func find(_ id: String) async throws -> Track {
        guard mode != "missing", let t = Self.tracks.first(where: { $0.id == id }) else { throw MusicProblem.missing }
        return t
    }
    func start(_ id: String, at second: Double) async throws {
        turn += 1
        let mine = turn
        // like a player that can't be called back once it has been asked
        await Task.detached { [delay] in try? await Task.sleep(for: .seconds(delay)) }.value
        if turn != mine { throw CancellationError() }
        switch mode {
        case "offline": throw MusicProblem.offline
        case "denied": throw MusicProblem.denied
        case "nosubscription": throw MusicProblem.noSubscription
        default: _ = try await find(id)
        }
        loaded = id
        rate = 1
        from = second
        since = CACurrentMediaTime()
    }
    private var length: Double { Self.tracks.first { $0.id == loaded }?.seconds ?? 0 }
    private var exact: Double { min(length, from + (since.map { (CACurrentMediaTime() - $0) * rate } ?? 0)) }
    var second: Double {
        let t = exact
        if since == nil { return t }
        return min(length, (t / step).rounded(.down) * step + (Int(t / 10) % 2 == 1 ? 0.25 : 0))
    }
    var state: MusicState {
        if let s = since, mode == "cut", cuts == 0, CACurrentMediaTime() - s > 3 { cuts += 1; pause() }
        if loaded != nil, exact >= length { return .ended }
        let now = CACurrentMediaTime()
        if since == nil { return loaded != nil && now < quietAt ? .playing : .still }
        return now < loadedAt ? .still : .playing
    }
    func pause() { turn += 1; if since != nil { quietAt = CACurrentMediaTime() + lag }; from = exact; since = nil }
    func stop() { pause(); loaded = nil }
    /// Like Apple's, it doesn't start again by itself after its end.
    func seek(_ second: Double) { let over = state == .ended; loadedAt = CACurrentMediaTime() + load; from = second; since = since == nil || over ? nil : CACurrentMediaTime() }
    func slow(to r: Double) -> Bool { from = exact; if since != nil { since = CACurrentMediaTime() }; rate = r; return true }
    /// As if Play were pressed on the headphones.
    func pressPlayOutside() { since = CACurrentMediaTime() }
}
#endif
