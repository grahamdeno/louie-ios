import SwiftUI
import LouieEngine

/// Records the 42 guitar takes Louie's hearing is measured on. Takes stay on this phone until the player shares them.
@MainActor
final class Recorder: ObservableObject {
    enum Phase: Equatable { case ready, counting(Int), recording(Double), review(quiet: Bool), trouble(String) }
    @Published private(set) var phase = Phase.ready
    @Published private(set) var done: Set<String> = []
    @Published private(set) var files: [URL] = []

    private let mic = Microphone()
    private let q = DispatchQueue(label: "recorder")
    private nonisolated(unsafe) var sound: [Float] = [] // only on q
    private nonisolated(unsafe) var keeping = false // only on q
    private nonisolated(unsafe) var rate = 48000.0 // only on q
    private var run: Task<Void, Never>?
    private let folder = URL.applicationSupportDirectory.appendingPathComponent("Louie/takes", isDirectory: true)
    static let savedRate = 22050.0

    var step: TakeStep? { takeList.first { !done.contains($0.id) } }

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        done = Set(UserDefaults.standard.stringArray(forKey: "louie.takesDone") ?? [])
        list()
        mic.onCut = { [weak self] in MainActor.assumeIsolated { self?.run?.cancel(); self?.phase = .trouble("The recording was interrupted. Try that take again.") } }
    }

    private func list() {
        files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func start() {
        guard let s = step else { return }
        run = Task {
            guard await Microphone.ask() else { phase = .trouble("The microphone is off for Louie. Turn it on in Settings, then try again."); return }
            do {
                q.sync { sound = []; keeping = false }
                try mic.start { [weak self] x, r, _ in
                    self?.q.async { guard let self = self, self.keeping else { return }; self.rate = r; self.sound += x }
                }
            } catch { phase = .trouble("The microphone isn't available right now. Try again."); return }
            UIApplication.shared.isIdleTimerDisabled = true
            defer { mic.stop(); UIApplication.shared.isIdleTimerDisabled = false }
            for n in [3, 2, 1] {
                phase = .counting(n)
                tap()
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            q.sync { keeping = true }
            tap(.heavy)
            let t0 = ContinuousClock.now
            while ContinuousClock.now - t0 < .seconds(s.seconds) {
                phase = .recording(Double((ContinuousClock.now - t0).components.seconds))
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
            }
            let loud = q.sync { () -> Float in keeping = false; return sound.reduce(0) { max($0, abs($1)) } }
            tap(.heavy)
            phase = .review(quiet: loud < 0.01)
        }
    }

    func cancel() {
        run?.cancel()
        mic.stop()
        q.async { self.keeping = false; self.sound = [] }
        if case .trouble = phase {} else { phase = .ready }
    }

    func keep(guitar: String, electric: Bool) {
        guard let s = step else { return }
        let (x, r) = q.sync { (sound, rate) }
        let id = String(UUID().uuidString.lowercased().prefix(6))
        let name = takeFileName(s, id: id, day: String(isoNow().prefix(10)))
        let small = downsample(x, from: r, to: Self.savedRate)
        let saved = min(r, Self.savedRate)
        let label = Json.object([
            "kind": .string(s.chords.count == 1 ? "chord" : "switch"), "chords": .array(s.chords.map { .string($0) }), "guitar": .string(String(guitar.prefix(40))),
            "body": .string(electric ? "electric" : "acoustic"), "list": .string("main"), "place": .string(s.place), "strum": .string(s.strum), "step": .string(s.id),
            "rate": .number(saved), "seconds": .number((Double(small.count) / saved * 10).rounded() / 10), "recorder": .string("iPhone app"),
            "version": .string(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""), "at": .string(isoNow())
        ])
        do {
            try wavFile(small, rate: Int(saved)).write(to: folder.appendingPathComponent(name + ".wav"), options: .atomic)
            try Data(label.stringify().utf8).write(to: folder.appendingPathComponent(name + ".json"), options: .atomic)
            finish(s)
        } catch { phase = .trouble("That take couldn't be saved. The phone may be full.") }
    }

    func skip() { if let s = step { finish(s) } }
    func again() { phase = .ready }

    private func finish(_ s: TakeStep) {
        done.insert(s.id)
        UserDefaults.standard.set(Array(done), forKey: "louie.takesDone")
        list()
        phase = .ready
    }

    func startOver() { done = []; UserDefaults.standard.set([String](), forKey: "louie.takesDone") }
    func deleteAll() { for f in files { try? FileManager.default.removeItem(at: f) }; list() }
}

struct RecorderView: View {
    @StateObject private var r = Recorder()
    @AppStorage("louie.guitar") private var guitar = ""
    @AppStorage("louie.guitarElectric") private var electric = false
    @State private var sharing = false
    @State private var deleting = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("Record chords so Louie learns to hear a guitar. One take at a time. Takes stay on this phone until you share them.")
                    .font(.sub).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 0) {
                    TextField("Your guitar's name", text: $guitar).frame(minHeight: 50)
                    Divider().overlay(Color.hairline)
                    Toggle("Electric", isOn: $electric).frame(minHeight: 50)
                }
                .font(.row).padding(.horizontal, 14).modifier(Plate())
                if let s = r.step { take(s) } else {
                    VStack(spacing: 12) { Text("That's all 42").font(.sheetTitle); Button("Start the list over") { r.startOver() }.buttonStyle(QuietButton()) }.padding(18).modifier(Plate())
                }
                if !r.files.isEmpty {
                    Button("Share \(count(r.files.count / 2, "take"))") { sharing = true }.buttonStyle(QuietButton())
                    Button("Delete the takes on this phone", role: .destructive) { deleting = true }.frame(minHeight: 44)
                }
            }
            .foregroundStyle(Color.ink).padding(20)
        }
        .background(Grain()).navigationTitle("Guitar recorder").navigationBarTitleDisplayMode(.inline)
        .onDisappear { r.cancel() }
        .sheet(isPresented: $sharing) { ShareSheet(items: r.files) }
        .confirmationDialog("Delete every take on this phone?", isPresented: $deleting, titleVisibility: .visible) { Button("Delete", role: .destructive) { r.deleteAll() } }
    }

    private func take(_ s: TakeStep) -> some View {
        VStack(spacing: 14) {
            Text("Take \((takeList.firstIndex(of: s) ?? 0) + 1) of \(takeList.count)").font(.label).foregroundStyle(Color.muted)
            Text(s.chords.joined(separator: "  \u{2194}  ")).font(.bigTitle)
            HStack(spacing: 10) { ForEach(s.chords, id: \.self) { ChordCard(name: $0) } }
            Text(takeSetup(s)).font(.row)
            Text(takeSteps(s)).font(.sub).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            switch r.phase {
            case .ready:
                Button("Start") { r.start() }.buttonStyle(FilledButton())
                Button("Skip this one") { r.skip() }.frame(minHeight: 44)
            case .counting(let n):
                Text("\(n)").font(.custom(Face.title.rawValue, fixedSize: 64)).foregroundStyle(Color.tealText)
                Button("Cancel") { r.cancel() }.buttonStyle(QuietButton())
            case .recording(let t):
                Label("Recording", systemImage: "record.circle").font(.row).foregroundStyle(Color.bad)
                ProgressView(value: min(t, s.seconds), total: s.seconds)
                Button("Cancel") { r.cancel() }.buttonStyle(QuietButton())
            case .review(let quiet):
                Text(quiet ? "I barely heard anything. Try again a little louder, or with the phone closer." : "Got it.").font(.row).multilineTextAlignment(.center)
                Button("Keep") { r.keep(guitar: guitar, electric: electric) }.buttonStyle(FilledButton())
                Button("Try again") { r.again() }.buttonStyle(QuietButton())
            case .trouble(let why):
                Text(why).font(.sub).foregroundStyle(Color.bad).multilineTextAlignment(.center)
                Button("Try again") { r.again() }.buttonStyle(QuietButton())
            }
        }
        .frame(maxWidth: .infinity).padding(18).modifier(Plate())
    }
}
