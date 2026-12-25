import SwiftUI
import LouieEngine

/// Get the song: what Louie is doing, then the song to look over before it is added.
struct GetSongView: View {
    @EnvironmentObject private var store: LibraryStore
    @ObservedObject var finder: SongFinder
    @Environment(\.dismiss) private var dismiss
    var added: (String) -> Void
    @State private var pasting = false
    @State private var pasted = ""

    var body: some View {
        NavigationStack {
            Group {
                switch finder.phase {
                case .idle: Color.base
                case .needsKey: KeyForm(finder: finder, saved: { if finder.phase == .needsKey { finder.go(chords: true) } }, wordsOnly: finder.source == nil ? nil : { finder.go(chords: false) })
                case .working: working
                case .failed(let why): failed(why)
                case .review: review
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.base)
            .navigationTitle("Get the song").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { close() } label: { Image(systemName: "chevron.down") }.accessibilityLabel(keeps ? "Close. Louie keeps the song for you" : "Close")
                }
            }
            .sheet(isPresented: $pasting) { pasteSheet }
        }
    }

    /// Closing the page never throws away what was found.
    private var keeps: Bool { finder.phase == .working || finder.phase == .review }
    private func close() { if !keeps { finder.clear() }; dismiss() }

    private func heading(_ title: String, _ artist: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.louie(.title, 30, .title)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("found-title")
            if !artist.isEmpty { Text(artist).font(.row).foregroundStyle(Color.ink2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Looking

    private var working: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                heading(finder.title, finder.artist)
                VStack(alignment: .leading, spacing: 0) {
                    step("Reading the chord sites", finder.chords, last: false)
                    step("Finding the words", finder.words, last: false)
                    step("Putting each chord over its word", finder.placing, last: true)
                }
                .padding(.horizontal, 16).modifier(Plate(corner: 18))
                Text("This takes about a minute. You can close this page and use the rest of Louie. Stay in the app until it's done.").font(.sub).foregroundStyle(Color.ink2)
                Text(finder.withChords ? sentWithKey(finder) : "Only the song's name is sent, to \(finder.source?.name ?? "the lyric library").").font(.sub).foregroundStyle(Color.muted)
                Button("Stop looking") { finder.stop(); if finder.phase == .idle { dismiss() } }.buttonStyle(QuietButton())
            }
            .padding(20)
        }
    }

    private func step(_ name: String, _ s: SongFinder.Step, last: Bool) -> some View {
        HStack(spacing: 14) {
            Group {
                switch s {
                case .working: ProgressView()
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.tealText)
                case .none: Image(systemName: "minus.circle").foregroundStyle(Color.muted)
                case .waiting: Image(systemName: "circle").foregroundStyle(Color.muted)
                }
            }
            .font(.system(size: 20, weight: .semibold)).frame(width: 26)
            Text(name).font(.row).foregroundStyle(s == .waiting || s == .none ? Color.ink2 : Color.ink)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 58)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Color.hairline).frame(height: 1) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(s == .working ? "working" : s == .done ? "done" : s == .none ? (finder.withChords || name == "Finding the words" ? "nothing found" : "not asked for") : "waiting")")
    }

    private func failed(_ why: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading(finder.query, "")
                Text(why).font(.row).foregroundStyle(Color.ink).accessibilityIdentifier("lookup-problem")
                Button("Try again") { finder.again() }.buttonStyle(FilledButton())
                Button("Paste the words") { pasted = ""; pasting = true }.buttonStyle(QuietButton())
                keyLink
            }
            .padding(20)
        }
    }

    private var keyLink: some View {
        NavigationLink(finder.hasKey ? "Change the key" : "Add a key to get the chords") {
            KeyForm(finder: finder, saved: { finder.again() }, pushed: true).navigationTitle("Anthropic key").navigationBarTitleDisplayMode(.inline)
        }
        .buttonStyle(QuietButton())
    }

    // MARK: Looking it over

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading(finder.title, finder.artist)
                if let c = finder.chart {
                    Flow(across: 8, down: 8) { ForEach(facts(c), id: \.self) { chip($0) } }
                    Picker("How hard", selection: Binding(get: { finder.level }, set: { store.setting("chartLevel", .string($0.rawValue)); finder.change($0) })) {
                        ForEach(ChartLevel.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("Another level looks the chords up again, which costs the same again.").font(.sub).foregroundStyle(Color.ink2)
                    chordLine(c)
                }
                if let n = finder.note { Text(n).font(.sub).foregroundStyle(Color.ink2).accessibilityIdentifier("lookup-note") }
                if (finder.trouble || finder.chart == nil) && finder.hasKey && finder.placing != .working {
                    Button(finder.trouble ? "Try again" : "Look for the chords") { finder.again() }.buttonStyle(QuietButton())
                }
                if finder.chart == nil || !finder.hasKey { keyLink }
                if finder.placing == .working {
                    HStack(spacing: 10) { ProgressView(); Text("Putting each chord over its word").font(.sub).foregroundStyle(Color.ink2) }
                }
                if finder.versions.count > 1, let v = finder.version { recordings(v) }
                SheetPreview(body: finder.sheet).padding(16).frame(maxWidth: .infinity, alignment: .leading).modifier(Plate(corner: 18))
                from
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) { dock }
    }

    private func facts(_ c: SongChart) -> [String] {
        var out: [String] = []
        if !c.key.isEmpty { out.append("Key \(c.key)") }
        out.append(c.capo > 0 ? "Capo \(c.capo)" : "No capo")
        if !c.tuning.isEmpty && c.tuning != "standard" { out.append(tunings[c.tuning]?.name ?? "") }
        if c.bpm > 0 { out.append("\(Int(c.bpm.rounded())) BPM") }
        switch c.confidence { case "high": out.append("Chord sites agree"); case "medium": out.append("They mostly agree"); case "low": out.append("Rough guess"); default: break }
        return out
    }

    private func chip(_ t: String) -> some View {
        Text(t).font(.label).foregroundStyle(Color.ink).padding(.horizontal, 12).frame(minHeight: 32).overlay(Capsule().strokeBorder(Color.hairline))
    }

    private func chordLine(_ c: SongChart) -> some View {
        let mine = Set(store.songs.flatMap { chordsUsed($0["body"]?.stringValue ?? "") })
        let used = chordsUsed(c.body), new = used.filter { !mine.contains($0) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(used.joined(separator: "  ")).font(.louie(.mono, 17)).foregroundStyle(Color.tealText)
            Text(new.isEmpty ? "All of these are in your songs already." : "New to you: \(new.joined(separator: ", "))").font(.sub).foregroundStyle(Color.ink2)
        }
        .accessibilityElement(children: .combine)
    }

    private func name(_ v: LyricsVersion) -> String {
        if v.id == SongFinder.own { return "Your own words" }
        return (v.album.isEmpty ? v.track : v.album) + (v.seconds > 0 ? ", \(clockText(v.seconds))" : "")
    }

    private func recordings(_ now: LyricsVersion) -> some View {
        Menu {
            Picker("Words from", selection: Binding(get: { now.id }, set: { finder.pick($0) })) { ForEach(finder.versions) { Text(name($0)).tag($0.id) } }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(finder.chart == nil ? "Words from this recording" : "Words from this recording. Another costs a little more").font(.sub).foregroundStyle(Color.ink2).multilineTextAlignment(.leading)
                    Text(name(now)).font(.row).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").foregroundStyle(Color.tealText)
            }
            .padding(14).frame(minHeight: 60).modifier(Plate()).contentShape(Rectangle())
        }
        .accessibilityLabel("Words from \(name(now))").accessibilityHint("Choose another recording").accessibilityIdentifier("recordings")
    }

    @ViewBuilder private var from: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let v = finder.version, v.id != SongFinder.own, let s = finder.source { Link("Words from \(s.name)", destination: s.page).frame(minHeight: 44) }
            ForEach(finder.chart?.sources ?? []) { s in Link(s.title, destination: s.url).lineLimit(2).multilineTextAlignment(.leading).frame(minHeight: 44) }
        }
        .font(.sub)
    }

    private var dock: some View {
        VStack(spacing: 4) {
            Button("Add to my songs") {
                let id = UUID().uuidString.lowercased()
                store.add(finder.song(id: id, settings: store.settings))
                finder.clear()
                dismiss()
                added(id)
            }
            .buttonStyle(FilledButton())
            HStack {
                Button { finder.clear(); dismiss() } label: { Text("Not this one").frame(minHeight: 44).contentShape(Rectangle()) }
                Spacer()
                Button { pasted = finder.version.map { $0.words } ?? ""; pasting = true } label: { Text(finder.version == nil ? "Paste the words" : "Use my own words").frame(minHeight: 44).contentShape(Rectangle()) }
            }
            .font(.louie(.semibold, 15, .subheadline))
        }
        .padding(.horizontal, 20).padding(.top, 12).background(Color.base.shadow(.drop(color: .black.opacity(0.12), radius: 8, y: -2)))
    }

    private var pasteSheet: some View {
        NavigationStack {
            Form {
                Section {
                    PasteButton(payloadType: String.self) { t in Task { @MainActor in pasted = t.first ?? "" } }.frame(minHeight: 44)
                    TextEditor(text: $pasted).font(.louie(.text, 16)).frame(minHeight: 260).accessibilityLabel("Words").accessibilityIdentifier("own-words")
                } header: { Text("The words") } footer: { Text("Leave a blank line between verses. A name such as [Chorus] on its own line helps Louie more." + (finder.chart == nil ? "" : " Putting the chords over them costs a little more on your key.")) }
            }
            .scrollContentBackground(.hidden).background(Color.base)
            .navigationTitle(finder.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { pasting = false } }
                ToolbarItem(placement: .confirmationAction) { Button("Use these") { pasting = false; finder.use(own: pasted) }.disabled(lyricStanzas(pasted).isEmpty) }
            }
        }
    }
}

// MARK: The sheet to look over

/// A sheet to read, not to play: each chord over its word, wrapped to the page.
struct SheetPreview: View {
    let lines: [ModelLine]
    init(body: String) { lines = chordModel(body) }

    struct Piece: Equatable { var chord: String; var word: String }

    /// The words of a line, each with the chords that start on it.
    static func pieces(_ text: String, _ chords: [ChordSpot]) -> [Piece] {
        var starts: [(at: Int, end: Int, word: String)] = []
        var word: [UInt16] = [], at = 0
        for (i, u) in text.utf16.enumerated() {
            if u == 32 || u == 9 || u == 0xA0 { if !word.isEmpty { starts.append((at, i, String(decoding: word, as: UTF16.self))); word = [] } } else { if word.isEmpty { at = i }; word.append(u) }
        }
        if !word.isEmpty { starts.append((at, at + word.count, String(decoding: word, as: UTF16.self))) }
        var out: [Piece] = []
        var left = chords[...]
        while let c = left.first, c.pos < starts.first?.at ?? .max { out.append(Piece(chord: c.chord, word: "")); left.removeFirst() }
        for (i, w) in starts.enumerated() {
            let until = i + 1 < starts.count ? starts[i + 1].at : w.end + 1
            var over: [String] = []
            while let c = left.first, c.pos < until { over.append(c.chord); left.removeFirst() }
            out.append(Piece(chord: over.joined(separator: " "), word: w.word))
        }
        return out + left.map { Piece(chord: $0.chord, word: "") }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                switch l {
                case .blank: EmptyView()
                case .section(_, let t): Text(t.uppercased()).font(.label).kerning(1.1).foregroundStyle(Color.muted).padding(.top, 10).accessibilityAddTraits(.isHeader)
                case .tab(_, let t): Text(t).font(.louie(.mono, 11, .caption))
                case .chords(_, let t): Text(t.split(separator: " ").joined(separator: "  ")).font(.louie(.mono, 15)).foregroundStyle(Color.tealText).accessibilityLabel("Chords: \(t)")
                case .lyric(_, _, _, let t, let c): line(t, c)
                }
            }
        }
        .accessibilityIdentifier("preview")
    }

    private func line(_ t: String, _ c: [ChordSpot]) -> some View {
        Flow(across: 5, down: 6) {
            ForEach(Array(Self.pieces(t, c).enumerated()), id: \.offset) { _, p in
                VStack(alignment: .leading, spacing: 0) {
                    if !c.isEmpty { Text(p.chord.isEmpty ? " " : p.chord).font(.louie(.mono, 14, .subheadline)).foregroundStyle(Color.tealText) }
                    Text(p.word.isEmpty ? " " : p.word).font(.louie(.semibold, 17)).foregroundStyle(Color.ink)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t.trimmingCharacters(in: .whitespaces) + (c.isEmpty ? "" : ". Chords: \(c.map { $0.chord }.joined(separator: ", "))"))
    }
}

// MARK: The key

/// What Get the song sends, and what it costs.
@MainActor
func sentWithKey(_ finder: SongFinder) -> String {
    "The song's name and words go to Anthropic with your key. So do the chords you play, are learning and are working on, when the level is My level. Anthropic charges your account, roughly 10 to 30 cents a song." + (finder.source.map { " The song's name and artist also go to \($0.name)." } ?? "")
}

/// Where the player's Anthropic key goes in.
struct KeyForm: View {
    @ObservedObject var finder: SongFinder
    var saved: () -> Void = {}
    var wordsOnly: (() -> Void)?
    /// True when it was opened from another page, which it goes back to.
    var pushed = false
    @Environment(\.dismiss) private var dismiss
    @State private var task: Task<Void, Never>?
    @State private var key = ""
    @State private var checking = false
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Louie finds chords with your key").font(.sheetTitle).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    Text("Chords are found by Claude, which reads chord sites for you. It runs on your own Anthropic account.").font(.sub).foregroundStyle(Color.ink2)
                }
                .padding(.vertical, 6)
            }
            Section {
                PasteButton(payloadType: String.self) { t in Task { @MainActor in key = t.first ?? ""; problem = nil } }.frame(minHeight: 44)
                SecureField("sk-ant-", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.password).accessibilityLabel("Anthropic key").accessibilityIdentifier("key").frame(minHeight: 44)
                Button { check() } label: { HStack { Text(checking ? "Checking the key" : "Check and save"); if checking { Spacer(); ProgressView() } }.frame(minHeight: 44) }
                    .disabled(checking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let p = problem { Text(p).font(.sub).foregroundStyle(Color.bad).accessibilityIdentifier("key-problem") }
            } header: { Text("Anthropic key") } footer: { Text("The key stays in this phone's keychain. It is sent only to Anthropic, and it is never in a backup.\n\n\(sentWithKey(finder))") }
            Section {
                Link("Get a key from Anthropic", destination: URL(string: "https://platform.claude.com/settings/keys")!).frame(minHeight: 44)
                if let w = wordsOnly { Button("Get only the words, without a key", action: w).frame(minHeight: 44) }
                if finder.hasKey { Button("Remove the key from this phone", role: .destructive) { finder.forgetKey(); key = "" }.frame(minHeight: 44) }
            }
        }
        .scrollContentBackground(.hidden).background(Color.base)
        .onDisappear { task?.cancel() }
    }

    private func check() {
        checking = true
        problem = nil
        let typed = key
        task = Task {
            let wrong = await finder.useKey(in: typed)
            checking = false
            if Task.isCancelled { return }
            problem = wrong
            if wrong == nil { key = ""; if pushed { dismiss() }; saved() }
        }
    }
}
