import SwiftUI
import LouieEngine

/// Runs a song: the page, the count-in and the beat. The rules are the engine's; this gives them the screen's clock.
@MainActor
final class SongStage: NSObject, ObservableObject, UIScrollViewDelegate {
    @Published private(set) var playing = false
    @Published private(set) var counting: Int?
    @Published private(set) var picked: Int?
    @Published private(set) var playedThrough = false
    @Published private(set) var pass = 0
    @Published var refused = false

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

    override init() {
        super.init()
        sheet.delegate = self
        sheet.accessibilityIdentifier = "sheet"
        sheet.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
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
        sheet.set(blocks: song.blocks, beats: beatsInBar, size: size)
        mover = nil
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
        if !playing { sheet.rest(picked) }
    }

    func toggle() { playing ? stop() : play() }

    func play() {
        guard !playing, !sheet.rows.isEmpty else { return }
        sheet.layoutIfNeeded()
        playedThrough = false
        sheet.setPlaying(true)
        let m = mover ?? PageMover(page: sheet.page, pace: pace)
        mover = m
        m.page = sheet.page
        m.pace = pace
        finder.forget()
        let t = now
        let y = Double(sheet.contentOffset.y)
        let target = m.start(at: t, scrollY: y, countIn: countIn, fromRow: picked)
        playing = true
        picked = nil
        pass = 0
        handled = false
        if let to = target { glide(to: to) }
        if m.countsIn { startBeat(at: t, countIn: true) }
        UIApplication.shared.isIdleTimerDisabled = true
        link?.invalidate()
        let l = CADisplayLink(target: self, selector: #selector(frame))
        l.add(to: .main, forMode: .common)
        link = l
        paint()
    }

    private func startBeat(at t: Double, countIn: Bool) {
        let m = mover
        beats.start(at: t / 1000, beatsInBar: pace.beats, countIn: countIn, sound: beat, dropOut: dropOut, seconds: m?.beatSeconds ?? 0.6)
    }

    func stop(at y: Double? = nil) {
        guard playing else { return }
        mover?.stop()
        ended()
        if let y = y { sheet.setContentOffset(CGPoint(x: 0, y: min(CGFloat(y), sheet.restingLimit)), animated: false) }
    }

    private func ended() {
        beats.stop()
        link?.invalidate()
        link = nil
        gliding = false
        playing = false
        counting = nil
        UIApplication.shared.isIdleTimerDisabled = false
        sheet.setPlaying(false)
        if sheet.contentOffset.y > sheet.restingLimit { sheet.setContentOffset(CGPoint(x: 0, y: sheet.restingLimit), animated: !calm) }
    }

    /// The app went away: pause where the page was just before.
    func left() { if playing { stop(at: mover?.placeBeforeLeaving(now: now)) } }

    private func glide(to y: Double) {
        let at = CGPoint(x: 0, y: min(y, sheet.page.limit))
        gliding = !calm && abs(sheet.contentOffset.y - at.y) > 1
        sheet.setContentOffset(at, animated: gliding)
    }

    @objc private func frame() {
        guard let m = mover, playing else { return }
        let t = now
        m.page = sheet.page
        // a finger on the page holds the song where it is
        let hand = sheet.isTracking || sheet.isDragging && !sheet.isDecelerating
        if hand && !handled { gliding = false; m.handDown(scrollY: Double(sheet.contentOffset.y)); handled = true }
        if !hand && handled { m.handUp(now: t); handled = false }
        if gliding || sheet.isDecelerating { m.handGliding(now: t) }
        let y = Double(sheet.contentOffset.y)
        let r = m.tick(now: t, scrollY: y)
        for e in r.events {
            switch e {
            case .count(let n): counting = n
            case .started:
                counting = nil
                if !beats.running && beat != .off { startBeat(at: t, countIn: false) }
                if beat == .off { beats.stop(after: true) }
            case .around(let n):
                pass = n
                beats.seconds = m.beatSeconds
            case .played: playedThrough = true; onPlayed()
            case .finished: ended(); return
            case .seek, .marks: break // recordings come with build 2
            }
        }
        if counting != m.counting { counting = m.counting }
        beats.seconds = m.beatSeconds
        if case .around? = r.events.last { glide(to: r.scrollY) } else if r.scrollY != y && !hand && !gliding && !sheet.isDecelerating {
            sheet.contentOffset.y = CGFloat(r.scrollY)
        }
        paint()
    }

    private func paint() {
        if let p = finder.place(sheet.page, scrollY: Double(sheet.contentOffset.y)) { sheet.paint(p) }
    }

    /// Scrolling on moves past a picked line; a nudge keeps it.
    func scrollViewDidScroll(_ s: UIScrollView) {
        if !playing, picked != nil, abs(s.contentOffset.y - pickedAt) > 40 { picked = nil; sheet.rest(nil) }
    }

    func scrollViewDidEndScrollingAnimation(_ s: UIScrollView) { gliding = false }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        if playing { stop(); return }
        guard let r = sheet.row(at: g.location(in: sheet)) else { return }
        picked = picked == r ? nil : r
        pickedAt = sheet.contentOffset.y
        tap()
        sheet.rest(picked)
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
