import SwiftUI
import QuartzCore
import LouieEngine

/// Measures what only a real phone can show: whether Apple Music's clock runs steady, whether a song can play slower, and
/// how late the player taps. For testing. Nothing is recorded, and nothing leaves the phone unless the player copies it.
@MainActor
final class MusicTiming: ObservableObject {
    enum Phase: Equatable { case ready, running(String), tapping, trouble(String) }
    @Published private(set) var phase = Phase.ready
    @Published private(set) var lines: [String] = []
    private var taps: [Double] = []
    private var job: Task<Void, Never>?
    private let beats = BeatPlayer()
    private weak var box: MusicBox?
    static let clicks = 16
    /// Seconds to watch at full speed and slowed. Tests make them short.
    var watch = 40.0
    var slowWatch = 12.0

    func check(_ song: Json, _ box: MusicBox) {
        self.box = box
        job?.cancel()
        job = Task {
            do {
                phase = .running("Starting the recording")
                try await box.allowedOrAsk()
                let asked = CACurrentMediaTime()
                try await box.start(song.recordingId, at: 20)
                add("\(song["title"]?.stringValue ?? "Song"): started after \(ms(CACurrentMediaTime() - asked))")
                phase = .running("Playing at full speed. Let it run")
                add("Full speed: " + say(clockReport(try await see(box, watch))))
                phase = .running("Playing at 75%. Listen: is it slower?")
                if box.slow(to: 0.75) {
                    try await Task.sleep(for: .seconds(1))
                    add("At 75%: " + say(clockReport(try await see(box, slowWatch))))
                } else { add("At 75%: the phone didn't accept the slower speed") }
                box.stop()
                phase = .ready
            } catch {
                box.stop()
                if !(error is CancellationError) { phase = .trouble(error.localizedDescription) }
            }
        }
    }

    private func see(_ box: MusicBox, _ seconds: Double) async throws -> [(at: Double, second: Double)] {
        var out: [(at: Double, second: Double)] = []
        let from = CACurrentMediaTime()
        while CACurrentMediaTime() - from < seconds {
            guard box.state == .playing else { throw MusicProblem.failed }
            out.append((CACurrentMediaTime(), box.second))
            try await Task.sleep(for: .milliseconds(50))
        }
        return out
    }

    /// Clicks to tap along with.
    func tapTest() {
        job?.cancel()
        taps = []
        phase = .tapping
        let first = CACurrentMediaTime() + 0.8
        beats.volume = 1
        beats.start(at: first, beatsInBar: 4, countIn: false, sound: .click, seconds: 0.65)
        job = Task {
            try? await Task.sleep(for: .seconds(0.8 + Double(Self.clicks) * 0.65))
            beats.stop()
            if Task.isCancelled { return }
            // the beat player begins 20 ms after the second it is given
            let sent = (0..<Self.clicks).map { first + 0.02 + Double($0) * 0.65 }
            // the first four are for finding the beat
            if let d = tapDelay(clicks: Array(sent.dropFirst(4)), taps: taps) { add("Taps: \(ms(d.middle)) after each click was sent, up to \(ms(d.spread)) either way. Sound: \(route)") } else { add("Taps: too few to tell") }
            phase = .ready
        }
    }
    func tapped() { taps.append(CACurrentMediaTime()); tap() }

    func stop() { job?.cancel(); beats.stop(); box?.stop(); phase = .ready }

    private func add(_ s: String) { lines.append(s) }
    private func ms(_ s: Double) -> String { "\(Int((s * 1000).rounded())) ms" }
    private func say(_ r: ClockReport?) -> String {
        guard let r else { return "too short to tell" }
        return "speed \(String(format: "%.3f", r.pace)), usually \(Int(r.usual.rounded())) ms off, at most \(Int(r.most.rounded())) ms, \(count(r.jumps, "jump"))"
    }
    private var route: String { PhoneSound.output }
}

struct MusicTimingView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var recordings: Recordings
    @StateObject private var m = MusicTiming()
    @State private var song = ""

    var body: some View {
        let linked = store.songs.filter { !$0.recordingId.isEmpty }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("This checks how steady Apple Music's clock is and whether a song can play slower. It plays for about a minute. Louie doesn't listen or record.").font(.sub).foregroundStyle(Color.ink2)
                if linked.isEmpty { Text("First pick a recording for a song: open the song and tap Play with Apple Music.").font(.row) } else {
                    Picker("Song", selection: $song) { ForEach(linked, id: \.songId) { Text($0["title"]?.stringValue ?? "").tag($0.songId) } }
                        .frame(maxWidth: .infinity, minHeight: 50).modifier(Plate())
                    Button("Check the recording") { if let s = store.song(song) { m.check(s, recordings.box) } }.buttonStyle(FilledButton()).disabled(busy)
                }
                Button("Check my taps") { m.tapTest() }.buttonStyle(QuietButton()).disabled(busy)
                switch m.phase {
                case .ready: EmptyView()
                case .running(let what): HStack(spacing: 12) { ProgressView(); Text(what).font(.row) }.frame(minHeight: 50)
                case .trouble(let why): Text(why).foregroundStyle(Color.bad)
                case .tapping:
                    Text("Tap the button with every click.").font(.row)
                    // counted as the finger comes down, not as it lifts
                    Text("Tap").font(.sheetTitle).foregroundStyle(Color.onTeal).frame(maxWidth: .infinity, minHeight: 150).background(Color.teal, in: RoundedRectangle(cornerRadius: 24))
                        .modifier(TouchDown { m.tapped() }).accessibilityAddTraits(.isButton).accessibilityAction { m.tapped() }
                }
                if !m.lines.isEmpty {
                    VStack(alignment: .leading, spacing: 10) { ForEach(Array(m.lines.enumerated()), id: \.offset) { Text($0.element).font(.sub) } }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16).modifier(Plate()).accessibilityIdentifier("timing-results")
                    Button("Copy the results") { UIPasteboard.general.string = m.lines.joined(separator: "\n"); tap(.medium) }.buttonStyle(QuietButton())
                }
            }
            .foregroundStyle(Color.ink).padding(20)
        }
        .background(Grain()).navigationTitle("Apple Music timing").navigationBarTitleDisplayMode(.inline)
        .onAppear { if song.isEmpty { song = linked.first?.songId ?? "" } }
        .onDisappear { m.stop() }
    }
    private var busy: Bool { if case .running = m.phase { return true }; return m.phase == .tapping }
}

private struct TouchDown: ViewModifier {
    let act: () -> Void
    @State private var down = false
    func body(content: Content) -> some View {
        content.simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in if !down { down = true; act() } }.onEnded { _ in down = false })
    }
}
