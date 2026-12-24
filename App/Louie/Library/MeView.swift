import SwiftUI
import LouieEngine

struct MeView: View {
    @EnvironmentObject private var store: LibraryStore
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
                    if testTools {
                        Section("For testing") {
                            NavigationLink("Guitar recorder") { RecorderView() }
                            NavigationLink("Click delay") { ClickDelayView() }
                            Button("Hide this section") { testTools = false }
                        }
                    }
                    Section {
                        LabeledContent("Louie", value: version).contentShape(Rectangle())
                            .onTapGesture { versionTaps += 1; if versionTaps >= 5 { versionTaps = 0; testTools = true; tap(.medium) } }
                            .accessibilityIdentifier("version")
                        NavigationLink("Fonts used") { LicensesView() }
                    } footer: { Text("Your songs stay on this phone. Louie sends nothing anywhere.") }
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

private struct LicensesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(["OFL-Sora", "OFL-Inter", "OFL-IBMPlexMono"], id: \.self) { n in
                    Text(Bundle.main.url(forResource: n, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? n)
                }
            }
            .font(.footnote).foregroundStyle(Color.ink2).padding(20)
        }
        .background(Color.base).navigationTitle("Fonts used")
    }
}
