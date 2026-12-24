import SwiftUI
import AVFoundation
import LouieEngine

/// Measures how much later the phone hears a click than it was sent, which the lessons need to know.
@MainActor
final class ClickDelay: ObservableObject {
    struct Result: Equatable { let ms: Double; let spread: Double; let heard: Int; let route: String; let phoneSays: Double }
    enum Phase: Equatable { case ready, running, done(Result), trouble(String) }
    @Published private(set) var phase = Phase.ready
    static let clicks = 12
    private let mic = Microphone()
    private let q = DispatchQueue(label: "clicks")
    private nonisolated(unsafe) var sound: [Float] = [] // only on q
    private nonisolated(unsafe) var began: Double? // only on q
    private nonisolated(unsafe) var rate = 48000.0 // only on q
    private var run: Task<Void, Never>?

    func start() {
        phase = .running
        run = Task {
            guard await Microphone.ask() else { phase = .trouble("The microphone is off for Louie. Turn it on in Settings, then try again."); return }
            q.sync { sound = []; began = nil }
            mic.onCut = { [weak self] in MainActor.assumeIsolated { self?.run?.cancel(); self?.phase = .trouble("The test was interrupted. Try again.") } }
            do {
                try mic.start { [weak self] x, r, t in
                    self?.q.async { guard let self = self else { return }; if self.began == nil { self.began = t; self.rate = r }; self.sound += x }
                }
            } catch { phase = .trouble("The microphone isn't available right now. Try again."); return }
            defer { mic.stop() }
            let session = AVAudioSession.sharedInstance()
            let route = (session.currentRoute.outputs.first?.portName ?? "?") + " to " + (session.currentRoute.inputs.first?.portName ?? "?")
            let says = (session.outputLatency + session.inputLatency) * 1000
            try? await Task.sleep(for: .milliseconds(600))
            let first = CACurrentMediaTime() + 0.3
            let sent = (0..<Self.clicks).map { first + Double($0) * 0.5 }
            let b = PhoneSound.make(0.02) { t in sin(2 * .pi * 2000 * t) * PhoneSound.swell(t, peak: 0.9, rise: 0.0005, len: 0.02) }
            for s in sent { mic.play(b, at: s) }
            try? await Task.sleep(for: .seconds(Double(Self.clicks) * 0.5 + 0.8))
            if Task.isCancelled { return }
            let (x, r, t0) = q.sync { (sound, rate, began ?? first) }
            let delays = clickDelays(x, rate: r, clicks: sent.map { $0 - t0 })
            if let m = middleAndSpread(delays), delays.count >= Self.clicks / 2 {
                phase = .done(Result(ms: m.middle * 1000, spread: m.spread * 1000, heard: delays.count, route: route, phoneSays: says))
            } else { phase = .trouble("I couldn't hear enough of the clicks. Turn the volume up, keep the room quiet, and try again.") }
        }
    }

    func stop() { run?.cancel(); mic.stop(); if phase == .running { phase = .ready } }
}

struct ClickDelayView: View {
    @StateObject private var c = ClickDelay()
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("Louie plays \(ClickDelay.clicks) clicks and listens for them. Put the phone down, turn the volume up, and keep the room quiet for about 8 seconds.")
                    .font(.sub).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, alignment: .leading)
                switch c.phase {
                case .ready: EmptyView()
                case .running: ProgressView("Listening for the clicks").padding(30)
                case .trouble(let why): Text(why).foregroundStyle(Color.bad)
                case .done(let r):
                    VStack(spacing: 6) {
                        Text("\(Int(r.ms.rounded())) ms").font(.custom(Face.mono.rawValue, size: 56, relativeTo: .largeTitle)).minimumScaleFactor(0.5).lineLimit(1)
                        Text("later than sent, give or take \(Int(r.spread.rounded())) ms").font(.sub)
                        Text("\(r.heard) of \(ClickDelay.clicks) clicks heard. \(r.route). The phone itself says \(Int(r.phoneSays.rounded())) ms.").font(.sub).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(18).modifier(Plate())
                }
                Button(c.phase == .ready ? "Start" : "Test again") { c.start() }.buttonStyle(FilledButton()).disabled(c.phase == .running)
            }
            .font(.row).foregroundStyle(Color.ink).padding(20)
        }
        .background(Grain()).navigationTitle("Click delay").navigationBarTitleDisplayMode(.inline)
        .onDisappear { c.stop() }
    }
}
