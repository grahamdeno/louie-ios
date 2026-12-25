import SwiftUI
import LouieEngine

enum Show: Hashable { case all, learning, favorites, sets }

private let tints: [UInt32] = [0x2F5D62, 0x6B3E2E, 0x3D4A6B, 0x5A5A2E, 0x5B3456, 0x40513B, 0x6B5A2E, 0x2E4F6B]

func tileColor(_ title: String) -> Color {
    var h: UInt32 = 0
    for c in title.utf16 { h = h &* 31 &+ UInt32(c) }
    return Color(Ink.pair(tints[Int(h % 8)], tints[Int(h % 8)]))
}

/// The square with the title's first letter.
struct LetterTile: View {
    let title: String
    var size: CGFloat = 48
    var round = false
    var body: some View {
        Text(title.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())
            .font(.custom(Face.title.rawValue, fixedSize: size * 0.42)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tileColor(title), in: RoundedRectangle(cornerRadius: round ? size / 2 : 6))
            .accessibilityHidden(true)
    }
}

func keyText(_ song: Json) -> String {
    if song["format"]?.stringValue == "tab" { return "Tab" }
    let stored = song["key"]?.stringValue ?? ""
    return transposeKey(stored.isEmpty ? guessKey(song["body"]?.stringValue ?? "") : stored, song["transpose"]?.intValue ?? 0)
}

let statusNames = ["learning": "Learning", "solid": "Solid", "got": "Nailed it"]

struct SongRow: View {
    @Environment(\.dynamicTypeSize) private var type
    let song: Json
    var line: String?
    var body: some View {
        let title = song["title"]?.stringValue ?? "Untitled"
        let artist = song["artist"]?.stringValue ?? ""
        let key = keyText(song)
        let fav = song["favorite"]?.boolValue == true
        HStack(spacing: 14) {
            LetterTile(title: title)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.row).foregroundStyle(Color.ink).lineLimit(2)
                Text(line.map { "\u{201C}\($0)\u{201D}" } ?? (artist.isEmpty ? "Unknown artist" : artist))
                    .font(.sub).foregroundStyle(Color.ink2).lineLimit(line != nil || type.isAccessibilitySize ? 2 : 1)
            }
            Spacer(minLength: 4)
            if fav { Image(systemName: "heart.fill").font(.system(size: 13)).foregroundStyle(Color.tealText) }
            if !key.isEmpty {
                Text(key).font(.louie(.mono, 13, .footnote)).foregroundStyle(Color.ink2)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.hairline))
            }
        }
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, artist, line ?? "", key.isEmpty ? "" : key == "Tab" ? "tab" : "key \(key)", fav ? "favorite" : "",
                             statusNames[song["status"]?.stringValue ?? ""] ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

struct SongbookView: View {
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var finder: SongFinder
    @State private var getting = false
    @State private var instead: String?
    @State private var path = NavigationPath()
    @State private var show = Show.all
    @State private var words = ""
    @State private var adding = false
    @State private var tuning = false
    @State private var importing = false
    @State private var namingSet = false
    @State private var setName = ""
    @FocusState private var typing: Bool

    private var sort: String { store.settings["sort"]?.stringValue ?? "title" }
    private let sorts = [("title", "A\u{2013}Z"), ("artist", "Artist"), ("recent", "Recently played"), ("most", "Most played")]

    private var found: [(song: Json, line: String?)] {
        var s = store.songs
        if words.isEmpty {
            if show == .learning { s = s.filter { $0["status"]?.stringValue == "learning" } }
            if show == .favorites { s = s.filter { $0["favorite"]?.boolValue == true } }
        }
        return searchSongs(sortSongs(s, sort), words, sungLines: SungLines.of)
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    head
                    if store.songs.isEmpty && store.sets.isEmpty && words.isEmpty { empty } else {
                        if words.isEmpty, show == .all, let s = leftOff { hero(s) }
                        if words.isEmpty { filters }
                        if show == .sets && words.isEmpty { setRows } else { songRows }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(Color.hairline)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .background(Grain())
            .safeAreaInset(edge: .bottom) { VStack(spacing: 8) { foundBar; searchBar } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SongLink.self) { SongPage(link: $0) }
            .navigationDestination(for: SetLink.self) { SetPage(id: $0.id) }
            .sheet(isPresented: $getting, onDismiss: { switch finder.phase { case .failed, .needsKey: finder.clear(); default: break } }) { GetSongView(finder: finder) { id in words = ""; path.append(SongLink(id: id)) } }
            .confirmationDialog("Let go of \u{201C}\(finder.title)\u{201D}?", isPresented: Binding(get: { instead != nil }, set: { if !$0 { instead = nil } }), titleVisibility: .visible, presenting: instead) { next in
                Button("Get \u{201C}\(next)\u{201D} instead", role: .destructive) { look(next) }
                Button("Look at \u{201C}\(finder.title)\u{201D}") { getting = true }
            } message: { _ in Text(finder.phase == .working ? "Louie is still looking for it." : "Louie found it, and it isn't in your songs yet.") }
            .sheet(isPresented: $adding) { AddSongView(start: words) { id in words = ""; path.append(SongLink(id: id)) } }
            .fullScreenCover(isPresented: $tuning) {
                TunerView(play: leftOff.map { s in (s["title"]?.stringValue ?? "Untitled", { path.append(SongLink(id: s.songId, play: true)) }) })
            }
            .importer(isPresented: $importing)
            .alert("New set", isPresented: $namingSet) {
                TextField("Name", text: $setName)
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    let n = setName.trimmingCharacters(in: .whitespacesAndNewlines)
                    path.append(SetLink(id: store.addSet(named: n.isEmpty ? "New set" : n)))
                }
            }
            .onAppear(perform: openForTest)
        }
    }

    private var head: some View {
        HStack {
            Text("Songbook").font(.bigTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer()
            RoundIcon(name: "tuningfork", label: "Tuner") { tuning = true }
        }
        .buttonStyle(.borderless)
        .listRowSeparator(.hidden)
    }

    /// The song opened or played last, or else the first one being learned.
    private var leftOff: Json? {
        store.songs.filter { lastPlayed($0) > 0 }.max { lastPlayed($0) < lastPlayed($1) } ?? store.songs.first { $0["status"]?.stringValue == "learning" }
    }

    private var guitar: String { store.settings["tunerMode"]?.stringValue == "electric" ? "case-electric" : "case-acoustic" }

    /// The way back into playing: one large tap to the song you were on, in the guitar's open case.
    private func hero(_ s: Json) -> some View {
        let title = s["title"]?.stringValue ?? "Untitled"
        let big = type.isAccessibilitySize
        return Button { typing = false; if path.isEmpty { path.append(SongLink(id: s.songId, play: true)) } } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Where you left off").font(.label).foregroundStyle(.white.opacity(0.86))
                Text(title).font(.louie(.title, 28, .title)).foregroundStyle(.white).lineLimit(3).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                if let a = s["artist"]?.stringValue, !a.isEmpty { Text(a).font(.sub).foregroundStyle(.white.opacity(0.86)).lineLimit(big ? 2 : 1) }
                Spacer(minLength: 14)
                Label("Play", systemImage: "play.fill").font(.row).foregroundStyle(Color(red: 0.03, green: 0.14, blue: 0.13))
                    .padding(.horizontal, 20).frame(minHeight: 46).background(Color(red: 0, green: 0.78, blue: 0.72), in: Capsule())
            }
            .padding(20).padding(.trailing, big ? 0 : 142)
            .frame(maxWidth: .infinity, minHeight: 206, alignment: .leading)
            .background {
                ZStack(alignment: .topTrailing) {
                    LinearGradient(colors: [tileColor(title), tileColor(title).mix(with: .black, by: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if !big {
                        Image(guitar).resizable().scaledToFit().frame(height: 300).rotationEffect(.degrees(7)).offset(x: 48, y: -10)
                            .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(Press())
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Where you left off: \(title). Play")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("left-off")
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text("Your songs go here").font(.sheetTitle).foregroundStyle(Color.ink)
            Text("Bring your songs from the Louie web app with a backup file, or type a song's name below to get it.").font(.sub).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            Button("Import a backup") { importing = true }.buttonStyle(FilledButton())
            Button("Add a song") { adding = true }.buttonStyle(QuietButton())
        }
        .padding(.vertical, 40)
        .listRowSeparator(.hidden)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    filter(.all, "All", store.songs.count)
                    filter(.learning, "Learning", store.songs.filter { $0["status"]?.stringValue == "learning" }.count)
                    filter(.favorites, "Favorites", store.songs.filter { $0["favorite"]?.boolValue == true }.count)
                    filter(.sets, "Sets", store.sets.count)
                }
            }
            HStack {
                Text(show == .sets ? count(store.sets.count, "set") : count(found.count, "song")).font(.label).foregroundStyle(Color.muted)
                Spacer()
                if show == .sets {
                    Button("New set") { setName = ""; namingSet = true }.font(.label).frame(minHeight: 44)
                } else {
                    Menu {
                        Picker("Sort songs", selection: Binding(get: { sort }, set: { store.setting("sort", .string($0)) })) {
                            ForEach(sorts, id: \.0) { Text($0.1).tag($0.0) }
                        }
                    } label: {
                        Label(sorts.first { $0.0 == sort }?.1 ?? "A\u{2013}Z", systemImage: "chevron.down").labelStyle(TrailingIcon())
                            .font(.label).foregroundStyle(Color.ink).frame(minHeight: 44)
                    }
                    .accessibilityLabel("Sort songs")
                }
            }
        }
        .buttonStyle(.borderless)
        .listRowSeparator(.hidden)
    }

    private func filter(_ s: Show, _ name: String, _ n: Int) -> some View {
        Button { show = s } label: {
            HStack(spacing: 5) {
                Text(name).font(.louie(.semibold, 15, .subheadline)).foregroundStyle(show == s ? Color.ink : Color.ink2)
                Text("\(n)").font(.sub).foregroundStyle(Color.muted)
            }
            .frame(minHeight: 44)
            .overlay(alignment: .bottom) { if show == s { Rectangle().fill(Color.tealText).frame(height: 2) } }
        }
        .accessibilityLabel("\(name), \(n)")
        .accessibilityAddTraits(show == s ? .isSelected : [])
    }

    @ViewBuilder private var songRows: some View {
        let list = found
        if list.isEmpty {
            VStack(spacing: 12) {
                Text(words.isEmpty ? "Nothing here yet." : "No song matches \u{201C}\(words)\u{201D}.").font(.sub).foregroundStyle(Color.ink2)
                if !words.isEmpty {
                    Button("Get the song") { get(words) }.buttonStyle(FilledButton())
                    Button("Type or paste it") { adding = true }.buttonStyle(QuietButton())
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 30).listRowSeparator(.hidden)
        }
        ForEach(list, id: \.song.songId) { hit in
            Button { typing = false; path.append(SongLink(id: hit.song.songId)) } label: { SongRow(song: hit.song, line: hit.line) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("song-\(hit.song.songId)")
                .swipeActions { Button("Delete", role: .destructive) { store.deleteSong(hit.song.songId) } }
        }
        if !words.isEmpty && !list.isEmpty {
            Button { get(words) } label: { Label("Get \u{201C}\(words)\u{201D}", systemImage: "arrow.down.circle").font(.row).foregroundStyle(Color.tealText).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityIdentifier("get-song")
        }
    }

    /// Looks a song up. One that was found and not added yet is never thrown away without asking.
    private func get(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        typing = false
        let busy = finder.phase == .review || finder.phase == .working
        if busy && finder.query == t { getting = true } else if busy { instead = t } else { look(t) }
    }

    private func look(_ t: String) {
        finder.get(t, level: store.settings["chartLevel"]?.stringValue.flatMap(ChartLevel.init) ?? .mine, songs: store.songs)
        getting = true
    }

    /// The song Louie is getting, or has ready, while its page is closed.
    @ViewBuilder private var foundBar: some View {
        let missed = if case .failed = finder.phase { true } else { false }
        if !getting && (finder.phase == .working || finder.phase == .review || missed) {
            Button { typing = false; getting = true } label: {
                HStack(spacing: 12) {
                    if finder.phase == .working { ProgressView() } else { Image(systemName: missed ? "exclamationmark.circle" : "checkmark.circle.fill").foregroundStyle(missed ? Color.ink2 : Color.tealText) }
                    Text(finder.phase == .working ? "Getting \(finder.title)" : missed ? "Louie couldn't get \(finder.title)" : "\(finder.title) is ready").font(.row).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up").foregroundStyle(Color.ink2)
                }
                .padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain).modifier(Glass()).padding(.horizontal, 12)
            .accessibilityElement(children: .combine).accessibilityIdentifier("found-bar")
        }
    }

    @ViewBuilder private var setRows: some View {
        if store.sets.isEmpty { Text("A set is a list of songs in the order you play them.").font(.sub).foregroundStyle(Color.ink2).padding(.vertical, 30).listRowSeparator(.hidden) }
        ForEach(store.sets, id: \.songId) { s in
            Button { path.append(SetLink(id: s.songId)) } label: {
                HStack(spacing: 14) {
                    LetterTile(title: s["name"]?.stringValue ?? "Set")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s["name"]?.stringValue ?? "Set").font(.row).foregroundStyle(Color.ink)
                        Text(count(s["songIds"]?.arrayValue?.count ?? 0, "song")).font(.sub).foregroundStyle(Color.ink2)
                    }
                    Spacer()
                }
                .frame(minHeight: 60).contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .swipeActions { Button("Delete", role: .destructive) { store.deleteSet(s.songId) } }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.tealText).accessibilityHidden(true)
            TextField("Search or add a song", text: $words).font(.louie(.medium, 16)).foregroundStyle(Color.ink)
                .focused($typing).submitLabel(.search).onSubmit { if !words.isEmpty && found.isEmpty { get(words) } }.autocorrectionDisabled()
                .frame(minHeight: 50)
            if !words.isEmpty {
                Button { words = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("Clear search")
            }
            Button { adding = true } label: { Image(systemName: "plus").font(.system(size: 19, weight: .bold)).foregroundStyle(Color.tealText).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("Add a song")
        }
        .padding(.leading, 16).padding(.trailing, 6)
        .modifier(Glass())
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private func openForTest() {
        #if DEBUG
        if let id = Demo.value("LOUIE_SONG"), path.isEmpty, store.song(id) != nil { path.append(SongLink(id: id)) }
        if Demo.flag("-tuner") { tuning = true }
        if Demo.flag("-add") { adding = true }
        if let q = Demo.value("LOUIE_GET") { look(q.replacingOccurrences(of: "_", with: " ")) }
        #endif
    }
}

/// Remembers each song's sung lines, so a search doesn't read every song again at each letter.
@MainActor
private enum SungLines {
    private static var known: [String: [String]] = [:]
    static func of(_ body: String) -> [String] {
        if let k = known[body] { return k }
        if known.count > 2000 { known = [:] }
        let l = sungLines(body)
        known[body] = l
        return l
    }
}

/// A large card that gives a little under the finger.
struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var calm
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !calm ? 0.975 : 1).opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon.font(.system(size: 10, weight: .bold)) }
    }
}

struct SongLink: Hashable { let id: String; var set: String?; var play = false }
struct SetLink: Hashable { let id: String }

extension Json {
    /// The id of a song or a set.
    var songId: String { self["id"]?.stringValue ?? "" }
}
