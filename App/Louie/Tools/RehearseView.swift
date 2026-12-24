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
                HStack {
                    Text("Rehearse").font(.bigTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer()
                    RoundIcon(name: "tuningfork", label: "Tuner") { m.stop(); tuning = true }
                }
                VStack(spacing: 20) {
                    Text("METRONOME").font(.label).kerning(1).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        Text("\(m.bpm)").font(.custom(Face.mono.rawValue, size: 76, relativeTo: .largeTitle)).foregroundStyle(Color.ink)
                            .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.identity)
                        Text("beats a minute").font(.sub).foregroundStyle(Color.ink2)
                    }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("bpm")
                    HStack(spacing: 10) {
                        ForEach(0..<m.beats, id: \.self) { i in
                            Circle().fill(m.lit == i ? (i == 0 ? Color.good : Color.tealText) : Color.mesh)
                                .overlay(Circle().strokeBorder(Color.hairline)).frame(width: i == 0 ? 22 : 16, height: i == 0 ? 22 : 16)
                        }
                    }
                    .frame(height: 26).accessibilityHidden(true)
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
                .padding(18).frame(maxWidth: .infinity).modifier(Plate())
            }
            .padding(20)
        }
        .background(Grain())
        .onDisappear { m.stop() }
        .onChange(of: phase) { _, p in if p == .background { m.stop() } }
        .alert("No sound right now", isPresented: $m.refused) { Button("OK") {} } message: { Text(noSound) }
        .fullScreenCover(isPresented: $tuning) { TunerView() }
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
        player.onBeat = { [weak self] i in MainActor.assumeIsolated { if self?.on == true { self?.lit = i } } }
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
