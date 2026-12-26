import SwiftUI
import LouieEngine

struct MeView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var finder: SongFinder
    @State private var importing = false
    @State private var backup: SharedFile?
    @State private var goingBack: SavedCopy?
    @State private var versionTaps = 0
    @AppStorage("louie.testTools") private var testTools = false

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Me").font(.bigTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if !store.songs.isEmpty { Section { WeekCard(songs: store.songs) }.listRowBackground(Color.card) }
                Group {
                    Section("Your library") {
                        LabeledContent("Songs", value: "\(store.songs.count)")
                        LabeledContent("Sets", value: "\(store.sets.count)")
                        Button("Import a backup") { importing = true }
                        Button("Save a backup") {
                            do { backup = SharedFile(url: try store.backupFile()); store.setting("lastBackup", .string(isoNow())) } catch {
                                store.problem = "Louie couldn't write the backup file. The phone may be full."
                            }
                        }
                        .disabled(store.songs.isEmpty && store.sets.isEmpty)
                        if !store.trash.isEmpty { NavigationLink("Recently deleted (\(store.trash.count))") { TrashView() } }
                    }
                    if !store.copies.isEmpty {
                        Section {
                            ForEach(store.copies) { c in
                                Button { goingBack = c } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.when.formatted(date: .abbreviated, time: .shortened))
                                        Text("\(count(c.songs, "song")), \(count(c.sets, "set"))").font(.sub).foregroundStyle(Color.ink2)
                                    }
                                }
                            }
                        } header: { Text("Before you imported") } footer: { Text("Tap one to go back to it. The library you have now is kept too.") }
                    }
                    Section("How it looks and plays") {
                        Picker("Look", selection: look) { Text("Like the phone").tag("auto"); Text("Light").tag("light"); Text("Dark").tag("dark") }
                        Toggle("Count in before a song", isOn: Binding(get: { store.settings["countIn"]?.boolValue ?? true }, set: { store.setting("countIn", .bool($0)) }))
                    }
                    Section("Get the song") {
                        NavigationLink { KeyForm(finder: finder, pushed: true).navigationTitle("Anthropic key").navigationBarTitleDisplayMode(.inline) } label: { LabeledContent("Anthropic key", value: finder.hasKey ? "Saved" : "None") }
                    }
                    if testTools {
                        Section("For testing") {
                            NavigationLink("Guitar recorder") { RecorderView() }
                            NavigationLink("Click delay") { ClickDelayView() }
                            NavigationLink("Apple Music timing") { MusicTimingView() }
                            Button("Hide this section") { testTools = false }
                        }
                    }
                    Section {
                        LabeledContent("Louie", value: version).contentShape(Rectangle())
                            .onTapGesture { versionTaps += 1; if versionTaps >= 5 { versionTaps = 0; testTools = true; tap(.medium) } }
                            .accessibilityIdentifier("version")
                    } footer: { Text("Your library stays on this phone. Only Get the song and Apple Music send anything. \(sentWithKey(finder)) For a song you play with Apple Music, its name goes to Apple and to \(finder.source?.name ?? "the lyric library").") }
                }
                .listRowBackground(Color.card)
            }
            .font(.louie(.medium, 16)).foregroundStyle(Color.ink)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden).background(Grain())
            .importer(isPresented: $importing)
            .sheet(item: $backup) { ShareSheet(items: [$0.url]) }
            .alert("Go back to this library?", isPresented: Binding(get: { goingBack != nil }, set: { if !$0 { goingBack = nil } }), presenting: goingBack) { c in
                Button("Cancel", role: .cancel) {}
                Button("Go back") { _ = store.goBack(to: c) }
            } message: { c in Text("\(count(c.songs, "song")) and \(count(c.sets, "set")) from \(c.when.formatted(date: .abbreviated, time: .shortened)). The library you have now is kept.") }
            .onAppear {
                #if DEBUG
                if Demo.flag("-testTools") { testTools = true }
                #endif
            }
        }
    }

    private var look: Binding<String> {
        Binding(get: { ["light", "dark"].contains(store.settings["theme"]?.stringValue ?? "") ? store.settings["theme"]?.stringValue ?? "auto" : store.settings["theme"]?.stringValue == "auto" ? "auto" : "dark" },
                set: { store.setting("theme", .string($0)) })
    }
}

/// What was played through in the last seven days. It only counts what was done; it never says what wasn't.
struct WeekCard: View {
    let songs: [Json]
    @Environment(\.dynamicTypeSize) private var type

    static func days(_ songs: [Json], _ clock: Clock) -> [(day: Date, plays: Int)] {
        (0..<7).map { i in
            let t = clock.now - Double(6 - i) * 86_400_000
            let key = clock.dayKey(t)
            let n = songs.reduce(0) { sum, s in
                let kept = s["playLog"]?["days"]?[key]?.numberValue ?? 0
                let fresh = (s["plays"]?.arrayValue ?? []).filter { $0.numberValue.map { clock.dayKey($0) == key } ?? false }.count
                return sum + max(0, Int(min(kept, 9999))) + fresh
            }
            return (Date(timeIntervalSince1970: t / 1000), n)
        }
    }

    var body: some View {
        let week = Self.days(songs, .phone)
        let total = week.reduce(0) { $0 + $1.plays }, on = week.filter { $0.plays > 0 }.count
        let most = max(3, week.map { $0.plays }.max() ?? 0)
        VStack(alignment: .leading, spacing: 4) {
            Text("This week").font(.sheetTitle).foregroundStyle(Color.ink)
            Text(total == 0 ? "Songs you play through show up here." : "\(count(total, "play")) on \(count(on, "day"))").font(.sub).foregroundStyle(Color.ink2)
            if !type.isAccessibilitySize && total > 0 {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(week, id: \.day) { d in
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(d.plays > 0 ? Color.teal : Color.hairline)
                                .frame(width: 30, height: d.plays > 0 ? max(20, 84 * CGFloat(d.plays) / CGFloat(most)) : 5)
                            Text(d.day.formatted(.dateTime.weekday(.narrow))).font(.label).foregroundStyle(Color.ink2)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 116, alignment: .bottom).padding(.top, 12)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

struct SharedFile: Identifiable { let url: URL; var id: URL { url } }

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

private struct TrashView: View {
    @EnvironmentObject private var store: LibraryStore
    var body: some View {
        List {
            Section {
                ForEach(Array(store.trash.enumerated()), id: \.offset) { _, t in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t["item"]?["title"]?.stringValue ?? t["item"]?["name"]?.stringValue ?? "Untitled").font(.row)
                            Text(t["type"]?.stringValue == "set" ? "Set" : t["item"]?["artist"]?.stringValue ?? "Song").font(.sub).foregroundStyle(Color.ink2)
                        }
                        Spacer()
                        Button("Put back") { store.restore(t) }.buttonStyle(.borderless).frame(minHeight: 44)
                    }
                }
            } footer: { Text("Deleted songs and sets stay here for \(Int(trashDays)) days.") }
        }
        .foregroundStyle(Color.ink).scrollContentBackground(.hidden).background(Grain()).navigationTitle("Recently deleted")
    }
}
