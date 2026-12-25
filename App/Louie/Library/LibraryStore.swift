import Foundation
import LouieEngine

// The player's library on this phone. Nothing in this file leaves the phone.
//
//   library.json        the library, any backup fields Louie doesn't know, and when it was saved
//   library-copy.json   the library as it was the last time the app opened it safely
//   covers-*.json       set covers, written only when they change; library.json names the one it goes with
//   kept/               the library as it was before each import or restore, newest five;
//                       each file's name says when, how many songs and how many sets

struct SavedCopy: Identifiable, Hashable {
    let url: URL
    let when: Date
    let songs: Int
    let sets: Int
    var id: URL { url }
}

enum ImportProblem: LocalizedError, Equatable {
    case unreadable, damaged, notABackup, tooBig, empty
    var errorDescription: String? {
        switch self {
        case .unreadable: return "Louie couldn't open that file. Your library hasn't changed."
        case .damaged: return "That file is damaged or cut short, so nothing was imported. Your library hasn't changed."
        case .notABackup: return "That file isn't a Louie backup. Your library hasn't changed."
        case .tooBig: return "That file is too big to be a Louie backup. Your library hasn't changed."
        case .empty: return "That backup has no songs or sets in it, so there is nothing to import. Your library hasn't changed."
        }
    }
}

/// A backup that has been read and checked, but not saved yet.
struct CheckedBackup: Identifiable {
    let id = UUID()
    let result: ImportResult
    var songs: Int { result.data["songs"]?.arrayValue?.count ?? 0 }
    var sets: Int { result.data["sets"]?.arrayValue?.count ?? 0 }
    var plays: Int { (result.data["songs"]?.arrayValue ?? []).reduce(0) { $0 + min(1_000_000, playCount($1)) } }

    static let biggest = 200 * 1024 * 1024

    static func read(_ bytes: Data) throws -> CheckedBackup {
        if bytes.count > biggest { throw ImportProblem.tooBig }
        guard let text = String(data: bytes, encoding: .utf8) else { throw ImportProblem.damaged }
        let trimmed = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard let json = try? Json.parse(trimmed) else { throw ImportProblem.damaged }
        guard let r = cleanImport(json, .phone) else { throw ImportProblem.notABackup }
        let out = CheckedBackup(result: r)
        // an empty backup would replace a library with nothing
        if out.songs == 0 && out.sets == 0 { throw ImportProblem.empty }
        return out
    }
}

extension Clock {
    static var phone: Clock { Clock(now: (Date().timeIntervalSince1970 * 1000).rounded(), zone: .current) }
}

func isoNow() -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: Date())
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var data: Json
    @Published private(set) var copies: [SavedCopy] = []
    /// Something about the saved library the player should know.
    @Published var problem: String?

    private var extras: [String: Json] = [:]
    private var covers: Json = .object([:])
    /// The name of the file the covers are in; empty for none.
    private var coverName = ""
    /// False while the saved file can't be opened, so a good library is never written over.
    private var mayWrite = true
    private let folder: URL
    private var pending: Task<Void, Never>?
    private let writer = DispatchQueue(label: "library")

    private var main: URL { folder.appendingPathComponent("library.json") }
    private var copy: URL { folder.appendingPathComponent("library-copy.json") }
    private func coverFile(_ name: String) -> URL { folder.appendingPathComponent(name) }
    private var keptFolder: URL { folder.appendingPathComponent("kept", isDirectory: true) }

    init(folder: URL? = nil) {
        self.folder = folder ?? URL.applicationSupportDirectory.appendingPathComponent("Louie", isDirectory: true)
        data = migrate(nil, .phone)
        try? FileManager.default.createDirectory(at: keptFolder, withIntermediateDirectories: true)
        load()
    }

    // MARK: Opening

    private struct Stored { var data: Json; var extras: [String: Json]; var coverName: String }

    nonisolated private static func parse(_ bytes: Data) -> Stored? {
        guard let j = try? Json.parse(String(decoding: bytes, as: UTF8.self)), let lib = j["library"], lib["songs"]?.arrayValue != nil else { return nil }
        return Stored(data: migrate(lib, .phone), extras: j["extras"]?.objectValue ?? [:], coverName: j["coverFile"]?.stringValue ?? "")
    }

    private func open(_ s: Stored) {
        data = s.data
        extras = s.extras
        // a plain file name in this folder, never a path
        coverName = s.coverName.hasPrefix("covers-") && !s.coverName.contains("/") ? s.coverName : ""
        covers = coverName.isEmpty ? .object([:]) : (try? Data(contentsOf: coverFile(coverName))).flatMap { try? Json.parse(String(decoding: $0, as: UTF8.self)) } ?? .object([:])
    }

    /// Removes cover files left from before an import, once neither the library nor its copy names them.
    private func tidyCovers() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        // a damaged library that was kept may still need its covers
        if names.contains(where: { $0.hasPrefix("library-damaged") }) { return }
        for name in names where name.hasPrefix("covers-") && name != coverName {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private func load() {
        let fm = FileManager.default
        mayWrite = true
        listCopies()
        let haveMain = fm.fileExists(atPath: main.path)
        if haveMain {
            guard let bytes = try? Data(contentsOf: main) else {
                mayWrite = false
                problem = "Louie couldn't open your library just now. Nothing has been changed. Close Louie and open it again."
                return
            }
            if let s = Self.parse(bytes) {
                open(s)
                if (try? replace(copy, with: bytes)) != nil { tidyCovers() }
                return
            }
            // keep the damaged file: it may still hold songs
            try? fm.copyItem(at: main, to: folder.appendingPathComponent("library-damaged-\(Int(Date().timeIntervalSince1970)).json"))
        }
        if fm.fileExists(atPath: copy.path), let bytes = try? Data(contentsOf: copy), let s = Self.parse(bytes) {
            open(s)
            problem = haveMain ? "Your saved library was damaged, so Louie opened the copy from the last time it was opened. The damaged file is kept on this phone." : nil
        } else if haveMain {
            problem = "Your saved library was damaged and Louie couldn't open it. The damaged file is kept on this phone. If you have a backup, import it under Me."
        }
    }

    // MARK: Saving

    nonisolated private static func pack(_ data: Json, _ extras: [String: Json], _ coverName: String) -> Data {
        Data(Json.object(["v": .num(1), "savedAt": .string(isoNow()), "extras": .object(extras), "coverFile": .string(coverName), "library": data]).stringify().utf8)
    }

    nonisolated private func replace(_ url: URL, with bytes: Data) throws {
        try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Changes the library and saves it a moment later.
    func change(_ edit: (inout [String: Json]) -> Void) {
        var o = data.objectValue ?? [:]
        edit(&o)
        data = .object(o)
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { self?.write(wait: false) }
        }
    }

    /// Saves now, before the app goes away.
    func flush() {
        guard pending != nil else { return }
        pending?.cancel()
        write(wait: true)
    }

    @discardableResult
    private func write(wait: Bool) -> Bool {
        pending = nil
        guard mayWrite else { return false }
        let d = data
        let x = extras
        let c = coverName
        let url = main
        let job = { [weak self] () -> Bool in
            do { try self?.replace(url, with: Self.pack(d, x, c)); return true } catch {
                Task { @MainActor in self?.problem = "Louie couldn't save your last change. The phone may be full. Free some space, then try again." }
                return false
            }
        }
        if wait { return writer.sync(execute: job) }
        writer.async { _ = job() }
        return true
    }

    // MARK: Import, going back, and backup

    /// Replaces the library with a checked backup, keeping the present one. Changes nothing when it can't be kept or saved.
    func take(_ backup: CheckedBackup) -> Bool {
        replaceAll(data: backup.result.data, extras: backup.result.extras, covers: backup.result.covers)
    }

    /// Goes back to a kept library. The present one is kept too, so going back can be undone.
    func goBack(to kept: SavedCopy) -> Bool {
        guard let bytes = try? Data(contentsOf: kept.url), let s = Self.parse(bytes) else {
            problem = "Louie couldn't open that copy. Your library hasn't changed."
            return false
        }
        let c = (try? Json.parse(String(decoding: bytes, as: UTF8.self)))?["covers"] ?? .object([:])
        return replaceAll(data: s.data, extras: s.extras, covers: c)
    }

    private func replaceAll(data new: Json, extras newExtras: [String: Json], covers newCovers: Json) -> Bool {
        flush()
        guard mayWrite else { problem = "Louie couldn't open your present library, so it won't replace it. Close Louie and open it again."; return false }
        if !songs.isEmpty || !sets.isEmpty || !trash.isEmpty {
            do { try keepPresent() } catch {
                problem = "Louie couldn't keep a copy of your present library, so nothing was changed. The phone may be full."
                return false
            }
        }
        let was = (data, extras, covers, coverName)
        // the covers go to a file of their own first; the library names it when it is saved, so the two can't be mixed up
        let name = newCovers.objectValue?.isEmpty == false ? "covers-\(UUID().uuidString).json" : ""
        do { if !name.isEmpty { try replace(coverFile(name), with: Data(newCovers.stringify().utf8)) } } catch {
            problem = "Louie couldn't save the import, so your library is as it was. The phone may be full."
            return false
        }
        (data, extras, covers, coverName) = (new, newExtras, newCovers, name)
        if !write(wait: true) {
            (data, extras, covers, coverName) = was
            if !name.isEmpty { try? FileManager.default.removeItem(at: coverFile(name)) }
            problem = "Louie couldn't save the import, so your library is as it was. The phone may be full."
            return false
        }
        // the oldest copies go only once the new library is safely saved
        for old in copies.dropFirst(5) { try? FileManager.default.removeItem(at: old.url) }
        listCopies()
        return true
    }

    private func keepPresent() throws {
        // the same library twice would push an older one out
        if let newest = copies.first, let bytes = try? Data(contentsOf: newest.url), let j = try? Json.parse(String(decoding: bytes, as: UTF8.self)),
           j["library"] == data, j["extras"] == .object(extras), j["covers"] == covers { return }
        let j = Json.object(["v": .num(1), "savedAt": .string(isoNow()), "extras": .object(extras), "library": data, "covers": covers])
        let name = "library-\(Int(Date().timeIntervalSince1970 * 1000))-\(songs.count)-\(sets.count).json"
        try replace(keptFolder.appendingPathComponent(name), with: Data(j.stringify().utf8))
        listCopies()
    }

    private func listCopies() {
        let files = (try? FileManager.default.contentsOfDirectory(at: keptFolder, includingPropertiesForKeys: nil)) ?? []
        copies = files.compactMap { url in
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
            guard parts.count == 4, parts[0] == "library", let ms = Double(parts[1]), let songs = Int(parts[2]), let sets = Int(parts[3]) else { return nil }
            return SavedCopy(url: url, when: Date(timeIntervalSince1970: ms / 1000), songs: songs, sets: sets)
        }.sorted { $0.when > $1.when }
    }

    /// The backup file, in the web app's format, with everything Louie doesn't know put back as it was.
    func backupText() -> String {
        var more: [String: Json] = [:]
        if let c = covers.objectValue, !c.isEmpty { more["covers"] = covers }
        return backupOf(data, extras: extras, more).stringify()
    }

    /// Writes the backup to a file to share.
    func backupFile() throws -> URL {
        let day = String(isoNow().prefix(10))
        let url = URL.temporaryDirectory.appendingPathComponent("louie-backup-\(day).json")
        try Data(backupText().utf8).write(to: url, options: .atomic)
        return url
    }

    // MARK: Reading and changing

    var songs: [Json] { data["songs"]?.arrayValue ?? [] }
    var sets: [Json] { data["sets"]?.arrayValue ?? [] }
    var trash: [Json] { data["trash"]?.arrayValue ?? [] }
    var settings: Json { data["settings"] ?? .object([:]) }

    func song(_ id: String) -> Json? { songs.first { $0["id"]?.stringValue == id } }
    func set(_ id: String) -> Json? { sets.first { $0["id"]?.stringValue == id } }

    func setting(_ key: String, _ value: Json) {
        change { o in
            var s = o["settings"]?.objectValue ?? [:]
            s[key] = value
            o["settings"] = .object(s)
        }
    }

    private func edit(_ list: String, _ id: String, _ fix: (inout [String: Json]) -> Void) {
        change { o in
            guard var items = o[list]?.arrayValue, let i = items.firstIndex(where: { $0["id"]?.stringValue == id }), var x = items[i].objectValue else { return }
            fix(&x)
            items[i] = .object(x)
            o[list] = .array(items)
        }
    }

    func editSong(_ id: String, _ fix: (inout [String: Json]) -> Void) { edit("songs", id, fix) }
    func editSet(_ id: String, _ fix: (inout [String: Json]) -> Void) { edit("sets", id, fix) }

    func add(_ song: Json) { change { $0["songs"] = .array([song] + ($0["songs"]?.arrayValue ?? [])) } }

    func addSet(named name: String) -> String {
        let id = UUID().uuidString.lowercased()
        let set = Json.object(["id": .string(id), "name": .string(name), "songIds": .array([]), "created": .string(isoNow())])
        change { $0["sets"] = .array([set] + ($0["sets"]?.arrayValue ?? [])) }
        return id
    }

    func played(_ id: String) {
        editSong(id) { s in s = recordPlay(.object(s), .phone).objectValue ?? s }
    }

    /// Moves a song to Recently deleted, remembering the sets that held it.
    func deleteSong(_ id: String) {
        guard let item = song(id) else { return }
        change { o in
            var held: [Json] = []
            o["sets"] = .array((o["sets"]?.arrayValue ?? []).map { s in
                guard var x = s.objectValue, let ids = x["songIds"]?.arrayValue, let at = ids.firstIndex(of: .string(id)) else { return s }
                held.append(.object(["id": x["id"] ?? .null, "at": .num(at)]))
                x["songIds"] = .array(ids.filter { $0 != .string(id) })
                return .object(x)
            })
            o["songs"] = .array((o["songs"]?.arrayValue ?? []).filter { $0["id"]?.stringValue != id })
            let gone = Json.object(["type": .string("song"), "item": item, "inSets": .array(held), "deletedAt": .string(isoNow())])
            o["trash"] = .array([gone] + (o["trash"]?.arrayValue ?? []))
        }
    }

    func deleteSet(_ id: String) {
        guard let item = set(id) else { return }
        change { o in
            o["sets"] = .array((o["sets"]?.arrayValue ?? []).filter { $0["id"]?.stringValue != id })
            let gone = Json.object(["type": .string("set"), "item": item, "deletedAt": .string(isoNow())])
            o["trash"] = .array([gone] + (o["trash"]?.arrayValue ?? []))
        }
    }

    /// Puts a deleted song or set back, the song in the sets it was in.
    func restore(_ gone: Json) {
        guard let item = gone["item"], let id = item["id"]?.stringValue else { return }
        let list = gone["type"]?.stringValue == "set" ? "sets" : "songs"
        change { o in
            o["trash"] = .array((o["trash"]?.arrayValue ?? []).filter { $0 != gone })
            var items = o[list]?.arrayValue ?? []
            if !items.contains(where: { $0["id"]?.stringValue == id }) { items.insert(item, at: 0) }
            o[list] = .array(items)
            for h in gone["inSets"]?.arrayValue ?? [] {
                guard var sets = o["sets"]?.arrayValue, let i = sets.firstIndex(where: { $0["id"] == h["id"] }), var x = sets[i].objectValue else { continue }
                var ids = x["songIds"]?.arrayValue ?? []
                if !ids.contains(.string(id)) { ids.insert(.string(id), at: min(ids.count, max(0, h["at"]?.intValue ?? 0))) }
                x["songIds"] = .array(ids)
                sets[i] = .object(x)
                o["sets"] = .array(sets)
            }
        }
    }
}
