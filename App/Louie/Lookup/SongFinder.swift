import SwiftUI
import LouieEngine

/// Gets one song: its words from the lyric library, its chords through Claude, and the two put together.
/// It keeps going when its page is closed, and what it found stays until the player adds it or lets it go.
@MainActor
final class SongFinder: ObservableObject {
    enum Phase: Equatable { case idle, needsKey, working, review, failed(String) }
    enum Step: Equatable { case waiting, working, done, none }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var words = Step.waiting
    @Published private(set) var chords = Step.waiting
    @Published private(set) var placing = Step.waiting
    @Published private(set) var chart: SongChart?
    @Published private(set) var versions: [LyricsVersion] = []
    @Published private(set) var picked: String?
    /// What the player is told about the song on the page: first what just went wrong, then what is true of the song.
    var note: String? { let all = [aside, about].compactMap { $0 }; return all.isEmpty ? nil : all.joined(separator: " ") }
    @Published private var aside: String?
    @Published private var about: String?
    @Published private(set) var level = ChartLevel.mine
    private(set) var query = ""

    /// Something didn't work that is worth trying again.
    @Published private(set) var trouble = false
    private var spots: [String: Placed] = [:]
    /// Read once for each lookup: the keychain is closed while the phone is locked.
    private var key: String?
    private var player = PlayerLevel(plays: [], learning: [], work: [])
    private var task: Task<Void, Never>?
    private(set) var withChords = true
    private var extra = UIBackgroundTaskIdentifier.invalid
    private let web: Web
    private let keys: KeyBox
    let source: LyricsSource?
    /// The words the player pasted.
    static let own = "own"

    init(web: Web, keys: KeyBox, source: LyricsSource?) { self.web = web; self.keys = keys; self.source = source }

    var version: LyricsVersion? { versions.first { $0.id == picked } }
    var title: String { chart?.title ?? version.flatMap { $0.track.isEmpty ? nil : $0.track } ?? query }
    var artist: String { chart?.artist ?? version?.artist ?? "" }
    var chordsPlaced: Bool { picked.map { spots[$0] != nil } ?? false }

    /// The song as it would be saved.
    var sheet: String {
        let now = Made(chart: chart, version: version, spots: picked.flatMap { spots[$0] })
        if let m = made, m.from == now { return m.sheet }
        let out: String
        if let c = chart, let v = version {
            out = now.spots.flatMap { placedSheet(c.body, v.words, $0) } ?? mergeWords(c.body, v.words) ?? c.body
        } else { out = chart?.body ?? version?.words ?? "" }
        made = (now, out)
        return out
    }
    private struct Made: Equatable { var chart: SongChart?; var version: LyricsVersion?; var spots: Placed? }
    /// The last sheet put together, so the page can be drawn again without doing it over.
    private var made: (from: Made, sheet: String)?

    // MARK: Asking

    func get(_ text: String, level: ChartLevel, songs: [Json]) {
        clear()
        query = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        self.level = level
        player = playerLevel(songs, .phone)
        go(chords: true)
    }

    /// Starts once there is a key, or without chords when the player wants only the words.
    func go(chords want: Bool) {
        withChords = want
        key = keys.key
        if want && key == nil { phase = .needsKey; return }
        start()
    }

    /// Tries the part that didn't work again. What was found stays.
    func again() {
        key = keys.key
        withChords = key != nil || chart != nil
        if chart != nil && version != nil { placeAgain(); return }
        remember()
        start(keepingChart: true)
    }

    /// Works the chords out again at another level. The words, and which recording they are from, stay.
    func change(_ l: ChartLevel) {
        guard l != level, phase == .review else { return }
        key = keys.key
        guard key != nil else { aside = "Louie needs your Anthropic key to work out another level."; return }
        remember()
        level = l
        start(keepingChart: false)
    }

    /// Stops looking. Chords already found are kept, with or without words. Otherwise what was there before this look comes back.
    func stop() {
        if phase == .working, chart != nil {
            task?.cancel()
            awake(false)
            (trouble, placing, before) = (true, .none, nil)
            about = version == nil ? "Louie stopped before he found the words. The chords are ready, and you can paste the words." : Self.guess
            if version == nil { words = .none }
            phase = .review
            return
        }
        guard before != nil else { clear(); return }
        task?.cancel()
        awake(false)
        goBack(nil)
    }

    /// Lets the song go.
    func clear() {
        task?.cancel()
        task = nil
        awake(false)
        (phase, words, chords, placing) = (.idle, .waiting, .waiting, .waiting)
        (chart, versions, picked, aside, about, query) = (nil, [], nil, nil, nil, "")
        (spots, before, made, key) = ([:], nil, nil, nil)
        trouble = false
        withChords = true
    }

    /// What was on the page before Louie looked again, so nothing found is lost.
    private struct Found { let chart: SongChart?; let versions: [LyricsVersion]; let picked: String?; let spots: [String: Placed]; let level: ChartLevel; let about: String?; let trouble: Bool; let withChords: Bool }
    private var before: Found?

    private func remember() {
        before = phase == .review ? Found(chart: chart, versions: versions, picked: picked, spots: spots, level: level, about: about, trouble: trouble, withChords: withChords) : nil
    }

    private func goBack(_ why: LookupProblem?) {
        guard let b = before else { return }
        let asked = level
        (chart, versions, picked, spots, level) = (b.chart, b.versions, b.picked, b.spots, b.level)
        (about, trouble, withChords, before) = (b.about, b.trouble, b.withChords, nil)
        words = versions.isEmpty ? .none : .done
        chords = chart == nil ? .none : .done
        placing = chordsPlaced ? .done : .none
        if chart != nil && version != nil && !chordsPlaced { (about, trouble) = (Self.guess, true) }
        aside = why.map { "Louie couldn't get the \u{201C}\(asked.name)\u{201D} chords, so this is still \u{201C}\(level.name)\u{201D}. \($0.localizedDescription)" }
        phase = .review
    }
    private static let guess = "The chords are spread over the words as a best guess."

    /// While Louie looks, the phone doesn't lock itself, and a short trip to another app doesn't stop him.
    private func awake(_ on: Bool) {
        Awake.keep("lookup", on)
        if on && extra == .invalid {
            extra = UIApplication.shared.beginBackgroundTask { [weak self] in Task { @MainActor in self?.endExtra() } }
        } else if !on { endExtra() }
    }
    private func endExtra() {
        guard extra != .invalid else { return }
        UIApplication.shared.endBackgroundTask(extra)
        extra = .invalid
    }

    private func start(keepingChart: Bool = false) {
        task?.cancel()
        phase = .working
        (aside, about) = (nil, nil)
        trouble = false
        if !keepingChart { chart = nil }
        spots = [:]
        words = !versions.isEmpty ? .done : source == nil ? .none : .working
        chords = chart != nil ? .done : withChords ? .working : .none
        placing = withChords ? .waiting : .none
        awake(true)
        task = Task { [weak self] in
            await self?.run()
            if !Task.isCancelled { self?.awake(false) }
        }
    }

    private enum Library { case some([LyricsVersion]), failed }

    private func look(_ title: String, _ artist: String, _ album: String, _ seconds: Double) async -> Library {
        guard let source else { return .some([]) }
        do { return .some(try await source.find(title: title, artist: artist, album: album, seconds: seconds)) } catch { return .failed }
    }

    private func run() async {
        let q = query, had = !versions.isEmpty
        async let early = had ? Library.some([]) : look(q, "", "", 0)
        var problem: LookupProblem?
        var c = chart
        if c == nil, withChords, let key {
            do { c = try await ChordFinder(web: web, key: key).chart(title: q, artist: "", level: level, player: player) } catch let e as LookupProblem { problem = e } catch { problem = .unclear }
            if Task.isCancelled { return }
            if c == nil && before?.chart != nil { goBack(problem); return }
            chart = c
            chords = c == nil ? .none : .done
        }
        var found = await early
        if Task.isCancelled { return }
        if !had {
            func best(_ f: Library) -> [LyricsVersion] {
                guard case .some(let all) = f else { return [] }
                guard let c else { return pickVersions(all, title: q) }
                let whole = pickVersions(all, title: c.title, artist: c.artist, seconds: c.seconds)
                return whole.isEmpty ? pickVersions(all, title: plainTitle(c.title), artist: firstArtist(c.artist), seconds: c.seconds) : whole
            }
            var list = best(found)
            if list.isEmpty, let c {
                // the chart knows the song's proper name, so ask again with it
                found = await look(c.title, c.artist, c.album, c.seconds)
                if Task.isCancelled { return }
                list = best(found)
            }
            versions = Array(list.prefix(8))
            picked = versions.first?.id
        }
        words = versions.isEmpty ? .none : .done
        let unreachable = if case .failed = found { true } else { false }

        guard c != nil || !versions.isEmpty else {
            phase = .failed(problem?.localizedDescription ?? (unreachable ? LookupProblem.offline.localizedDescription : "Louie couldn't find the words to that song. Check the spelling, or add the artist."))
            return
        }
        if c == nil {
            placing = .none
            trouble = problem != nil
            about = problem.map { "These are only the words. \($0.localizedDescription)" } ?? "These are only the words."
        } else if versions.isEmpty {
            placing = .none
            trouble = unreachable && source != nil
            about = trouble ? "Louie couldn't reach the lyric library. Try again, or paste the words." : "Louie couldn't find the words. The chords are ready, and you can paste the words."
        } else {
            await place()
            if Task.isCancelled { return }
        }
        before = nil
        phase = .review
    }

    /// Puts the chords over the picked words where the chord sites have them. Until then, and when they don't say, they are spread as a guess.
    private func place() async {
        guard let c = chart, let v = version else { return }
        (aside, about) = (nil, nil)
        trouble = false
        if spots[v.id] != nil { placing = .done; return }
        guard let key else {
            (about, trouble, placing) = (Self.guess + " Louie needs your Anthropic key to put each one over its word.", true, .none)
            return
        }
        placing = .working
        var p: Placed?
        var problem: LookupProblem?
        do { p = try await ChordFinder(web: web, key: key).place(c, words: v.words) } catch { problem = error as? LookupProblem }
        if Task.isCancelled || picked != v.id { return }
        spots[v.id] = p
        placing = p == nil ? .none : .done
        trouble = p == nil
        if p == nil { about = Self.guess + " " + (problem?.localizedDescription ?? "Hold and slide any chord to move it once the song is added.") }
    }

    // MARK: Choosing the words

    func pick(_ id: String) {
        guard phase == .review, id != picked, versions.contains(where: { $0.id == id }) else { return }
        picked = id
        placeAgain()
    }

    private func placeAgain() {
        task?.cancel()
        guard chart != nil else { return }
        key = keys.key
        awake(true)
        task = Task { [weak self] in
            await self?.place()
            if !Task.isCancelled { self?.awake(false) }
        }
    }

    /// Uses words the player pasted, in place of a library's.
    func use(own text: String) {
        let t = tidyWords(String(text.prefix(20_000)))
        guard !lyricStanzas(t).isEmpty else { return }
        spots[Self.own] = nil
        versions = [LyricsVersion(id: Self.own, track: chart?.title ?? query, artist: chart?.artist ?? "", album: "", seconds: chart?.seconds ?? 0, words: t, timed: false)] + versions.filter { $0.id != Self.own }
        words = .done
        // without chords the note still says why, and trying again is still worth it
        if chart == nil {
            trouble = true
            if case .failed(let why) = phase { about = "These are only the words. \(why)" }
            placing = .none
        }
        picked = nil
        phase = .review
        pick(Self.own)
    }

    // MARK: Saving

    /// The song for the library, with the same fields the web app saves.
    func song(id: String, settings: Json) -> Json {
        let made = newSong(id: id, title: title, artist: artist, body: sheet, settings: settings, created: isoNow())
        guard var s = made.objectValue else { return made }
        s["format"] = .string("chords")
        if let c = chart {
            s["ai"] = .string("chart")
            if !c.key.isEmpty { s["key"] = .string(c.key) }
            if c.bpm > 0 { s["bpm"] = .number(min(260, max(30, c.bpm.rounded()))) }
            if !c.tuning.isEmpty && c.tuning != "standard" { s["tuning"] = .string(c.tuning) }
            if version == nil {
                s["wordsMissing"] = .bool(true)
                s["wordsTried"] = .number(Clock.phone.now)
            } else if chordsPlaced {
                s["spots"] = .string("placed")
                s["spotsV"] = .num(spotsVersion)
            } else {
                s["spots"] = .string("guess")
            }
        }
        if let v = version, v.id != Self.own, let src = source { s["words"] = .object(["src": .string(src.id), "id": Int(v.id).map { .num($0) } ?? .string(v.id)]) }
        let length = (version?.seconds ?? 0) > 0 ? version?.seconds ?? 0 : chart?.seconds ?? 0
        if length >= 60 { s["duration"] = .number(length.rounded()); s["recLength"] = .number(length.rounded()) }
        return cleanSong(.object(s)) ?? made
    }
}

extension SongFinder {
    static func forThisLaunch() -> SongFinder {
        #if DEBUG
        if Demo.flag("-fakeLookup") {
            let keys = KeyBox(service: "louie.test")
            if let k = Demo.value("LOUIE_KEY") { _ = keys.save(k) } else { keys.remove() }
            return SongFinder(web: FakeWeb(), keys: keys, source: Lyrics.source(FakeWeb()))
        }
        #endif
        let web = Internet()
        return SongFinder(web: web, keys: KeyBox(), source: Lyrics.source(web))
    }

    var hasKey: Bool { keys.key != nil }
    func forgetKey() { keys.remove(); key = nil; objectWillChange.send() }

    /// Keeps a key once Anthropic says it works.
    func useKey(in text: String) async -> String? {
        guard let k = KeyBox.find(in: text) else { return "That doesn't look like an Anthropic key. It starts with sk-ant-." }
        do { try await ChordFinder(web: web, key: k).check() } catch { return error.localizedDescription }
        if Task.isCancelled { return nil }
        guard keys.save(k) else { return "Louie couldn't save the key on this phone. Try again." }
        objectWillChange.send()
        return nil
    }
}
