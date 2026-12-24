import SwiftUI
import UniformTypeIdentifiers
import LouieEngine

/// Picks a backup file, shows what is in it, and saves it only when the player says so.
private struct Importer: ViewModifier {
    @EnvironmentObject private var store: LibraryStore
    @Binding var isPresented: Bool
    @State private var picking = false
    @State private var reading = false
    @State private var checked: CheckedBackup?
    @State private var problem: String?
    @State private var saved: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, now in if now { isPresented = false; pick() } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText]) { r in
                switch r {
                case .success(let url): read(url)
                case .failure: problem = ImportProblem.unreadable.localizedDescription
                }
            }
            .overlay { if reading { ProgressView("Reading the backup").padding(24).modifier(Plate()) } }
            .sheet(item: $checked) { b in ImportSheet(backup: b) { ok in if ok { saved = "\(count(b.songs, "song")) and \(count(b.sets, "set")) are in your library." } } }
            .alert("Nothing was imported", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
            .alert("Imported", isPresented: Binding(get: { saved != nil }, set: { if !$0 { saved = nil } })) { Button("OK") {} } message: { Text(saved ?? "") }
    }

    private func pick() {
        #if DEBUG
        if let p = Demo.value("LOUIE_PICK") {
            check(Data((p == "damaged" ? Demo.cutShort : p == "other" ? Demo.notABackup : Demo.backup).utf8))
            return
        }
        #endif
        picking = true
    }

    private func read(_ url: URL) {
        reading = true
        Task.detached {
            let mine = url.startAccessingSecurityScopedResource()
            defer { if mine { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            let bytes = size > CheckedBackup.biggest ? nil : try? Data(contentsOf: url)
            await MainActor.run {
                if let b = bytes { check(b) } else {
                    reading = false
                    problem = (size > CheckedBackup.biggest ? ImportProblem.tooBig : .unreadable).localizedDescription
                }
            }
        }
    }

    private func check(_ bytes: Data) {
        reading = true
        Task.detached {
            let r = Result { try CheckedBackup.read(bytes) }
            await MainActor.run {
                reading = false
                switch r {
                case .success(let b): checked = b
                case .failure(let e): problem = e.localizedDescription
                }
            }
        }
    }
}

extension View {
    func importer(isPresented: Binding<Bool>) -> some View { modifier(Importer(isPresented: isPresented)) }
}

struct ImportSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let backup: CheckedBackup
    let done: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("Import this backup?").font(.sheetTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    line("Songs", backup.songs)
                    Divider().overlay(Color.hairline)
                    line("Sets", backup.sets)
                    Divider().overlay(Color.hairline)
                    line("Plays", backup.plays)
                }
                .modifier(Plate())
                VStack(alignment: .leading, spacing: 10) {
                    if backup.result.skipped > 0 {
                        Text("\(count(backup.result.skipped, "item")) in the file couldn't be read and will be left out.").foregroundStyle(Color.bad)
                    }
                    if !store.songs.isEmpty || !store.sets.isEmpty {
                        Text("This replaces the \(count(store.songs.count, "song")) and \(count(store.sets.count, "set")) in Louie now. Louie keeps a copy, and you can go back to it under Me.")
                    }
                    if !backup.result.extras.isEmpty { Text("Parts of the backup this version doesn't use yet are kept, and go into your next backup.") }
                }
                .font(.sub).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, alignment: .leading)
                Button("Import") { let ok = store.take(backup); dismiss(); done(ok) }.buttonStyle(FilledButton())
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton())
            }
            .padding(20).padding(.top, 10)
        }
        .background(Color.base)
        .presentationDetents([.medium, .large])
    }

    private func line(_ name: String, _ n: Int) -> some View {
        HStack { Text(name).font(.row); Spacer(); Text("\(n)").font(.louie(.mono, 17)) }
            .foregroundStyle(Color.ink).padding(.horizontal, 16).frame(minHeight: 50)
            .accessibilityElement(children: .combine).accessibilityIdentifier("import-\(name)")
    }
}
