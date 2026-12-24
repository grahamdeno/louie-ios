import SwiftUI
import LouieEngine

struct SetPage: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var choosing = false
    @State private var sorting = false

    var body: some View {
        let set = store.set(id) ?? .null
        let songs = (set["songIds"]?.arrayValue ?? []).compactMap { $0.stringValue.flatMap(store.song) }
        List {
            Section {
                if songs.isEmpty { Text("No songs in this set yet.").font(.sub).foregroundStyle(Color.ink2).padding(.vertical, 20) }
                ForEach(songs, id: \.songId) { s in
                    NavigationLink(value: SongLink(id: s.songId, set: id)) { SongRow(song: s) }
                }
                .onMove { from, to in
                    var ids = songs.map { $0.songId }
                    ids.move(fromOffsets: from, toOffset: to)
                    save(ids)
                }
                .onDelete { gone in
                    var ids = songs.map { $0.songId }
                    ids.remove(atOffsets: gone)
                    save(ids)
                }
                Button { choosing = true } label: { Label("Add songs", systemImage: "plus").font(.row).frame(minHeight: 44) }
            }
            .listRowBackground(Color.clear).listRowSeparatorTint(Color.hairline)
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(Grain())
        .environment(\.editMode, .constant(sorting ? .active : .inactive))
        .navigationTitle(set["name"]?.stringValue ?? "Set")
        .toolbar { if songs.count > 0 { Button(sorting ? "Done" : "Edit") { sorting.toggle() } } }
        .sheet(isPresented: $choosing) { ChooseSongs(id: id) }
    }

    private func save(_ ids: [String]) { store.editSet(id) { $0["songIds"] = .array(ids.map { .string($0) }) } }
}

private struct ChooseSongs: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    var body: some View {
        let ids = store.set(id)?["songIds"]?.arrayValue ?? []
        NavigationStack {
            List(sortSongs(store.songs, "title"), id: \.songId) { s in
                let on = ids.contains(.string(s.songId))
                Button {
                    store.editSet(id) { $0["songIds"] = .array(on ? ids.filter { $0 != .string(s.songId) } : ids + [.string(s.songId)]) }
                } label: {
                    HStack { SongRow(song: s); Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.tealText : Color.muted) }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
                .listRowBackground(Color.base)
            }
            .listStyle(.plain).scrollContentBackground(.hidden).background(Color.base)
            .navigationTitle("Add songs").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
