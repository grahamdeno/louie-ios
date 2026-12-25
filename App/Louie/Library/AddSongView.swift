import SwiftUI
import LouieEngine

/// Paste a song: words with chords over them, or a tab.
struct AddSongView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    var start = ""
    var done: (String) -> Void = { _ in }
    @State private var title = ""
    @State private var artist = ""
    @State private var words = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PasteButton(payloadType: String.self) { t in Task { @MainActor in take(t.first ?? "") } }.frame(minHeight: 44)
                    SongTextEditor(text: $words)
                } header: { Text("Words and chords") } footer: {
                    Text("Put chord names on the line above the words, or in square brackets: [G]like this.")
                }
                Section("Song") {
                    TextField("Title", text: $title)
                    TextField("Artist", text: $artist)
                }
            }
            .scrollContentBackground(.hidden).background(Color.base)
            .navigationTitle("Add a song").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: add).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
            .onAppear { if title.isEmpty { title = start } }
        }
    }

    private func take(_ text: String) {
        let p = detectPaste(String(text.prefix(200_000)))
        words = p.body
        if !p.title.isEmpty { title = p.title }
        if !p.artist.isEmpty { artist = p.artist }
    }

    private func add() {
        let id = UUID().uuidString.lowercased()
        store.add(newSong(id: id, title: title, artist: artist, body: words, settings: store.settings, created: isoNow()))
        dismiss()
        done(id)
    }
}

struct SongTextEditor: View {
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text).font(.custom(Face.mono.rawValue, size: 13, relativeTo: .footnote)).frame(minHeight: 220)
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .accessibilityLabel("Words and chords").accessibilityIdentifier("song-text")
    }
}

/// Change a song's name, words, tempo and beats.
struct EditSongView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var title = ""
    @State private var artist = ""
    @State private var words = ""
    @State private var bpm = ""
    @State private var beats = 4
    @State private var taps: [Double] = []
    @State private var ready = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Song") {
                    TextField("Title", text: $title)
                    TextField("Artist", text: $artist)
                }
                Section("Tempo") {
                    HStack {
                        TextField("Beats a minute", text: $bpm).keyboardType(.numberPad)
                        Button("Tap the beat") {
                            taps.append(ProcessInfo.processInfo.systemUptime * 1000)
                            let t = tapTempo(taps)
                            if t > 0 { bpm = String(t) }
                        }
                        .buttonStyle(.borderless).frame(minHeight: 44)
                    }
                    Picker("Beats in a bar", selection: $beats) { ForEach([2, 3, 4, 5, 6, 7] + (beats > 7 || beats < 2 ? [beats] : []), id: \.self) { Text("\($0)") } }
                }
                Section("Words and chords") { SongTextEditor(text: $words) }
            }
            .scrollContentBackground(.hidden).background(Color.base)
            .navigationTitle("Edit song").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
            .onAppear(perform: fill)
        }
    }

    private func fill() {
        guard !ready, let s = store.song(id) else { return }
        ready = true
        title = s["title"]?.stringValue ?? ""
        artist = s["artist"]?.stringValue ?? ""
        words = s["body"]?.stringValue ?? ""
        bpm = s["bpm"]?.numberValue.map { String(Int($0)) } ?? ""
        beats = SongPace(song: s, settings: store.settings).beats
    }

    private func save() {
        store.editSong(id) { s in
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            s["title"] = .string(t.isEmpty ? "Untitled" : t)
            s["artist"] = .string(artist.trimmingCharacters(in: .whitespacesAndNewlines))
            if s["body"] != .string(words) {
                s["body"] = .string(words)
                s["loop"] = nil // its line numbers belonged to the old words
                // the player's own words are never lined up again by the lyrics lookup
                if s["spots"] != nil || s["ai"] == .string("chart") { s["spots"] = .string("mine") }
                (s["wordsMissing"], s["wordsTried"]) = (nil, nil) // nor filled in over them
            }
            if let b = Double(bpm), b > 0 { s["bpm"] = .number(min(260, max(30, b.rounded()))) } else { s["bpm"] = nil }
            if beats != 4 || s["beats"] != nil { s["beats"] = .num(beats) }
        }
        dismiss()
    }
}
