import Foundation
import MusicKit
import Network
import LouieEngine

/// Why the recording can't play, in words for the player.
enum MusicProblem: LocalizedError, Equatable, Identifiable {
    case offline, denied, noSubscription, notReady, missing, slow, failed

    var id: Self { self }
    var title: String {
        switch self {
        case .offline: return "Apple Music is out of reach"
        case .denied: return "Louie can't use Apple Music"
        case .noSubscription: return "Whole songs need a subscription"
        case .notReady: return "Apple Music isn't ready"
        case .missing: return "That recording isn't there"
        case .slow: return "The recording won't start"
        case .failed: return "Apple Music didn't answer"
        }
    }
    var errorDescription: String? {
        switch self {
        case .offline: return "Your phone is offline, so the recording can't play."
        case .denied: return "Apple Music is off for Louie. You can turn it on in Settings."
        case .noSubscription: return "Apple Music plays whole songs in other apps only with a subscription."
        case .notReady: return "Open the Music app once, sign in and accept anything it asks, then try again."
        case .missing: return "Apple Music doesn't have this recording in your country, or not any more. You can pick another."
        case .slow: return "Apple Music took too long to start. The connection may be slow."
        case .failed: return "Something went wrong on Apple Music's side."
        }
    }
}

enum MusicState: Equatable {
    case playing
    /// Paused or stopped, by the player, a call or the headphones.
    case still
    /// Played to its end.
    case ended
}

/// The recording's player. Louie knows Apple Music only through this, so tests use a stand-in: the simulator can't play it.
@MainActor
protocol MusicBox: AnyObject {
    /// The player has already said yes, so nothing is asked.
    var allowed: Bool { get }
    /// Asks once. Throws `denied` after a no.
    func ask() async throws
    func search(_ words: String) async throws -> [LouieEngine.Track]
    func find(_ id: String) async throws -> LouieEngine.Track
    /// Plays from a second and comes back once the recording is sounding. A pause, a stop or another start in the
    /// meantime wins: this one then throws `CancellationError` and leaves nothing sounding.
    func start(_ id: String, at second: Double) async throws
    func pause()
    /// Lets the recording go, so it leaves the lock screen.
    func stop()
    func seek(_ second: Double)
    var state: MusicState { get }
    /// The recording's own clock.
    var second: Double { get }
    /// The recording that is loaded, if any.
    var loaded: String? { get }
    /// Slows the recording. False when the phone doesn't take it.
    func slow(to rate: Double) -> Bool
}

extension MusicBox {
    func allowedOrAsk() async throws { if !allowed { try await ask() } }
}

/// Apple Music through MusicKit. Apple makes the app's token itself, so there is no key in the app.
@MainActor
final class AppleMusic: MusicBox {
    /// Not touched until a recording is played, so nothing is asked before then.
    private lazy var player = ApplicationMusicPlayer.shared
    private var songs: [String: Song] = [:]
    private(set) var loaded: String?
    private var length = 0.0
    private var lastSecond = 0.0
    /// Counts every start, pause and stop, so a slow start knows when it is no longer wanted.
    private var turn = 0
    /// The turn of the last pause or stop. While it is the present one, nothing should sound.
    private var quietTurn = 0
    private var latest: Task<Void, Error>?

    var allowed: Bool { MusicAuthorization.currentStatus == .authorized }

    func ask() async throws {
        if await MusicAuthorization.request() != .authorized { throw MusicProblem.denied }
    }

    func search(_ words: String) async throws -> [LouieEngine.Track] {
        do {
            var r = MusicCatalogSearchRequest(term: words, types: [Song.self])
            r.limit = 25
            let found = Array(try await r.response().songs)
            // a few of Apple's ids aren't catalog numbers, and couldn't be linked to
            for s in found { songs[s.id.rawValue] = s }
            return found.map(Self.track)
        } catch { throw await Self.why(error) }
    }

    func find(_ id: String) async throws -> LouieEngine.Track { Self.track(try await song(id)) }

    private func song(_ id: String) async throws -> Song {
        if let s = songs[id] { return s }
        do {
            let r = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: MusicItemID(id))
            guard let s = try await r.response().items.first else { throw MusicProblem.missing }
            songs[id] = s
            return s
        } catch { throw await Self.why(error) }
    }

    private static func track(_ s: Song) -> LouieEngine.Track {
        LouieEngine.Track(id: s.id.rawValue, title: s.title, artist: s.artistName, album: s.albumTitle ?? "", seconds: s.duration ?? 0,
              url: s.url?.absoluteString ?? "", art: s.artwork?.url(width: 600, height: 600)?.absoluteString ?? "", sample: s.previewAssets?.first?.url)
    }

    func start(_ id: String, at second: Double) async throws {
        turn += 1
        let mine = turn
        // one start at a time: an earlier one that is no longer wanted finishes first
        let before = latest
        let job = Task {
            _ = await before?.result
            try await begin(id, at: second, mine)
        }
        latest = job
        try await job.value
    }

    private func begin(_ id: String, at second: Double, _ mine: Int) async throws {
        do {
            try still(mine)
            let s = try await song(id)
            try still(mine)
            if loaded != id || state == .ended || player.state.playbackStatus == .stopped {
                let may = try await MusicSubscription.current.canPlayCatalogContent
                if !may { throw await Self.online() ? MusicProblem.noSubscription : .offline }
                try still(mine)
                player.queue = [s]
                player.state.repeatMode = MusicPlayer.RepeatMode.none
                player.state.shuffleMode = .off
                loaded = id
                length = s.duration ?? 0
                try await player.prepareToPlay()
                try still(mine)
            }
            player.state.playbackRate = 1
            lastSecond = second
            if abs(player.playbackTime - second) > 0.3 { player.playbackTime = second }
            try await player.play()
            try still(mine)
            // it is sounding once its clock moves
            let from = player.playbackTime
            var tries = 0
            for _ in 0..<400 {
                try await Task.sleep(for: .milliseconds(30))
                try still(mine)
                let t = player.playbackTime
                guard player.state.playbackStatus == .playing, abs(t - from) > 0.02 else { continue }
                if abs(t - second) < 1.5 || tries >= 3 { lastSecond = t; return }
                // a fresh recording may begin from its top all the same
                tries += 1
                player.playbackTime = second
                try await Task.sleep(for: .milliseconds(200))
                try still(mine)
            }
            throw MusicProblem.slow
        } catch {
            if turn == mine { pause() } else if !starting { settle() }
            throw await Self.why(error)
        }
    }

    /// Louie paused, let go or started again while this start was on its way: the later wish wins.
    private func still(_ mine: Int) throws { if turn != mine { throw CancellationError() } }
    private var starting: Bool { turn != quietTurn }
    /// Makes sure a sound that arrived late is quiet.
    private func settle() { if loaded == nil { empty() } else { player.pause() } }

    func pause() { turn += 1; quietTurn = turn; if loaded != nil { player.pause() } }
    func stop() { turn += 1; quietTurn = turn; if loaded != nil { loaded = nil; empty() } }
    /// With nothing in the queue, the lock screen has nothing to start.
    private func empty() { player.stop(); player.queue = [] }
    func seek(_ second: Double) { lastSecond = second; player.playbackTime = max(0, second) }

    var second: Double {
        guard loaded != nil else { return 0 }
        let t = player.playbackTime
        if player.state.playbackStatus == .playing { lastSecond = t }
        return t
    }

    var state: MusicState {
        guard loaded != nil else { return .still }
        switch player.state.playbackStatus {
        case .playing, .seekingForward, .seekingBackward:
            lastSecond = player.playbackTime
            return .playing
        default: return length > 0 && lastSecond >= length - 2.5 ? .ended : .still
        }
    }

    func slow(to rate: Double) -> Bool {
        player.state.playbackRate = Float(rate)
        return abs(Double(player.state.playbackRate) - rate) < 0.01
    }

    // MARK: What went wrong

    private static func why(_ e: Error) async -> Error {
        if e is CancellationError || e is MusicProblem { return e }
        if let u = e as? URLError, u.code == .cancelled { return CancellationError() }
        if !(await online()) { return MusicProblem.offline }
        if let t = e as? MusicTokenRequestError {
            switch t {
            case .permissionDenied: return MusicProblem.denied
            case .userNotSignedIn, .privacyAcknowledgementRequired: return MusicProblem.notReady
            default: return MusicProblem.failed
            }
        }
        if let s = e as? MusicSubscription.Error {
            switch s {
            case .permissionDenied: return MusicProblem.denied
            case .privacyAcknowledgementRequired: return MusicProblem.notReady
            default: return MusicProblem.failed
            }
        }
        return MusicProblem.failed
    }

    /// Whether the phone has a way to the internet right now.
    private static func online() async -> Bool {
        let m = NWPathMonitor()
        defer { m.cancel() }
        return await withCheckedContinuation { c in
            let once = Once()
            m.pathUpdateHandler = { p in if once.first() { c.resume(returning: p.status == .satisfied) } }
            m.start(queue: DispatchQueue(label: "online"))
        }
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.withLock { defer { done = true }; return !done } }
}
