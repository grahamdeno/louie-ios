import SwiftUI
import LouieEngine

struct SongPage: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var recordings: Recordings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    let link: SongLink
    @StateObject private var stage = SongStage()
    @State private var now: String?
    @State private var opened = false
    @State private var starting: Task<Void, Never>?
    @State private var tools = false
    @State private var practice = false
    @State private var editing = false
    @State private var tuning = false
    @State private var moving: MovingFrom?
    @State private var picking = false
    /// The player chose to play without the recording this time.
    @State private var without = false
    private struct MovingFrom: Identifiable { let id: Int }
    @State private var head: UIHostingController<AnyView>?

    private var id: String { now ?? link.id }

    var body: some View {
        let song = store.song(id) ?? .null
        ZStack(alignment: .bottom) {
            SheetHost(stage: stage).ignoresSafeArea()
            if let n = stage.counting { counter(n) }
            if stage.quiet { SongProgress(model: stage.progress).transition(.opacity) } else {
                plate(song)
                    .padding(.horizontal, 12).padding(.bottom, 6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in stage.sheet.barHeight = h + 30 }
                    // the song fades out behind the bar instead of showing below it
                    .background(alignment: .bottom) {
                        LinearGradient(colors: [Color.base.opacity(0), Color.base, Color.base], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom).frame(height: 84).allowsHitTesting(false)
                    }
                    .transition(.opacity)
            }
            if let n = stage.sizing { sizeLabel(n) }
            if stage.finished { celebration(song).transition(.opacity).zIndex(1) }
        }
        .animation(.easeInOut(duration: 0.35), value: stage.quiet)
        .animation(.easeInOut(duration: 0.3), value: stage.playing)
        .animation(.easeInOut(duration: 0.3), value: stage.finished)
        // the song never runs under the clock
        .overlay(alignment: .top) {
            if !stage.finished { LinearGradient(colors: [Color.base, Color.base.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 22)
                .background(alignment: .top) { Color.base.ignoresSafeArea(edges: .top).frame(height: 0) }
                .opacity(stage.scrolled ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true) }
        }
        .background(Color.base)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .background(BackSwipe())
        .onAppear(perform: open)
        .onDisappear { starting?.cancel(); stage.close() }
        .onChange(of: Shown(song, type)) { _, _ in draw() }
        .onChange(of: song) { _, _ in setPace(); drawHead() }
        .onChange(of: store.settings) { _, _ in setPace() }
        .onChange(of: without) { _, _ in setPace() }
        .task(id: Recordings.timesKey(song) + (recordings.box.allowed ? "|yes" : "")) { await recordings.learnTimes(id, store) }
        .sheet(isPresented: $picking) { RecordingSheet(id: id, linked: { without = false; setPace() }) }
        .sheet(item: $stage.musicProblem) { p in
            MusicProblemSheet(problem: p, without: { without = true; setPace(); startSoon() }, again: { startSoon() }, pick: { picking = true })
        }
        .onChange(of: phase) { _, p in if p == .background { starting?.cancel(); stage.left() } }
        .alert("No sound right now", isPresented: $stage.refused) { Button("OK") {} } message: { Text(noSound) }
        .sheet(isPresented: $tools) { ToolsSheet(id: id, move: { stage.stop(); tools = false; moving = MovingFrom(id: 0) }, edit: { stage.stop(); tools = false; editing = true }, record: { stage.stop(); tools = false; picking = true }, tune: { stage.stop(); tools = false; tuning = true }) }
        .sheet(isPresented: $practice) { PracticeSheet(id: id) }
        .sheet(isPresented: $editing) { EditSongView(id: id) }
        .fullScreenCover(item: $moving) { MoveChordsView(id: id, start: $0.id) }
        .fullScreenCover(isPresented: $tuning) { TunerView(tuning: song["tuning"]?.stringValue ?? "standard", play: (song["title"]?.stringValue ?? "Untitled", { tuning = false; startSoon() })) }
    }

    /// What decides how the sheet is drawn. Anything else about a song can change without drawing it again.
    private struct Shown: Equatable {
        let parts: [Json?]
        let type: DynamicTypeSize
        init(_ s: Json, _ t: DynamicTypeSize) { parts = [s["id"], s["body"], s["format"], s["key"], s["transpose"], s["capoOff"], s["easier"], s["size"], s["beats"]]; type = t }
    }

    private func open() {
        let first = !opened
        opened = true
        draw()
        // from the Songbook's Play: let the page arrive, then begin
        if link.play && first { startSoon() }
        store.editSong(id) { $0["opened"] = .number(Clock.phone.now) }
        #if DEBUG
        if Demo.flag("-play") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { stage.play() } }
        if Demo.flag("-tools") { tools = true }
        if Demo.flag("-move") { moving = MovingFrom(id: 0) }
        if Demo.flag("-recording") { picking = true }
        if Demo.flag("-finished") { stage.finished = true }
        if Demo.flag("-practice") { practice = true }
        #endif
    }

    /// Plays once the page has arrived, unless the player has left it or opened something over it.
    private func startSoon() {
        starting?.cancel()
        starting = Task {
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled, !tools, !practice, !editing, !tuning, !picking, moving == nil, store.song(id) != nil { stage.play() }
        }
    }

    private func draw() {
        guard let song = store.song(id) else { return }
        // only the song's id: holding the page itself here would keep it in memory for good
        stage.onPlayed = { [store, name = id] in store.played(name) }
        stage.onSize = { [store, name = id] v in store.editSong(name) { $0["size"] = .number(v) } }
        stage.onMarks = { [store, name = id] m in store.editSong(name) { $0["syncs"] = m.isEmpty ? nil : .array(m.map { .array($0.map { .number($0) }) }) } }
        stage.covered = { [tools = $tools, practice = $practice, picking = $picking, editing = $editing, tuning = $tuning, moving = $moving, weak stage] in
            tools.wrappedValue || practice.wrappedValue || picking.wrappedValue || editing.wrappedValue || tuning.wrappedValue || moving.wrappedValue != nil || stage?.musicProblem != nil
        }
        stage.onHold = { [moving = $moving] n in moving.wrappedValue = MovingFrom(id: n) }
        stage.show(SongSheet(song), size: min(1.6, max(0.5, song["size"]?.numberValue ?? 0.5)), beatsInBar: SongPace(song: song, settings: store.settings).beats)
        drawHead()
        setPace()
    }

    private func drawHead() {
        guard let song = store.song(id) else { return }
        let view = AnyView(SongHead(song: song, back: { [dismiss] in dismiss() }, record: { [picking = $picking, stage] in stage.stop(); picking.wrappedValue = true }).environmentObject(store))
        if let h = head { h.rootView = view } else {
            let h = UIHostingController(rootView: view)
            h.safeAreaRegions = []
            h.sizingOptions = .intrinsicContentSize
            head = h
            stage.sheet.set(head: h.view)
        }
        stage.sheet.headChanged()
    }

    private func setPace() {
        guard let song = store.song(id) else { return }
        let s = store.settings
        if playsRecording(song) {
            let pace = recordingPace(song, settings: s)
            let blocks = SongSheet(song).blocks
            stage.set(pace: pace, countIn: false, beat: .off, volume: 0, dropOut: false)
            stage.set(recording: .init(box: recordings.box, id: song.recordingId), chordTimes: chordTimes(chordsOnSheet(blocks), blocks, pace.recording?.timed ?? []))
            return
        }
        stage.set(recording: nil, chordTimes: [])
        stage.set(pace: SongPace(song: song, settings: s), countIn: s["countIn"]?.boolValue ?? true, beat: BeatSound(s),
                  volume: s["metroVol"]?.numberValue ?? 0.8, dropOut: s["metroDrop"]?.boolValue == true)
    }

    /// The recording plays unless the player chose Louie's beat, or practices the song slower than the recording.
    private func playsRecording(_ song: Json) -> Bool {
        !song.recordingId.isEmpty && !song.ownBeat && !without && !practicedSlow(song, settings: store.settings)
    }

    private func counter(_ n: Int) -> some View {
        GeometryReader { g in
            Text("\(n)").font(.custom(Face.title.rawValue, fixedSize: 84)).foregroundStyle(Color.tealText)
                .frame(maxWidth: .infinity).position(x: g.size.width / 2, y: g.size.height * readAt - 90)
        }
        .ignoresSafeArea().allowsHitTesting(false)
        .accessibilityLabel("Count in, \(n)")
    }

    private var setSongs: [String] { link.set.flatMap(store.set)?["songIds"]?.arrayValue?.compactMap { $0.stringValue }.filter { store.song($0) != nil } ?? [] }

    private func sizeLabel(_ n: Int) -> some View {
        Text("\(n)%").font(.louie(.title, 30, .title)).monospacedDigit().foregroundStyle(Color.ink)
            .padding(.horizontal, 24).padding(.vertical, 14).modifier(Glass())
            .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
    }

    /// The next song of the set, or else the song being learned that has waited longest.
    private var nextSong: String? {
        if link.set != nil { return setSongs.firstIndex(of: id).flatMap { $0 + 1 < setSongs.count ? setSongs[$0 + 1] : nil } }
        return store.songs.filter { $0["status"]?.stringValue == "learning" && $0.songId != id }.min { lastPlayed($0) < lastPlayed($1) }?.songId
    }

    private func celebration(_ song: Json) -> some View {
        let next = nextSong
        return Celebration(title: song["title"]?.stringValue ?? "", times: playCount(song), next: next.flatMap(store.song)?["title"]?.stringValue,
                           playNext: { stage.hush(); if let n = next { without = false; stage.finished = false; now = n; stage.sheet.setContentOffset(.zero, animated: false); draw(); store.editSong(n) { $0["opened"] = .number(Clock.phone.now) }; startSoon() } },
                           again: { stage.hush(); stage.finished = false; stage.sheet.setContentOffset(.zero, animated: false); stage.play() },
                           done: { stage.hush(); stage.finished = false; stage.sheet.setContentOffset(.zero, animated: false) })
    }

    /// The bar at the bottom: the length, Play, Loop and Tools.
    private func plate(_ song: Json) -> some View {
        let p = SongPace(song: song, settings: store.settings)
        let recording = playsRecording(song)
        return VStack(spacing: 0) {
            if recording { RecordingTime(model: stage.progress, length: recordingPace(song, settings: store.settings).recording?.length ?? p.length, waiting: stage.waiting) }
            controls(song, p, recording)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 6).padding(.horizontal, 6)
        .modifier(Glass(corner: 28))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func controls(_ song: Json, _ p: SongPace, _ recording: Bool) -> some View {
        HStack(spacing: 0) {
            if recording {
                Button { stage.stop(); picking = true } label: { knob("music.note", "Recording", on: true) }
                    .accessibilityLabel("Recording, from Apple Music").accessibilityHint("Change it, or play to Louie's own beat").accessibilityIdentifier("recording")
            } else {
                Button { tools = true } label: { knob("gauge.with.dots.needle.67percent", clockText(p.length)) }
                    .accessibilityLabel("Song length").accessibilityValue(clockText(p.length))
            }
            Button { starting?.cancel(); stage.toggle(); tap(.medium) } label: {
                Image(systemName: stage.playing ? "pause.fill" : "play.fill").font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Color.onTeal).offset(x: stage.playing ? 0 : 2)
                    .frame(width: 66, height: 66).background(Color.teal, in: Circle())
                    .overlay(Circle().strokeBorder(Color.tealText, lineWidth: 2))
                    .shadow(color: Color.teal.opacity(stage.playing ? 0.6 : 0.3), radius: stage.playing ? 12 : 6)
            }
            .accessibilityLabel(stage.playing ? "Pause" : "Play").accessibilityIdentifier("play")
            HStack(spacing: 0) {
                Button { practice = true } label: { knob("repeat", p.loop != nil ? (stage.pass > 0 ? "Loop \(stage.pass + 1)" : "Loop on") : "Loop", on: p.loop != nil) }
                    .accessibilityLabel(p.loop == nil ? "Loop" : stage.pass > 0 ? "Loop, time \(stage.pass + 1)" : "Loop, on")
                Button { tools = true } label: { knob("slider.horizontal.3", "Tools") }.accessibilityIdentifier("tools")
            }
        }
    }

    private func knob(_ icon: String, _ name: String, on: Bool = false) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(on ? Color.tealText : Color.ink)
            Text(name).font(.louie(.semibold, 13, .footnote)).foregroundStyle(on ? Color.tealText : Color.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
    }
}

/// The song's name, its buttons and its chords, at the top of the page.
private struct SongHead: View {
    @EnvironmentObject private var store: LibraryStore
    let song: Json
    let back: () -> Void
    let record: () -> Void

    private var topInset: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.safeAreaInsets.top ?? 47
    }

    var body: some View {
        let title = song["title"]?.stringValue ?? "Untitled"
        let sheet = SongSheet(song)
        let status = song["status"]?.stringValue ?? ""
        let fav = song["favorite"]?.boolValue == true
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RoundIcon(name: "chevron.left", label: "Back", action: back).accessibilityIdentifier("back")
                LetterTile(title: title, size: 52, round: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.louie(.title, 24, .title)).foregroundStyle(Color.ink).lineLimit(3).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    if let a = song["artist"]?.stringValue, !a.isEmpty { Text(a).font(.sub).foregroundStyle(Color.ink2).lineLimit(4) }
                }
                Spacer(minLength: 0)
                RoundIcon(name: fav ? "heart.fill" : "heart", label: fav ? "Remove from favorites" : "Add to favorites") {
                    store.editSong(song.songId) { $0["favorite"] = .bool(!fav) }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        store.editSong(song.songId) { s in
                            let next = ["": "learning", "learning": "solid", "solid": "got"][status]
                            s["status"] = next.map { .string($0) }
                            if next == "got" && s["gotAt"] == nil { s["gotAt"] = .string(isoNow()) }
                        }
                    } label: { chip(statusNames[status] ?? "Mark as learning", dashed: status.isEmpty) }
                    if song.recordingId.isEmpty || song.ownBeat {
                        Button(action: record) { chip("Play with Apple Music", dashed: true, icon: "music.note") }.accessibilityIdentifier("play-with-apple-music")
                    }
                    if !sheet.key.isEmpty { chip("Key \(sheet.key)", dashed: false) }
                    if sheet.capo > 0 { chip("Capo \(sheet.capo)", dashed: false) }
                    if let t = song["tuning"]?.stringValue, t != "standard", let info = tunings[t] { chip(info.name, dashed: false) }
                }
            }
            .buttonStyle(.plain)
            let names = sheet.chords
            if !names.isEmpty {
                Text("CHORDS \u{B7} \(names.count)").font(.label).kerning(1).foregroundStyle(Color.muted).accessibilityLabel("\(names.count) chords")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(names, id: \.self) { ChordCard(name: $0) } }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
        .padding(.horizontal, 20).padding(.top, topInset + 8).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        // each song has its own light, the color of its tile in the Songbook
        .background(alignment: .top) {
            LinearGradient(colors: [tileColor(title).opacity(0.6), tileColor(title).opacity(0)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -500).accessibilityHidden(true)
        }
    }

    private func chip(_ t: String, dashed: Bool, icon: String? = nil) -> some View {
        HStack(spacing: 6) { if let icon { Image(systemName: icon) }; Text(t) }.font(.louie(.semibold, 14, .subheadline)).foregroundStyle(dashed ? Color.ink2 : Color.ink)
            .padding(.horizontal, 15).frame(minHeight: 44)
            .background(Color.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.hairline, style: StrokeStyle(lineWidth: 1.5, dash: dashed ? [5, 4] : [])))
    }
}

/// Hiding the navigation bar turns off the swipe from the left edge; this turns it back on.
private struct BackSwipe: UIViewControllerRepresentable {
    final class Host: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
            navigationController?.interactivePopGestureRecognizer?.delegate = self
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { (navigationController?.viewControllers.count ?? 0) > 1 }
    }
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ c: Host, context: Context) {}
}

/// How far through the song it is, while the controls are out of the way.
private struct SongProgress: View {
    @ObservedObject var model: SongProgressModel
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.mesh)
                Capsule().fill(Color.tealText).frame(width: max(4, g.size.width * min(1, max(0, model.share))))
            }
        }
        .frame(height: 4).padding(.horizontal, 24).padding(.bottom, 10)
        .background(alignment: .bottom) {
            LinearGradient(colors: [Color.base.opacity(0), Color.base, Color.base], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom).frame(height: 56)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
