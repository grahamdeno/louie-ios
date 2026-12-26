import SwiftUI
import AVFoundation
import LouieEngine

/// How far into the recording the song is.
struct RecordingTime: View {
    @ObservedObject var model: SongProgressModel
    let length: Double
    let waiting: Bool
    var body: some View {
        HStack(spacing: 10) {
            Text(clockText(Double(model.second)))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.mesh)
                    Capsule().fill(Color.tealText).frame(width: max(4, g.size.width * min(1, Double(model.second) / max(1, length))))
                }
            }
            .frame(height: 4)
            if waiting { ProgressView().controlSize(.mini) } else { Text(clockText(length)) }
        }
        .font(.louie(.semibold, 13, .footnote)).monospacedDigit().foregroundStyle(Color.ink2)
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(waiting ? "The recording is starting" : "\(clockText(Double(model.second))) of \(clockText(length))")
        .accessibilityAddTraits(.isStaticText) // it is read, never tapped
        .accessibilityIdentifier("recording-time")
    }
}

/// Plays Apple's 30 seconds of a recording, to hear before choosing.
@MainActor
private final class Sample: ObservableObject {
    @Published private(set) var on: String?
    private var player: AVPlayer?
    private var end: NSObjectProtocol?

    func toggle(_ t: Track) {
        let was = on
        stop()
        guard was != t.id, let url = t.sample, url.scheme == "https" else { return }
        try? PhoneSound.forPlaying()
        let item = AVPlayerItem(url: url)
        end = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
        let p = AVPlayer(playerItem: item)
        p.play()
        player = p
        on = t.id
    }
    func stop() {
        player?.pause()
        player = nil
        if let e = end { NotificationCenter.default.removeObserver(e) }
        end = nil
        on = nil
    }
}

/// A song's recording: pick it once, change it, or go back to Louie's own beat.
struct RecordingSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var recordings: Recordings
    @Environment(\.dismiss) private var dismiss
    let id: String
    /// The song has a recording to play with now.
    let linked: () -> Void
    @StateObject private var sample = Sample()
    @State private var found: [Track]?
    @State private var chosen: String?
    @State private var problem: MusicProblem?
    @State private var words = ""
    @State private var searching = false
    @State private var changing = false
    @State private var turn = 0
    @State private var losing: Losing?
    /// What would take the player's own corrections with it.
    private enum Losing: Identifiable { case off, other(Track); var id: String { if case .other(let t) = self { return t.id }; return "off" } }

    var body: some View {
        let song = store.song(id) ?? .null
        NavigationStack {
            Group { if song.recordingId.isEmpty || changing { pick(song) } else { about(song) } }
                .background(Color.base)
                .navigationTitle(song.recordingId.isEmpty || changing ? "Pick the recording" : "Recording").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(song.recordingId.isEmpty || changing ? "Cancel" : "Done") { dismiss() } } }
        }
        .onDisappear { sample.stop() }
        .alert("Your corrections will go", isPresented: Binding(get: { losing != nil }, set: { if !$0 { losing = nil } }), presenting: losing) { l in
            Button("Cancel", role: .cancel) {}
            Button(l.id == "off" ? "Take it off" : "Use this recording", role: .destructive) { if case .other(let t) = l { link(t) } else { takeOff() } }
        } message: { _ in Text("You lined this song up with its recording by hand. Those corrections only fit that recording.") }
    }
    private func corrected(_ song: Json) -> Bool { song["syncs"]?.arrayValue?.isEmpty == false }

    // MARK: Picking

    private func pick(_ song: Json) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let p = problem {
                    Text(p.title).font(.sheetTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Text(p.localizedDescription).font(.row).foregroundStyle(Color.ink2).accessibilityIdentifier("music-problem")
                    if p == .denied { SettingsButton() }
                    Button("Try again") { turn += 1 }.buttonStyle(QuietButton())
                } else if let list = found {
                    Text(list.isEmpty ? "Louie found nothing by that name in Apple Music. Try other words." : "Louie found these in Apple Music. The first is the closest to your song.").font(.sub).foregroundStyle(Color.ink2)
                    if !list.isEmpty {
                        VStack(spacing: 0) { ForEach(list) { t in row(t, last: t.id == list.last?.id) } }.modifier(Plate(corner: 18))
                    }
                    if searching || list.isEmpty {
                        TextField("Song and artist", text: $words).font(.row).submitLabel(.search).onSubmit { turn += 1 }
                            .padding(.horizontal, 14).frame(minHeight: 50).modifier(Plate()).accessibilityIdentifier("recording-search")
                    } else {
                        Button("Search for another") { searching = true }.font(.row).foregroundStyle(Color.tealText).frame(minHeight: 44)
                    }
                } else {
                    HStack(spacing: 12) { ProgressView(); Text("Looking in Apple Music").font(.row).foregroundStyle(Color.ink2) }.frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            if problem == nil, let t = found?.first(where: { $0.id == chosen }) {
                Button("Use this recording") { use(t) }.buttonStyle(FilledButton()).padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Color.base).accessibilityIdentifier("use-recording")
            }
        }
        .task(id: turn) { await look(song) }
    }

    private func row(_ t: Track, last: Bool) -> some View {
        HStack(spacing: 12) {
            Button { chosen = t.id; tap() } label: {
                HStack(spacing: 12) {
                    LetterTile(title: t.title, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.title).font(.row).foregroundStyle(Color.ink)
                        Text(t.artist).font(.sub).foregroundStyle(Color.ink2)
                        Text([t.album, t.seconds > 0 ? clockText(t.seconds) : ""].filter { !$0.isEmpty }.joined(separator: " \u{B7} ")).font(.sub).foregroundStyle(Color.ink2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: chosen == t.id ? "checkmark.circle.fill" : "circle").font(.system(size: 22, weight: .semibold)).foregroundStyle(chosen == t.id ? Color.tealText : Color.muted)
                }
                .multilineTextAlignment(.leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([t.title, t.artist, t.album, t.seconds > 0 ? clockText(t.seconds) : ""].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityAddTraits(chosen == t.id ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("track-\(t.id)")
            if t.sample != nil {
                Button { sample.toggle(t) } label: {
                    Image(systemName: sample.on == t.id ? "stop.fill" : "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.ink)
                        .frame(width: 44, height: 44).background(Color.mesh, in: Circle())
                }
                .buttonStyle(.plain).accessibilityLabel(sample.on == t.id ? "Stop" : ["Hear 30 seconds of \(t.title)", t.album].filter { !$0.isEmpty }.joined(separator: ", "))
            }
        }
        .padding(12)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Color.hairline).frame(height: 1) } }
    }

    private func look(_ song: Json) async {
        sample.stop()
        let title = song["title"]?.stringValue ?? "", artist = song["artist"]?.stringValue ?? ""
        let asked = words.trimmingCharacters(in: .whitespacesAndNewlines)
        (found, problem, chosen) = (nil, nil, nil)
        do {
            try await recordings.box.allowedOrAsk()
            let name = asked.isEmpty ? "\(title) \(artist)".trimmingCharacters(in: .whitespaces) : asked
            var list = try await recordings.box.search(String(name.prefix(120)))
            if asked.isEmpty { list = rankTracks(list, title: title, artist: artist, seconds: SongPace(song: song, settings: store.settings).length) }
            if Task.isCancelled { return }
            found = Array(list.filter { !$0.id.isEmpty && $0.id.allSatisfy { $0.isASCII && $0.isNumber } }.prefix(12))
            chosen = found?.first?.id
            words = name
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            problem = error as? MusicProblem ?? .failed
        }
    }

    private func use(_ t: Track) {
        if let s = store.song(id), corrected(s), s.recordingId != t.id { losing = .other(t) } else { link(t) }
    }
    private func takeOff() { store.editSong(id) { unlinkRecording(&$0) }; dismiss() }
    private func link(_ t: Track) {
        store.editSong(id) { linkRecording(&$0, t, settings: store.settings) }
        tap(.medium)
        linked()
        dismiss()
    }

    // MARK: The one it has

    private func about(_ song: Json) -> some View {
        let l = song["listen"]
        let fixes = song["syncs"]?.arrayValue?.count ?? 0
        let slow = practicedSlow(song, settings: store.settings)
        return List {
            Group {
                Section {
                    HStack(spacing: 12) {
                        LetterTile(title: song["title"]?.stringValue ?? "", size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l?["title"]?.stringValue ?? song["title"]?.stringValue ?? "").font(.row)
                            Text([l?["artist"]?.stringValue ?? song["artist"]?.stringValue ?? "", (l?["length"]?.numberValue).map(clockText) ?? ""].filter { !$0.isEmpty }.joined(separator: " \u{B7} ")).font(.sub).foregroundStyle(Color.ink2)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Toggle("Play with the recording", isOn: Binding(get: { !song.ownBeat }, set: { on in store.editSong(id) { $0["backing"] = on ? nil : .string("band") }; if on { linked() } }))
                        .frame(minHeight: 44).accessibilityIdentifier("with-recording")
                } footer: {
                    Text(slow ? "You practice this song slower than the recording, so it plays to Louie's own beat. Set Practice to full speed to hear the recording." : timed(song))
                }
                Section {
                    Button("Pick another recording") { changing = true }.frame(minHeight: 44)
                    if fixes > 0 { Button("Clear my \(count(fixes, "correction"))") { store.editSong(id) { $0["syncs"] = nil } }.frame(minHeight: 44) }
                    Button("Take the recording off this song", role: .destructive) { if corrected(song) { losing = .off } else { takeOff() } }.frame(minHeight: 44)
                }
            }
            .listRowBackground(Color.card)
        }
        .font(.louie(.medium, 16)).foregroundStyle(Color.ink)
        .scrollContentBackground(.hidden)
    }

    private func timed(_ song: Json) -> String {
        let fix = "If the page is off, slide it to the line you hear while the song plays. Louie remembers."
        return timesFit(song) && song["timed"]?["at"] != nil ? "Louie knows when each line is sung. \(fix)" : "Louie doesn't know when each line is sung, so the page moves at an even pace. \(fix)"
    }
}

private struct SettingsButton: View {
    @Environment(\.openURL) private var open
    var body: some View {
        Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { open(u) } }.buttonStyle(FilledButton())
    }
}

/// Says why the recording can't play. The song still plays to Louie's own beat.
struct MusicProblemSheet: View {
    @Environment(\.dismiss) private var dismiss
    let problem: MusicProblem
    let without: () -> Void
    let again: () -> Void
    let pick: () -> Void
    @State private var tall: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(problem.title).font(.sheetTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Text("\(problem.localizedDescription) Your song still works with Louie's own beat.").font(.row).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 6).accessibilityIdentifier("music-problem")
                Button("Play without the recording") { dismiss(); without() }.buttonStyle(FilledButton())
                switch problem {
                case .denied: SettingsButton()
                case .missing: Button("Pick another recording") { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: pick) }.buttonStyle(QuietButton())
                default: Button("Try again") { dismiss(); again() }.buttonStyle(QuietButton())
                }
            }
            .padding(20).padding(.top, 10)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.base)
        .presentationDetents([.height(tall)])
        .presentationDragIndicator(.visible)
    }
}
