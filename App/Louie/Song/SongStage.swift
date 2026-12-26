import SwiftUI
import LouieEngine

/// How far through the song it is. Kept apart from the page, since it changes many times a second.
@MainActor
final class SongProgressModel: ObservableObject {
    @Published private(set) var share = 0.0
    /// The recording's second, when the song plays with one.
    @Published private(set) var second = 0
    func show(_ s: Double) {
        let t = (s * 500).rounded() / 500
        if t != share { share = t }
    }
    func show(second s: Double) {
        let t = Int(max(0, min(36_000, s.isFinite ? s : 0)))
        if t != second { second = t }
    }
}

/// Runs a song: the page, the count-in and the beat. The rules are the engine's; this gives them the screen's clock.
@MainActor
final class SongStage: NSObject, ObservableObject, UIScrollViewDelegate {
    @Published private(set) var playing = false
    @Published private(set) var counting: Int?
    @Published private(set) var picked: Int?
    @Published private(set) var playedThrough = false
    @Published private(set) var pass = 0
    @Published var refused = false
    /// The song reached its end after being played through.
    @Published var finished = false
    /// Nobody has touched the screen for a while, so the controls step aside.
    @Published private(set) var quiet = false
    @Published private(set) var scrolled = false
    let progress = SongProgressModel()
    private var touched = 0.0
    /// While two fingers change the size of the words: the size, as a percentage.
    @Published private(set) var sizing: Int?
    var onSize: (Double) -> Void = { _ in }
    /// A sung line was held down, counted from the first line with chords.
    var onHold: (Int) -> Void = { _ in }
    private var size = 1.0
    private var sizeFrom = 1.0
    private var pinchedAt: (row: Int, share: CGFloat, y: CGFloat)?

    let sheet = SheetView()
    var onPlayed: () -> Void = {}
    private var mover: PageMover?
    private var finder = PlaceFinder()
    private var link: CADisplayLink?
    private var gliding = false
    private var handled = false
    private var pace = SongPace()
    private var countIn = true
    private var beat = BeatSound.off
    private var dropOut = false
    private var pickedAt: CGFloat = 0
    private let beats = BeatPlayer()

    // MARK: The recording

    struct Recorded { let box: MusicBox; let id: String }
    /// The recording the song plays with. Nil when it plays to Louie's own beat.
    private var recorded: Recorded?
    /// Why the recording couldn't play. The page has stopped, and nothing about the song changed.
    @Published var musicProblem: MusicProblem?
    /// Play was tapped and the recording hasn't sounded yet.
    @Published private(set) var waiting = false
    /// The player moved the page to where the recording was: marks to keep with the song.
    var onMarks: ([Mark]) -> Void = { _ in }
    /// Something lies over the page, such as the tuner.
    var covered: () -> Bool = { false }
    private var clock = RecordingClock()
    private var times: [Double?] = []
    private var stillSince: Double?
    /// The recording was just moved, and may need a while to load the new place.
    private var movedAt = -1e9
    private var quieted = -1e9
    /// The recording plays on under the celebration.
    private var ringing = false
    private var watch: Task<Void, Never>?
    private var starting: Task<Void, Never>?
    private var run = 0

    /// Which recording the song plays with, and when its chords come. Changing it while the song plays stops the song.
    func set(recording r: Recorded?, chordTimes t: [Double?]) {
        times = t
        if r?.id == recorded?.id && (r == nil) == (recorded == nil) { return }
        if playing { stop() }
        // the old recording leaves the lock screen, so nothing can start it without its page
        recorded?.box.stop()
        recorded = r
        ringing = false
        watch?.cancel()
        watch = r == nil ? nil : Task { [weak self] in
            while !Task.isCancelled {
                let before = ContinuousClock.now
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, !Task.isCancelled else { return }
                // the app was asleep and is only just coming back: look again once it has settled
                if ContinuousClock.now - before > .seconds(1.5) { continue }
                self.join()
            }
        }
        showSecond()
    }

    /// The recording was started from the lock screen, the headphones or after a call: the page goes with it.
    private func join() {
        // the player may need a moment to fall quiet after Louie pauses it
        guard !playing, let r = recorded, r.box.loaded == r.id, r.box.state == .playing, !ringing, now - quieted > 1200 else { return }
        if covered() { hold(r); return }
        switch UIApplication.shared.applicationState {
        case .active: play(joining: true)
        case .background: hold(r)
        default: break // Control Center is over the page: it joins once that is gone
        }
    }

    /// The song's page is closed.
    func close() {
        stop()
        set(recording: nil, chordTimes: [])
    }
    deinit { watch?.cancel() }

    /// Lets the last notes ring under the celebration, until the player moves on.
    func hush() { if let r = recorded { hold(r) } }

    private func hold(_ r: Recorded) {
        ringing = false
        quieted = now
        r.box.pause()
    }

    /// For tests: Louie's own beat is sounding.
    var beating: Bool { beats.running }

    /// While the page rests, the second the recording would start from.
    private func showSecond() {
        guard recorded != nil, !playing, !sheet.rows.isEmpty else { return }
        let m = mover ?? PageMover(page: sheet.page, pace: pace)
        progress.show(second: startSecond(m, picked.map { sheet.page.scroll(toRow: $0) } ?? sheet.playingOffset))
    }

    /// Where the recording starts for a place on the page. After a pause it is where it stopped.
    private func startSecond(_ m: PageMover, _ y: Double) -> Double {
        let at = m.recordingSecond(forScroll: y) ?? 0
        if let r = recorded, r.box.loaded == r.id, r.box.state == .still, abs(r.box.second - at) < 1.5 { return r.box.second }
        return at
    }

    override init() {
        super.init()
        sheet.delegate = self
        sheet.accessibilityIdentifier = "sheet"
        sheet.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        sheet.panGestureRecognizer.maximumNumberOfTouches = 1 // two fingers change the size
        sheet.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        sheet.addGestureRecognizer(hold)
        sheet.onActivate = { [weak self] row in self?.playFrom(row) }
        beats.onRefused = { [weak self] in MainActor.assumeIsolated { self?.refused = true } }
        beats.onCut = { [weak self] in MainActor.assumeIsolated { self?.stop() } }
        sheet.onMeasure = { [weak self] in self?.measured() }
    }

    private var now: Double { CACurrentMediaTime() * 1000 }
    private var calm: Bool { UIAccessibility.isReduceMotionEnabled }

    func show(_ song: SongSheet, size: CGFloat, beatsInBar: Int) {
        stop()
        picked = nil
        playedThrough = false
        self.size = Double(size)
        sheet.set(blocks: song.blocks, beats: beatsInBar, size: size)
        if let p = pinchedAt { // the words under the fingers stay under the fingers
            sheet.layoutIfNeeded()
            if let y = sheet.height(of: (p.row, p.share)) { sheet.contentOffset.y = max(0, min(sheet.restingLimit, y - p.y)) }
        }
        mover = nil
        showSecond()
    }

    func set(pace p: SongPace, countIn c: Bool, beat b: BeatSound, volume: Double, dropOut d: Bool) {
        pace = p
        countIn = c
        dropOut = d
        beats.volume = volume
        let changed = beat != b
        beat = b
        guard let m = mover else { return }
        m.pace = p
        if changed && playing { // the beat was switched on or off mid-song
            beats.stop()
            if counting == nil && b != .off { startBeat(at: now, countIn: false) }
        }
    }

    private func measured() {
        mover?.page = sheet.page
        if !playing { sheet.rest(picked); showSecond() }
    }

    func toggle() { playing ? stop() : play() }

    func play(joining: Bool = false) {
        guard !playing, !sheet.rows.isEmpty else { return }
        sheet.layoutIfNeeded()
        if picked != nil || !sheet.carriesOn { playedThrough = false }
        let from = picked // the page may move under it
        sheet.setPlaying(true)
        let m = mover ?? PageMover(page: sheet.page, pace: pace)
        mover = m
        m.page = sheet.page
        m.pace = pace
        finder.forget()
        let t = now
        let y = Double(sheet.contentOffset.y)
        let target = m.start(at: t, scrollY: y, countIn: countIn && recorded == nil, fromRow: from)
        playing = true
        finished = false
        quiet = false
        touched = t
        picked = nil
        pass = 0
        handled = false
        if let to = target { glide(to: to) }
        if m.countsIn { startBeat(at: t, countIn: true) }
        Awake.keep("song", true)
        run += 1
        if let r = recorded {
            begin(r, at: joining ? r.box.second : startSecond(m, target ?? y))
        } else { roll() }
        paint()
    }

    /// Starts the recording, and the page once it sounds.
    private func begin(_ r: Recorded, at second: Double) {
        let mine = run
        waiting = true
        ringing = false
        clock = RecordingClock()
        stillSince = nil
        progress.show(second: second)
        starting = Task { [weak self] in
            do {
                try await r.box.allowedOrAsk()
                try Task.checkCancellation()
                try await r.box.start(r.id, at: second)
            } catch {
                guard let self, self.run == mine, self.playing else { return }
                self.ended()
                self.musicProblem = error as? MusicProblem ?? .failed
                return
            }
            guard let self, self.run == mine, self.playing else { return }
            self.waiting = false
            self.roll()
        }
    }

    private func roll() {
        link?.invalidate()
        let l = CADisplayLink(target: self, selector: #selector(frame))
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func startBeat(at t: Double, countIn: Bool) {
        guard recorded == nil else { return }
        let m = mover
        beats.start(at: t / 1000, beatsInBar: pace.beats, countIn: countIn, sound: beat, dropOut: dropOut, seconds: m?.beatSeconds ?? 0.6)
    }

    func stop(at y: Double? = nil) {
        guard playing else { return }
        mover?.stop()
        ended(at: y)
    }

    private func ended(at y: Double? = nil, ringOn: Bool = false) {
        beats.stop()
        starting?.cancel()
        waiting = false
        if let r = recorded { if ringOn { ringing = true } else { hold(r) } }
        link?.invalidate()
        link = nil
        gliding = false
        playing = false
        quiet = false
        counting = nil
        Awake.keep("song", false)
        sheet.setPlaying(false, at: y.map { CGFloat($0) })
    }

    /// The app went away: pause where the page was just before.
    func left() {
        if playing { stop(at: mover?.placeBeforeLeaving(now: now)) }
        hush()
    }

    private func glide(to y: Double) {
        let at = CGPoint(x: 0, y: min(y, sheet.page.limit))
        gliding = !calm && abs(sheet.contentOffset.y - at.y) > 1
        sheet.setContentOffset(at, animated: gliding)
    }

    @objc private func frame() {
        guard let m = mover, playing else { return }
        let t = now
        m.page = sheet.page
        var second: Double?
        if let r = recorded {
            switch r.box.state {
            case .playing:
                // stuck while it loads: the page waits with it
                guard let s = clock.read(r.box.second, now: t) else { return }
                second = s
                if t - movedAt > 1000 { movedAt = -1e9 }
            case .ended: second = clock.runOn(now: t)
            case .still:
                // a call, the headphones or the lock screen paused it. A skip can look like this for a moment
                if stillSince == nil {
                    stillSince = t
                    // moved from outside the app
                    if abs(r.box.second - Double(progress.second)) > 3 { movedAt = t }
                }
                if let s = stillSince, t - s > (t - movedAt < 5000 ? 4000 : 350) { stop() }
                return
            }
            stillSince = nil
            if let s = second { progress.show(second: s) }
        }
        // a finger on the page holds the song where it is
        let hand = sheet.isTracking || sheet.isDragging && !sheet.isDecelerating
        if hand { touched = t }
        // someone who can't see or tap the screen freely keeps the controls
        let still = t - touched > 3000 && pace.loop == nil && counting == nil && !UIAccessibility.isVoiceOverRunning && !UIAccessibility.isSwitchControlRunning
        if quiet != still { quiet = still }
        if hand && !handled { gliding = false; m.handDown(scrollY: Double(sheet.contentOffset.y)); handled = true }
        if !hand && handled { m.handUp(now: t); handled = false }
        if gliding || sheet.isDecelerating { m.handGliding(now: t) }
        let y = Double(sheet.contentOffset.y)
        let r = m.tick(now: t, scrollY: y, clock: second)
        for e in r.events {
            switch e {
            case .count(let n): counting = n; tap(n == 1 ? .medium : .light)
            case .started:
                counting = nil
                if !beats.running && beat != .off { startBeat(at: t, countIn: false) }
                if beat == .off && beats.running { beats.stop(after: true) }
            case .around(let n):
                pass = n
                beats.seconds = m.beatSeconds
            case .played: playedThrough = true; onPlayed()
            case .finished:
                let through = playedThrough
                ended(ringOn: through)
                sheet.forgetPause()
                finished = through
                return
            case .seek(let s):
                guard let r = recorded else { break }
                movedAt = t
                if r.box.state == .playing { r.box.seek(s) } else {
                    // the recording had ended: start it again from there
                    link?.invalidate()
                    run += 1
                    begin(r, at: s)
                }
            case .marks(let m): tap(.medium); onMarks(m)
            }
        }
        if counting != m.counting { counting = m.counting }
        beats.seconds = m.beatSeconds
        if case .around? = r.events.last { glide(to: r.scrollY) } else if r.scrollY != y && !hand && !gliding && !sheet.isDecelerating {
            sheet.contentOffset.y = CGFloat(r.scrollY)
        }
        paint(second)
    }

    private func paint(_ second: Double? = nil) {
        if let p = finder.place(sheet.page, scrollY: Double(sheet.contentOffset.y)) { sheet.paint(p, second: second, times: times); progress.show(p.songShare) }
    }

    /// Scrolling on moves past a picked line; a nudge keeps it.
    func scrollViewDidScroll(_ s: UIScrollView) {
        let down = s.contentOffset.y > 24
        if scrolled != down { scrolled = down }
        if !playing, picked != nil, abs(s.contentOffset.y - pickedAt) > 40 { picked = nil; sheet.rest(nil) }
        if !playing { showSecond() }
    }

    func scrollViewDidEndScrollingAnimation(_ s: UIScrollView) { gliding = false }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        if playing { stop(); return }
        guard let r = sheet.row(at: g.location(in: sheet)) else { return }
        picked = picked == r ? nil : r
        pickedAt = sheet.contentOffset.y
        tap()
        sheet.rest(picked)
        showSecond()
    }

    /// Two fingers change the size of the words, a tenth at a time.
    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began:
            guard !playing else { return }
            sizeFrom = size
            let y = g.location(in: sheet).y
            pinchedAt = sheet.spot(at: y).map { ($0.row, $0.share, y - sheet.contentOffset.y) }
            sizing = Int((size * 100).rounded())
        case .changed:
            guard !playing, sizing != nil else { return }
            let to = (min(1.6, max(0.5, sizeFrom * Double(g.scale))) * 10).rounded() / 10
            if Int((to * 100).rounded()) != sizing { sizing = Int((to * 100).rounded()); tap(); onSize(to) }
        default:
            sizing = nil
            // the last size may still be on its way to the page
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in if self?.sizing == nil { self?.pinchedAt = nil } }
        }
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, !playing, let r = sheet.row(at: g.location(in: sheet)) else { return }
        let withChords = sheet.rows.indices.filter { i in if case .pair = sheet.rows[i].block { return true }; return false }
        guard let n = withChords.firstIndex(of: r) else { return }
        tap(.medium)
        onHold(n)
    }

    /// Asked by VoiceOver, which can't tap between lines.
    func playFrom(_ row: Int) {
        if playing { stop() } else { picked = row; play() }
    }
}

struct SheetHost: UIViewRepresentable {
    let stage: SongStage
    func makeUIView(context: Context) -> SheetView { stage.sheet }
    func updateUIView(_ v: SheetView, context: Context) {}
}
