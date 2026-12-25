import SwiftUI
import AVFoundation
import LouieEngine

/// Keeps the tuner's ear on its own queue and tells the screen what it hears.
@MainActor
final class TunerModel: ObservableObject {
    enum State: Equatable { case asking, starting, listening, off(String) }
    struct Seen: Equatable {
        var reading: TunerEar.Reading?
        var done = [Bool](repeating: false, count: 6)
        var current = 0
        var finished = false
    }
    @Published private(set) var state = State.starting
    @Published private(set) var seen = Seen()
    @Published private(set) var mode = TunerEar.Mode.acoustic
    @Published private(set) var tuning = "standard"
    @Published private(set) var guided = true
    @Published private(set) var a4 = 440.0
    /// How far each string had drifted, for the player's own record.
    var onFinish: () -> Void = {}

    private let q = DispatchQueue(label: "tuner", qos: .userInitiated)
    private nonisolated(unsafe) var ear = TunerEar() // only on q
    private nonisolated(unsafe) var sound: [Float] = [] // only on q
    private nonisolated(unsafe) var heard = 0.0 // only on q
    /// While the phone plays a string's note, the tuner must not hear it as the guitar. Only on q.
    private nonisolated(unsafe) var deafUntil = 0.0
    private var spoke = (at: 0.0, words: "")
    private let mic = Microphone()
    private var fake: Timer?

    func open(mode m: TunerEar.Mode, tuning t: String, guided g: Bool, a4 a: Double, explained: Bool) {
        mode = m; tuning = tunings[t] == nil ? "standard" : t; guided = g; a4 = a.isFinite ? min(450, max(430, a.rounded())) : 440
        let (mm, tt, gg, aa) = (mode, tuning, guided, a4)
        q.async { self.ear = TunerEar(mode: mm, tuning: tt, guided: gg, a4: aa); self.show([]) }
        mic.onCut = { [weak self] in MainActor.assumeIsolated { self?.state = .off("The microphone was interrupted. Tap Listen again.") } }
        #if DEBUG
        if Demo.flag("-fakeGuitar") { pretend(); return }
        #endif
        switch Microphone.allowed {
        case true?: listen()
        case false?: state = .off("The microphone is off for Louie. Turn it on in Settings, then come back. You can still tap a key to hear its note.")
        case nil: state = .asking
        }
    }

    func allow() {
        state = .starting
        Task {
            if await Microphone.ask() { listen() } else { state = .off("The microphone is off for Louie. Turn it on in Settings, then come back. You can still tap a key to hear its note.") }
        }
    }

    func listen() {
        do {
            try mic.start { [weak self] x, rate, _ in self?.q.async { self?.take(x, rate) } }
            state = .listening
            UIApplication.shared.isIdleTimerDisabled = true
        } catch { state = .off("The microphone isn't available right now. Tap Listen again.") }
    }

    /// Looks at the last 4,096 samples every 45 ms of sound, however the phone cuts it up.
    nonisolated private func take(_ heardNow: [Float], _ rate: Double) {
        let x = CACurrentMediaTime() < deafUntil ? [Float](repeating: 0, count: heardNow.count) : heardNow
        let hop = max(1, Int(rate * 0.045))
        var at = 0
        var moments: [TunerEar.Moment] = []
        while at < x.count {
            let n = min(hop - Int(heard) % hop, x.count - at)
            sound += x[at..<(at + n)]
            at += n
            heard += Double(n)
            if sound.count > 4096 { sound.removeFirst(sound.count - 4096) }
            if Int(heard) % hop == 0 && sound.count == 4096 { moments += ear.hear(sound, sampleRate: rate, now: heard / rate * 1000 + 1000) }
        }
        show(moments)
    }

    nonisolated private func show(_ moments: [TunerEar.Moment]) {
        let s = Seen(reading: ear.reading, done: ear.done, current: ear.current, finished: ear.finished)
        DispatchQueue.main.async { MainActor.assumeIsolated {
            if self.seen != s { self.seen = s }
            self.say(s)
            for m in moments { self.mark(m) }
        } }
    }

    /// Tells a VoiceOver user which way to turn, at most once every second and a half.
    private func say(_ s: Seen) {
        guard UIAccessibility.isVoiceOverRunning, let words = s.reading?.say, words != spoke.words, CACurrentMediaTime() - spoke.at > 1.5 else { return }
        spoke = (CACurrentMediaTime(), words)
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    private func mark(_ m: TunerEar.Moment) {
        switch m {
        case .inZone: tap()
        case .stringDone(let n):
            tap(.medium)
            chime(1318.5, 0.55, 0.26 + 0.02 * Double(min(5, max(1, n))))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { self.chime(1760, 0.75, 0.3) }
            UIAccessibility.post(notification: .announcement, argument: "\(n) of 6 in tune")
        case .allDone:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            for (i, f) in [659.3, 830.6, 987.8, 1318.5].enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * Double(i)) { self.chime(f, i == 3 ? 1.1 : 0.45, 0.34) } }
            UIAccessibility.post(notification: .announcement, argument: "All six strings are in tune")
            onFinish()
        }
    }

    private func chime(_ f: Double, _ len: Double, _ gain: Double) {
        mic.play(PhoneSound.make(len) { t in (sin(2 * .pi * f * t) + 0.35 * sin(4 * .pi * f * t)) * PhoneSound.swell(t, peak: gain, rise: 0.01, len: len) })
    }

    /// The note a string should sound, when its key is tapped.
    private let tones = AVAudioPlayerNode()
    private var toneEngine: AVAudioEngine?
    func tapKey(_ i: Int) {
        guard let notes = tunings[tuning]?.notes, notes.indices.contains(i) else { return }
        let f = noteFreq(notes[i], a4)
        let b = PhoneSound.make(2.1) { t in (0.5 * asin(sin(2 * .pi * f * t)) * 0.64 + 0.18 * sin(4 * .pi * f * t) + 0.08 * sin(6 * .pi * f * t)) * PhoneSound.swell(t, peak: 0.6, rise: 0.01, len: 2.1) }
        // a new tone cuts off the last, so the tuner's silence covers all of it
        if mic.on { mic.play(b, insteadOfLast: true) } else {
            do {
                try PhoneSound.forPlaying()
                let e = toneEngine ?? AVAudioEngine()
                if toneEngine == nil { e.attach(tones); e.connect(tones, to: e.mainMixerNode, format: b?.format); toneEngine = e }
                if !e.isRunning { try e.start() }
                if let b = b { tones.scheduleBuffer(b, at: nil, options: .interrupts, completionHandler: nil); tones.play() }
            } catch {}
        }
        q.async { self.deafUntil = CACurrentMediaTime() + 2.3; self.ear.pick(i); self.show([]) }
    }

    func set(mode m: TunerEar.Mode) { mode = m; q.async { self.ear.mode = m; self.show([]) } }
    func set(tuning t: String) { tuning = t; q.async { self.ear.tuning = t; self.show([]) } }
    func set(guided g: Bool) { guided = g; q.async { self.ear.guided = g; self.show([]) } }
    func set(a4 a: Double) { a4 = a; q.async { self.ear.a4 = a; self.show([]) } }
    func again() { q.async { self.ear.again(); self.show([]) } }

    private var closed = false
    /// Once only: a song started from here keeps the screen on after this page has gone.
    func close() {
        guard !closed else { return }
        closed = true
        fake?.invalidate()
        mic.stop()
        toneEngine?.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// The app went away: let the microphone go.
    func leave() { if mic.on { mic.stop(); state = .off("Tap Listen again when you're ready.") } }

    #if DEBUG
    /// A made-up guitar for the simulator: each string starts flat and is brought up to its note.
    private func pretend() {
        state = .listening
        let steady = Demo.value("LOUIE_CENTS").flatMap(Double.init)
        var phase = 0.0
        var age = 0.0
        var last = -2
        fake = Timer.scheduledTimer(withTimeInterval: 0.045, repeats: true) { [weak self] _ in
            self?.q.async {
                guard let self = self else { return }
                let i = self.ear.mode == .chromatic ? 1 : self.ear.current
                if i != last { last = i; age = 0 }
                guard let notes = tunings[self.ear.tuning]?.notes, notes.indices.contains(i) else { return self.take([Float](repeating: 0, count: 2160), 48000) }
                let off = steady ?? min(0, -24 + age * 20)
                let f = noteFreq(notes[i], self.ear.a4) * pow(2, off / 1200)
                let x = (0..<2160).map { _ -> Float in
                    phase += 2 * .pi * f / 48000
                    return Float(0.12 * (sin(phase) + 0.4 * sin(2 * phase) + 0.2 * sin(3 * phase)))
                }
                age += 0.045
                self.take(x, 48000)
            }
        }
    }
    #endif
}

struct TunerView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.colorScheme) private var scheme
    private var inTune: Bool { t.seen.finished && t.mode != .chromatic }
    var tuning = "standard"
    /// The song to go to once the guitar is ready.
    var play: (title: String, go: () -> Void)?
    @StateObject private var t = TunerModel()

    var body: some View {
        VStack(spacing: 12) {
            top
            readout
            if t.mode != .chromatic && !t.seen.finished { meter }
            stage.frame(maxHeight: .infinity)
            foot
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background { if inTune { ZStack { Color.black; Image("tolex-dark").resizable(resizingMode: .tile).opacity(0.5); StageLight() }.ignoresSafeArea().accessibilityHidden(true) } else { Grain() } }
        .environment(\.colorScheme, inTune ? .dark : scheme)
        .animation(calm ? nil : .easeOut(duration: 0.4), value: inTune)
        .onAppear {
            let s = store.settings
            t.onFinish = { store.setting("lastTuned", .number(Clock.phone.now)) }
            t.open(mode: TunerEar.Mode(rawValue: s["tunerMode"]?.stringValue ?? "") ?? .acoustic, tuning: tuning,
                   guided: s["tunerGuided"]?.boolValue ?? true, a4: s["a4"]?.numberValue ?? 440, explained: s["micExplained"]?.boolValue == true)
        }
        .onDisappear { t.close() }
        .onChange(of: phase) { _, p in if p == .background { t.leave() } }
    }

    private var top: some View {
        HStack {
            Menu {
                Picker("Instrument", selection: Binding(get: { t.mode }, set: { t.set(mode: $0); store.setting("tunerMode", .string($0.rawValue)) })) {
                    ForEach(TunerEar.Mode.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                if t.mode == .chromatic {
                    Picker("A is", selection: Binding(get: { Int(t.a4) }, set: { t.set(a4: Double($0)); store.setting("a4", .num($0)) })) { ForEach(430...450, id: \.self) { Text("\($0) Hz").tag($0) } }.pickerStyle(.menu)
                } else {
                    Picker("Tuning", selection: Binding(get: { t.tuning }, set: { t.set(tuning: $0) })) {
                        ForEach(["standard", "dropd", "halfdown", "wholedown", "dadgad", "openg", "opend"], id: \.self) { Text(tunings[$0]?.name ?? $0).tag($0) }
                    }
                }
            } label: {
                Label(t.mode == .chromatic ? "Chromatic" : "\(tunings[t.tuning]?.name ?? "") \u{B7} \(t.mode.rawValue.capitalized)", systemImage: "chevron.down").labelStyle(TrailingIcon())
                    .font(.louie(.semibold, 15, .subheadline)).foregroundStyle(Color.ink).padding(.horizontal, 14).frame(minHeight: 44).modifier(Plate(corner: 22))
            }
            Spacer()
            Button("Done") { dismiss() }.font(.row).frame(minWidth: 60, minHeight: 44)
        }
    }

    private var readout: some View {
        let r = t.seen.reading
        let title: String, say: String, small: String
        if t.seen.finished && t.mode != .chromatic { title = "All in tune"; say = "\(tunings[t.tuning]?.name ?? "") \u{B7} 6 of 6"; small = " " } else if let r = r {
            title = r.note; say = r.say; small = "\(r.cents > 0 ? "+" : "")\(r.cents) cents \u{B7} \(String(format: "%.1f", r.hz)) Hz"
        } else if case .off(let why) = t.state { title = "Not listening"; say = why; small = " " } else if t.state == .listening {
            title = "Listening"; small = " "
            say = t.mode == .chromatic ? "Play a note" : t.seen.current >= 0 ? "Play the \(TunerEar(tuning: t.tuning).name(t.seen.current)) string" : "Play a string"
        } else { title = "Tuner"; say = t.state == .asking ? "" : "Starting the microphone"; small = " " }
        return VStack(spacing: 4) {
            Text(title).font(.custom(Face.title.rawValue, size: r != nil && !t.seen.finished ? 64 : 30, relativeTo: .largeTitle)).lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(r?.good == true || t.seen.finished ? Color.good : Color.ink)
            Text(say).font(.row).foregroundStyle(Color.ink).multilineTextAlignment(.center).accessibilityIdentifier("tuner-say")
            Text(small).font(.sub.monospacedDigit()).foregroundStyle(Color.ink2)
        }
        .frame(minHeight: 128)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// The meter's middle is stretched, so the last few cents are easy to see.
    private var meter: some View {
        let r = t.seen.reading
        return VStack(spacing: 6) {
            HStack { Text("Flat, tune up"); Spacer(); Text("In tune"); Spacer(); Text("Sharp, tune down") }.font(.louie(.semibold, 12, .caption)).foregroundStyle(Color.muted)
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.card).overlay(Capsule().strokeBorder(Color.hairline))
                    Rectangle().fill(Color.good.opacity(0.3)).frame(width: w * (meterPos(3) - meterPos(-3)) / 100).offset(x: w * meterPos(-3) / 100)
                    ForEach([-50, -40, -30, -20, -15, -10, -5, 5, 10, 15, 20, 30, 40, 50], id: \.self) { c in
                        Rectangle().fill(Color.muted.opacity(0.6)).frame(width: 1, height: abs(c) % 40 == 10 ? 22 : 12).position(x: w * meterPos(Double(c)) / 100, y: 20)
                    }
                    Rectangle().fill(Color.good).frame(width: 3, height: 40).position(x: w / 2, y: 20)
                    if let r = r {
                        Circle().fill(r.good ? Color.good : Color(Ink.lit)).overlay(Circle().strokeBorder(Color.black.opacity(0.4)))
                            .frame(width: 26, height: 26).position(x: w * meterPos(Double(max(-50, min(50, r.cents)))) / 100, y: 20)
                            .animation(calm ? nil : .linear(duration: 0.08), value: r.cents)
                    }
                }
            }
            .frame(height: 40)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var stage: some View {
        if t.state == .asking {
            VStack(spacing: 14) {
                Text("Louie listens to tune your guitar").font(.sheetTitle).multilineTextAlignment(.center)
                Text("The microphone is on only while the tuner is open. Nothing is recorded or sent anywhere.").font(.sub).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
                Button("Continue") { store.setting("micExplained", .bool(true)); t.allow() }.buttonStyle(FilledButton())
            }
            .foregroundStyle(Color.ink).padding(18).modifier(Plate())
        } else if t.mode == .chromatic { Dial(reading: t.seen.reading) } else if inTune { ready } else {
            HeadView(head: t.mode == .electric ? .electric : .acoustic, seen: t.seen, tuning: t.tuning) { t.tapKey($0) }
        }
    }

    /// All six strings in tune: the other place Louie comes out.
    private var ready: some View {
        let names = TunerEar(tuning: t.tuning)
        return VStack(spacing: 28) {
            Image("louie-cheer").resizable().scaledToFit().frame(maxWidth: 270).shadow(color: .black.opacity(0.5), radius: 16, y: 16)
                .transition(calm ? .opacity : .scale(scale: 0.6, anchor: .bottom).combined(with: .opacity)).accessibilityHidden(true)
            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { i in
                    VStack(spacing: 4) {
                        Text(names.name(i)).font(.custom(Face.title.rawValue, fixedSize: 19)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6)
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.good)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64).background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.good, lineWidth: 1.5))
                }
            }
            .accessibilityHidden(true)
        }
        .frame(maxHeight: .infinity)
    }

    private var foot: some View {
        VStack(spacing: 10) {
            if case .off = t.state {
                if Microphone.allowed == false {
                    Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(QuietButton())
                } else { Button("Listen again") { t.allow() }.buttonStyle(QuietButton()) }
            }
            if t.mode != .chromatic {
                if t.seen.finished, let p = play { Button { t.close(); dismiss(); p.go() } label: { Label("Play \(p.title)", systemImage: "play.fill").lineLimit(1) }.buttonStyle(FilledButton()) }
                if t.seen.finished { Button("Tune again") { t.again() }.buttonStyle(QuietButton()) } else {
                    HStack {
                        Toggle("Guided", isOn: Binding(get: { t.guided }, set: { t.set(guided: $0); store.setting("tunerGuided", .bool($0)) })).fixedSize()
                        Spacer()
                        Text(t.guided || t.seen.done.contains(true) ? "\(t.seen.done.filter { $0 }.count) of 6 in tune" : "Follows the string you play")
                    }
                    .font(.sub).foregroundStyle(Color.ink2).frame(minHeight: 44)
                }
            }
        }
    }
}

/// The painted headstock, with the strings and the string being tuned drawn over it.
private struct HeadView: View {
    let head: Headstock
    let seen: TunerModel.Seen
    let tuning: String
    let tapKey: (Int) -> Void

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width / (head.size.width + 60), g.size.height / head.size.height)
            let good = seen.reading?.good == true
            let names = TunerEar(tuning: tuning)
            ZStack(alignment: .topLeading) {
                Image(head.image).resizable().frame(width: head.size.width * k, height: head.size.height * k).accessibilityHidden(true)
                Canvas { c, _ in
                    c.scaleBy(x: k, y: k)
                    for (i, s) in head.strings.enumerated() {
                        var p = Path()
                        p.move(to: s.post); p.addLine(to: CGPoint(x: s.nut, y: head.nutY))
                        let on = i == seen.current && !seen.finished
                        c.stroke(p, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: on ? 30 : 14, lineCap: .round))
                        c.stroke(p, with: .color(on ? (good ? .good : Color(Ink.lit)) : Color(white: 0.85)), style: StrokeStyle(lineWidth: on ? 18 : 7, lineCap: .round))
                        if on || seen.done[i] {
                            let r = on ? s.radius : s.radius * 0.55
                            c.fill(Path(ellipseIn: CGRect(x: s.post.x - r, y: s.post.y - r, width: r * 2, height: r * 2)), with: .color(on && !good ? Color(Ink.lit) : .good))
                        }
                        let key = Path(roundedRect: s.key, cornerRadius: 44)
                        if on { c.fill(key, with: .color(good ? .good : Color(Ink.lit))) } else if seen.done[i] { c.stroke(key, with: .color(.good), lineWidth: 12) }
                        c.draw(Text(names.name(i)).font(.custom(Face.title.rawValue, fixedSize: 92)).foregroundStyle(Color(red: 0.12, green: 0.1, blue: 0.08)), at: CGPoint(x: s.key.midX, y: s.key.midY))
                    }
                }
                .accessibilityHidden(true)
                ForEach(0..<6, id: \.self) { i in
                    let s = head.strings[i]
                    let w = max(52, s.key.width * k + 24), h = max(48, s.key.height * k + 8)
                    Button { tapKey(i) } label: {
                        ZStack {
                            Color.clear
                            if seen.done[i] && i != seen.current { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.good).offset(x: s.left ? -s.key.width * k * 0.5 - 12 : s.key.width * k * 0.5 + 12) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).frame(width: w, height: h).position(x: s.key.midX * k, y: s.key.midY * k)
                    .accessibilityLabel("\(["Low E", "A", "D", "G", "B", "High E"][i]) string, \(names.name(i))\(seen.done[i] ? ", in tune" : "")")
                    .accessibilityHint("Plays its note")
                }
            }
            .frame(width: head.size.width * k, height: head.size.height * k)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The chromatic dial: 50 cents each side.
private struct Dial: View {
    let reading: TunerEar.Reading?
    var body: some View {
        Canvas { c, size in
            let r = min(size.width * 0.46, size.height * 0.8)
            let at = CGPoint(x: size.width / 2, y: size.height * 0.5 + r * 0.5)
            func on(_ cents: Double, _ d: CGFloat) -> CGPoint {
                let a = cents * 1.4 * .pi / 180
                return CGPoint(x: at.x + d * sin(a), y: at.y - d * cos(a))
            }
            for v in stride(from: -50, through: 50, by: 5) {
                var p = Path()
                p.move(to: on(Double(v), r - (v % 25 == 0 ? 18 : 10))); p.addLine(to: on(Double(v), r))
                c.stroke(p, with: .color(v == 0 ? .good : .muted), lineWidth: v == 0 ? 4 : v % 25 == 0 ? 2 : 1)
            }
            let cents = Double(max(-50, min(50, reading?.cents ?? 0)))
            var n = Path()
            n.move(to: at); n.addLine(to: on(cents, r - 24))
            let color: Color = reading == nil ? .muted.opacity(0.5) : reading?.good == true ? .good : Color(Ink.lit)
            c.stroke(n, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            c.fill(Path(ellipseIn: CGRect(x: at.x - 8, y: at.y - 8, width: 16, height: 16)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}
