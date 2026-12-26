import SwiftUI
import LouieEngine

@main
struct LouieApp: App {
    @StateObject private var store = LouieApp.openStore()
    @StateObject private var finder = SongFinder.forThisLaunch()
    @StateObject private var recordings = Recordings.forThisLaunch()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root().environmentObject(store).environmentObject(finder).environmentObject(recordings)
                .tint(.tealText)
                .preferredColorScheme(scheme)
        }
        .onChange(of: phase) { _, now in if now != .active { store.flush() } }
    }

    /// The web app's looks: Light, Dark, or the phone's. Its two other looks are dark ones.
    private var scheme: ColorScheme? {
        switch store.settings["theme"]?.stringValue {
        case "light": return .light
        case "dark", "green", "headliner": return .dark
        default: return nil
        }
    }

    @MainActor private static func openStore() -> LibraryStore {
        #if DEBUG
        if Demo.flag("-fresh") {
            let folder = URL.temporaryDirectory.appendingPathComponent("test-library", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            let store = LibraryStore(folder: folder)
            if Demo.on, let b = try? CheckedBackup.read(Data(Demo.backup.utf8)) { _ = store.take(b) }
            if Demo.flag("-verses"), let s = try? Json.parse(Demo.verses) { store.add(s) }
            if Demo.flag("-linked") { store.editSong("boats") { linkRecording(&$0, FakeMusic.tracks[0], settings: .null) } }
            return store
        }
        #endif
        return LibraryStore()
    }
}

enum Place: String { case songbook, rehearse, me }

struct Root: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var place = Root.first

    var body: some View {
        TabView(selection: $place) {
            SongbookView().tabItem { Label("Songbook", systemImage: "book.closed") }.tag(Place.songbook)
            RehearseView().tabItem { Label("Rehearse", systemImage: "metronome") }.tag(Place.rehearse)
            MeView().tabItem { Label("Me", systemImage: "person.crop.circle") }.tag(Place.me)
        }
        .alert("Your library", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") { store.problem = nil }
        } message: { Text(store.problem ?? "") }
    }

    private static var first: Place {
        #if DEBUG
        if let p = Demo.value("LOUIE_TAB").flatMap(Place.init) { return p }
        #endif
        return .songbook
    }
}
