import AVFoundation
import LouieEngine

let noSound = "The phone is using the sound for something else, such as a call. Try again when it's free."

/// What the beat sounds like. Stored as the web app stores it: `metronome` on or off, `metroSound` "click" or anything else.
enum BeatSound: String {
    case off, kick, click
    init(_ settings: Json) {
        self = settings["metronome"]?.boolValue != true ? .off : settings["metroSound"]?.stringValue == "click" ? .click : .kick
    }
}

/// The phone's sound, shared by everything that plays or listens.
enum PhoneSound {
    static func forPlaying() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playback, options: [.mixWithOthers])
        try s.setActive(true)
    }
    /// `raw` leaves the microphone as it is: no voice clean-up, which would bend a guitar's sound.
    static func forListening() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try s.setPreferredIOBufferDuration(0.01)
        try s.setActive(true)
    }
    /// Where the sound goes, such as "Speaker".
    static var output: String { AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "?" }
    static func done() { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }

    /// A short sound worked out from its shape, at 48,000 samples a second.
    static func make(_ seconds: Double, rate: Double = 48000, _ wave: (Double) -> Double) -> AVAudioPCMBuffer? {
        guard let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(seconds * rate)) else { return nil }
        b.frameLength = b.frameCapacity
        for i in 0..<Int(b.frameLength) { b.floatChannelData?[0][i] = Float(max(-1, min(1, wave(Double(i) / rate)))) }
        return b
    }

    /// Rises fast to `peak`, then dies away by `len`, as the web app's sounds do.
    static func swell(_ t: Double, peak: Double, rise: Double, len: Double) -> Double {
        t < rise ? 0.0001 * pow(peak / 0.0001, t / rise) : t < len ? peak * pow(0.0001 / peak, (t - rise) / (len - rise)) : 0
    }

    static func click(accent: Bool) -> AVAudioPCMBuffer? {
        make(0.09) { t in sin(2 * .pi * (accent ? 1320 : 880) * t) * swell(t, peak: accent ? 0.3 : 0.18, rise: 0.005, len: 0.08) }
    }
    static func kick(accent: Bool) -> AVAudioPCMBuffer? {
        // the pitch falls from 150 to 50 in 0.12 s: this is its phase
        let k = log(50.0 / 150) / 0.12
        return make(0.34) { t in
            let phase = t < 0.12 ? 150 * (exp(k * t) - 1) / k : 150 * (exp(k * 0.12) - 1) / k + 50 * (t - 0.12)
            let thump = sin(2 * .pi * phase) * swell(t, peak: 0.75, rise: 0.003, len: 0.32)
            let tick = t < 0.02 ? sin(2 * .pi * 1800 * t) * swell(t, peak: 0.12, rise: 0.003, len: 0.02) : 0
            return (thump + tick) * (accent ? 1.25 : 0.85)
        }
    }
}

/// Plays beats at exact times: each is handed to the phone a little ahead, on the same clock the page moves by.
final class BeatPlayer: @unchecked Sendable {
    private let q = DispatchQueue(label: "beats", qos: .userInteractive)
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var timer: DispatchSourceTimer?
    private var sounds: [BeatSound: [Bool: AVAudioPCMBuffer]] = [:]
    // read and written only on q
    private var next = 0.0
    private var beat = 0
    private var inBar = 4
    private var countBeats = 0
    private var sound = BeatSound.off
    private var dropOut = false
    private var spb = 0.6
    private var run = 0
    /// Called on the main queue as each beat sounds, with its place in the bar from 0.
    var onBeat: ((Int) -> Void)?
    /// Called on the main queue when the phone took the sound away, such as for a call.
    var onCut: (() -> Void)?
    /// Called on the main queue when the phone wouldn't let the sound start.
    var onRefused: (() -> Void)?

    private let lock = NSLock()
    private var _running = false
    private var _volume = 0.8
    var running: Bool { lock.withLock { _running } }
    var volume: Double {
        get { lock.withLock { _volume } }
        set { lock.withLock { _volume = min(1.5, max(0, newValue)) }; q.async { self.player?.volume = Float(self.volume) } }
    }
    /// Seconds from one beat to the next. A change takes hold on the next beat.
    var seconds: Double {
        get { q.sync { spb } }
        set { q.async { self.spb = max(0.1, newValue) } }
    }

    private var watchers: [NSObjectProtocol] = []

    deinit { watchers.forEach { NotificationCenter.default.removeObserver($0) } }

    init() {
        watchers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] n in
            guard let self = self else { return }
            // headphones came or went: carry on in the new place
            self.q.async { if let e = self.engine, n.object as? AVAudioEngine === e, self.timer != nil {
                try? e.start()
                // playing on a stopped engine would crash
                if e.isRunning { self.player?.play() } else { self.cut() }
            } }
        })
        watchers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] n in
            if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { self?.q.async { self?.cut() } }
        })
    }

    /// Only on q.
    private func cut() {
        guard running else { return }
        lock.withLock { _running = false }
        halt()
        DispatchQueue.main.async { self.onCut?() }
    }

    /// Starts on the clock's second `at`. A count-in is heard even when the beat is off, as clicks.
    func start(at: Double, beatsInBar: Int, countIn: Bool, sound s: BeatSound, dropOut d: Bool = false, seconds: Double) {
        lock.withLock { _running = true }
        q.async {
            self.halt()
            self.run += 1
            self.inBar = max(1, beatsInBar)
            self.countBeats = countIn ? self.inBar : 0
            self.sound = s
            self.dropOut = d
            self.spb = max(0.1, seconds)
            self.beat = 0
            self.next = at + 0.02
            guard self.wake() else { self.cut(); DispatchQueue.main.async { self.onRefused?() }; return }
            let t = DispatchSource.makeTimerSource(queue: self.q)
            t.schedule(deadline: .now(), repeating: .milliseconds(25))
            t.setEventHandler { [weak self] in self?.fill() }
            self.timer = t
            t.resume()
        }
    }

    /// Stops the beat. With `after`, only once the count-in's last click has sounded.
    func stop(after: Bool = false) {
        lock.withLock { _running = false }
        q.async {
            if after {
                self.timer?.cancel()
                self.timer = nil
                let r = self.run
                self.q.asyncAfter(deadline: .now() + 0.5) { if self.run == r { self.halt() } }
            } else { self.halt() }
        }
    }

    private func halt() {
        run += 1
        timer?.cancel()
        timer = nil
        player?.stop()
        engine?.pause()
    }

    private func wake() -> Bool {
        if sounds.isEmpty {
            sounds[.kick] = [true: PhoneSound.kick(accent: true), false: PhoneSound.kick(accent: false)].compactMapValues { $0 }
            sounds[.click] = [true: PhoneSound.click(accent: true), false: PhoneSound.click(accent: false)].compactMapValues { $0 }
        }
        do {
            try PhoneSound.forPlaying()
            let e = engine ?? AVAudioEngine()
            let p = player ?? AVAudioPlayerNode()
            if engine == nil {
                e.attach(p)
                e.connect(p, to: e.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
                engine = e
                player = p
            }
            p.volume = Float(volume)
            if !e.isRunning { try e.start() }
            guard e.isRunning else { return false }
            p.play()
            return true
        } catch { return false }
    }

    private func fill() {
        let now = CACurrentMediaTime()
        while next < now + 0.12 {
            // after a stall, the beats that already passed are skipped, on the same grid
            let skip = beatsLate(now - next, spb)
            if skip > 0 { next += Double(skip) * spb; beat += skip; continue }
            let counting = beat < countBeats
            if !counting && sound == .off { return }
            let place = beat % inBar
            let quiet = !counting && dropOut && (beat / inBar) % 2 == 1
            if !quiet, let b = sounds[sound == .off ? .click : sound]?[place == 0], engine?.isRunning == true {
                player?.scheduleBuffer(b, at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: next)), completionHandler: nil)
            }
            if onBeat != nil {
                let r = run
                q.asyncAfter(deadline: .now() + max(0, next - now)) { [weak self] in
                    guard let self = self, self.run == r else { return }
                    DispatchQueue.main.async { self.onBeat?(place) }
                }
            }
            next += spb
            beat += 1
        }
    }
}
