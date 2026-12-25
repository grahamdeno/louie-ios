import SwiftUI
import LouieEngine

/// The tools you play with: the metronome on the page, and the tuner a tap away.
struct RehearseView: View {
    @EnvironmentObject private var store: LibraryStore
    @StateObject private var m = Metronome()
    @State private var tuning = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("Rehearse").font(.bigTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                tunerCard
                VStack(spacing: 20) {
                    ring
                    HStack(spacing: 12) {
                        Button { m.set(m.bpm - 1) } label: { Image(systemName: "minus").frame(width: 48, height: 48).modifier(Plate(corner: 24)) }.accessibilityLabel("Slower")
                        Slider(value: Binding(get: { Double(m.bpm) }, set: { m.set(Int($0.rounded())) }), in: 30...260).accessibilityLabel("Tempo").accessibilityValue("\(m.bpm) beats a minute")
                        Button { m.set(m.bpm + 1) } label: { Image(systemName: "plus").frame(width: 48, height: 48).modifier(Plate(corner: 24)) }.accessibilityLabel("Faster")
                    }
                    .foregroundStyle(Color.ink)
                    let pair = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    pair {
                        Button(m.on ? "Stop" : "Start") { m.toggle(sound, volume) }.buttonStyle(FilledButton()).accessibilityIdentifier("metronome-start")
                        Button("Tap the beat") { m.tapped() }.buttonStyle(QuietButton())
                    }
                    Picker("Beats in a bar", selection: Binding(get: { m.beats }, set: { m.setBeats($0, sound, volume) })) {
                        ForEach([2, 3, 4, 6], id: \.self) { Text("\($0) beats").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Sound", selection: Binding(get: { sound }, set: { s in store.setting("metroSound", .string(s.rawValue)); m.again(s, volume) })) {
                        Text("Bass drum").tag(BeatSound.kick)
                        Text("Click").tag(BeatSound.click)
                    }
                    .pickerStyle(.segmented)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(20)
        }
        .background(Grain())
        .onDisappear { m.stop() }
        .onChange(of: phase) { _, p in if p == .background { m.stop() } }
        .alert("No sound right now", isPresented: $m.refused) { Button("OK") {} } message: { Text(noSound) }
        .fullScreenCover(isPresented: $tuning) { TunerView() }
    }

    private var tunerCard: some View {
        Button { m.stop(); tuning = true } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tune your guitar").font(.louie(.title, 23, .title2))
                    if let w = lastTuned { Text(w).font(.louie(.medium, 15, .subheadline)) }
                }
                Spacer(minLength: 0)
                Image(systemName: "tuningfork").font(.system(size: 26, weight: .semibold))
            }
            .foregroundStyle(Color.onTeal).padding(22).frame(maxWidth: .infinity, minHeight: 96)
            .background(Color.teal, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(Press())
        .accessibilityLabel("Tuner").accessibilityValue(lastTuned ?? "")
    }

    private var lastTuned: String? {
        guard let t = store.settings["lastTuned"]?.numberValue, t > 0 else { return nil }
        let day = Date(timeIntervalSince1970: t / 1000)
        if Calendar.current.isDateInToday(day) { return "Last tuned today" }
        if Calendar.current.isDateInYesterday(day) { return "Last tuned yesterday" }
        return "Last tuned \(day.formatted(date: .abbreviated, time: .omitted))"
    }

    /// The tempo, with one part of the ring for each beat of the bar.
    private var ring: some View {
        ZStack {
            ForEach(0..<m.beats, id: \.self) { i in
                let gap = 0.022
                Circle().trim(from: Double(i) / Double(m.beats) + gap, to: Double(i + 1) / Double(m.beats) - gap)
                    .stroke(m.lit == i ? (i == 0 ? Color.soon : Color.tealText) : Color.hairline, style: StrokeStyle(lineWidth: m.lit == i ? 18 : 13, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                Text("\(m.bpm)").font(.custom(Face.title.rawValue, size: 68, relativeTo: .largeTitle)).monospacedDigit().foregroundStyle(Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.4).contentTransition(.identity)
                Text("beats a minute").font(.sub).foregroundStyle(Color.ink2).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
            }
            .padding(34)
            .accessibilityElement(children: .combine).accessibilityIdentifier("bpm")
        }
        .frame(width: 236, height: 236).padding(.vertical, 10)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var sound: BeatSound { store.settings["metroSound"]?.stringValue == "click" ? .click : .kick }
    private var volume: Double { store.settings["metroVol"]?.numberValue ?? 0.8 }
}

@MainActor
final class Metronome: ObservableObject {
    @Published private(set) var bpm = 90
    @Published private(set) var beats = 4
    @Published private(set) var on = false
    @Published private(set) var lit: Int?
    @Published var refused = false
    private let player = BeatPlayer()
    private var taps: [Double] = []

    init() {
        player.onBeat = { [weak self] i in MainActor.assumeIsolated { if self?.on == true { self?.lit = i; tap(i == 0 ? .medium : .light) } } }
        player.onRefused = { [weak self] in MainActor.assumeIsolated { self?.refused = true } }
        player.onCut = { [weak self] in MainActor.assumeIsolated { self?.stop() } }
    }

    func set(_ v: Int) {
        bpm = min(260, max(30, v))
        player.seconds = 60 / Double(bpm)
    }
    func tapped() {
        taps.append(CACurrentMediaTime() * 1000)
        taps = Array(taps.suffix(9))
        let t = tapTempo(taps)
        if t > 0 { set(t) }
        tap()
    }
    func toggle(_ s: BeatSound, _ v: Double) { on ? stop() : start(s, v) }
    private func start(_ s: BeatSound, _ v: Double) {
        on = true
        player.volume = v
        player.start(at: CACurrentMediaTime() + 0.05, beatsInBar: beats, countIn: false, sound: s, seconds: 60 / Double(bpm))
        UIApplication.shared.isIdleTimerDisabled = true
    }
    func again(_ s: BeatSound, _ v: Double) { if on { start(s, v) } }
    func setBeats(_ n: Int, _ s: BeatSound, _ v: Double) { beats = n; again(s, v) }
    func stop() {
        guard on else { return }
        on = false
        lit = nil
        player.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }
}
