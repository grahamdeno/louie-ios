import SwiftUI
import LouieEngine

struct ToolsSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    let move: () -> Void
    let edit: () -> Void
    let record: () -> Void
    let tune: () -> Void

    var body: some View {
        let song = store.song(id) ?? .null
        let length = SongPace(song: song, settings: store.settings).length
        let size = min(1.6, max(0.5, song["size"]?.numberValue ?? 0.5))
        let steps = song["transpose"]?.intValue ?? 0
        NavigationStack {
            List {
                Group {
                    Section("How it plays") {
                        row("Song length", "How long one play takes") {
                            MinusPlus(name: "Song length", value: clockText(length), less: { setLength(length - 5) }, more: { setLength(length + 5) })
                        }
                        if song["format"]?.stringValue != "tab" {
                            row("Key", "Move the chords") {
                                MinusPlus(name: "Key", value: SongSheet(song).key.isEmpty ? "\(steps)" : SongSheet(song).key, less: { setKey(steps - 1) }, more: { setKey(steps + 1) })
                            }
                            if bodyCapo(song["body"]?.stringValue ?? "") > 0 {
                                Toggle("Take off the chart's capo", isOn: flag("capoOff", song)).frame(minHeight: 44)
                            }
                            if let e = song["easier"]?.objectValue {
                                Toggle("Easier chords", isOn: Binding(get: { e["on"]?.boolValue == true }, set: { on in
                                    store.editSong(id) { s in var x = e; x["on"] = .bool(on); s["easier"] = .object(x) }
                                })).frame(minHeight: 44)
                            }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Beat").font(.row)
                            BeatPicker()
                        }
                        row("Text size", "Or pinch the song") {
                            MinusPlus(name: "Text size", value: "\(Int((size * 100).rounded()))%", less: { setSize(size - 0.1) }, more: { setSize(size + 0.1) })
                        }
                    }
                    Section("Song") {
                        if song["format"]?.stringValue != "tab" { Button("Move chords", action: move).frame(minHeight: 44) }
                        Button("Edit words, chords and tempo", action: edit).frame(minHeight: 44)
                        Button(song.recordingId.isEmpty ? "Play with Apple Music" : "Recording", action: record).frame(minHeight: 44)
                        Button("Tune up", action: tune).frame(minHeight: 44)
                    }
                }
                .listRowBackground(Color.card)
            }
            .font(.louie(.medium, 16)).foregroundStyle(Color.ink)
            .scrollContentBackground(.hidden).background(Color.base)
            .navigationTitle("Tools").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ name: String, _ about: String, @ViewBuilder _ control: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { words(name, about); Spacer(minLength: 6); control() }
            VStack(alignment: .leading) { words(name, about); control() }
        }
    }
    private func words(_ name: String, _ about: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(name).font(.row); Text(about).font(.sub).foregroundStyle(Color.ink2) }.accessibilityHidden(true)
    }
    private func flag(_ key: String, _ song: Json) -> Binding<Bool> {
        Binding(get: { song[key]?.boolValue == true }, set: { on in store.editSong(id) { $0[key] = on ? .bool(true) : nil } })
    }
    private func setLength(_ v: Double) { store.editSong(id) { $0["duration"] = .number(min(900, max(20, (v / 5).rounded() * 5))); $0["durationSet"] = .bool(true) } }
    private func setKey(_ v: Int) { store.editSong(id) { $0["transpose"] = .num(v > 6 ? v - 12 : v < -5 ? v + 12 : v) } }
    private func setSize(_ v: Double) { store.editSong(id) { $0["size"] = .number((min(1.6, max(0.5, v)) * 10).rounded() / 10) } }
}

/// Off, Bass drum or Metronome: the same choice for every song.
struct BeatPicker: View {
    @EnvironmentObject private var store: LibraryStore
    var body: some View {
        Picker("Beat", selection: Binding(get: { BeatSound(store.settings) }, set: { b in
            store.setting("metronome", .bool(b != .off))
            if b != .off { store.setting("metroSound", .string(b.rawValue)) }
        })) {
            Text("Off").tag(BeatSound.off)
            Text("Bass drum").tag(BeatSound.kick)
            Text("Metronome").tag(BeatSound.click)
        }
        .pickerStyle(.segmented)
    }
}

/// Practice a part of the song: which lines go around, how fast, and whether it builds up.
struct PracticeSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let id: String

    private struct Part: Identifiable { let id: Int; let name: String; let first: Int; let last: Int }

    var body: some View {
        let song = store.song(id) ?? .null
        let blocks = SongSheet(song).blocks
        let on = song["practice"]?["on"]?.boolValue ?? (song["status"]?.stringValue == "learning")
        let rate = min(1, max(0.5, song["practice"]?["rate"]?.numberValue ?? 1))
        let a = song["loop"]?["a"]?.intValue
        let b = song["loop"]?["b"]?.intValue
        let lines = blocks.indices.filter { isPlayedRow(blocks[$0]) }
        NavigationStack {
            List {
                Group {
                    Section {
                        Toggle("Practice this song", isOn: Binding(get: { on }, set: { practice("on", .bool($0)) })).frame(minHeight: 44)
                        MinusPlusRow(name: "Speed", value: "\(Int((rate * 100).rounded()))%", less: { setRate(rate - 0.1) }, more: { setRate(rate + 0.1) })
                    }
                    Section("Go around") {
                        ForEach(parts(blocks)) { p in
                            Button { loop(p.first, p.last, song) } label: {
                                HStack { Text(p.name); Spacer(); if a == p.first && b == p.last { Image(systemName: "checkmark").foregroundStyle(Color.tealText) } }.frame(minHeight: 44)
                            }
                            .accessibilityAddTraits(a == p.first && b == p.last ? .isSelected : [])
                        }
                        if let a = a, let b = b {
                            Picker("From", selection: Binding(get: { a }, set: { loop($0, max($0, b), song) })) { ForEach(lines.contains(a) ? lines : [a] + lines, id: \.self) { Text(short(blocks, $0)).tag($0) } }
                            Picker("To", selection: Binding(get: { b }, set: { loop(min(a, $0), $0, song) })) { ForEach(lines.contains(b) ? lines : [b] + lines, id: \.self) { Text(short(blocks, $0)).tag($0) } }
                            Toggle("Build up: start at 80% and add 5% each time", isOn: Binding(get: { song["loop"]?["build"]?.boolValue == true }, set: { v in
                                store.editSong(id) { s in var l = s["loop"]?.objectValue ?? [:]; l["build"] = .bool(v); s["loop"] = .object(l) }
                            }))
                            Button("Play the whole song", role: .destructive) { store.editSong(id) { $0["loop"] = nil } }.frame(minHeight: 44)
                        }
                    }
                }
                .listRowBackground(Color.card)
            }
            .font(.louie(.medium, 16)).foregroundStyle(Color.ink)
            .scrollContentBackground(.hidden).background(Color.base)
            .navigationTitle("Practice").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }

    private func short(_ blocks: [Block], _ i: Int) -> String {
        guard blocks.indices.contains(i) else { return "Line \(i + 1)" }
        let t = rowText(blocks[i]).split(separator: "\n").first.map(String.init) ?? ""
        return t.isEmpty ? "Line \(i + 1)" : String(t.prefix(32))
    }

    private func parts(_ blocks: [Block]) -> [Part] {
        let heads = blocks.indices.filter { if case .section = blocks[$0] { return true }; return false }
        return heads.enumerated().compactMap { k, h in
            let end = k + 1 < heads.count ? heads[k + 1] : blocks.count
            let played = (h..<end).filter { isPlayedRow(blocks[$0]) }
            guard let f = played.first, let l = played.last else { return nil }
            return Part(id: h, name: rowText(blocks[h]), first: f, last: l)
        }
    }

    private func practice(_ key: String, _ v: Json) {
        store.editSong(id) { s in var p = s["practice"]?.objectValue ?? [:]; p[key] = v; s["practice"] = .object(p) }
    }
    private func setRate(_ v: Double) { practice("rate", .number((min(1, max(0.5, v)) * 10).rounded() / 10)) }
    private func loop(_ a: Int, _ b: Int, _ song: Json) {
        store.editSong(id) { s in
            s["loop"] = .object(["a": .num(a), "b": .num(b), "build": .bool(song["loop"]?["build"]?.boolValue == true)])
            var p = s["practice"]?.objectValue ?? [:]
            p["on"] = .bool(true)
            s["practice"] = .object(p)
        }
    }
}

struct MinusPlusRow: View {
    let name: String
    let value: String
    let less: () -> Void
    let more: () -> Void
    var body: some View {
        HStack { Text(name).accessibilityHidden(true); Spacer(); MinusPlus(name: name, value: value, less: less, more: more) }
    }
}
