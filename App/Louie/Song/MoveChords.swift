import SwiftUI
import LouieEngine

/// Moves a song's chords along its words: hold a chord, slide, and it lands on a whole word.
/// Fill the rest copies one part's chords to the parts shaped like it. After that, a moved chord can move in all of them.
struct MoveChordsView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    /// The chorded line to open at, counted from the first.
    var start = 0
    @State private var before: [Was] = []
    @State private var question: Question?
    @State private var filling = false
    @State private var memo = Memo()

    /// What Undo puts back.
    private struct Was { let body: Json?, spots: Json?, pattern: Json? }

    /// A chord was moved in a part that shares its pattern with others.
    private struct Question {
        let line: Int, name: String, part: String
        let spread: Spread
        /// The song before the line's first move, and how many steps Undo had then.
        let text: String, pattern: Json?, depth: Int
    }

    /// The parts as last read, so the whole song isn't read again each time the page is drawn.
    @MainActor private final class Memo {
        private var last: (song: Json, parts: [ChordPart])?
        func parts(_ song: Json, _ make: () -> [ChordPart]) -> [ChordPart] {
            if let l = last, l.song == song { return l.parts }
            let p = make()
            last = (song, p)
            return p
        }
    }

    private var song: Json { store.song(id) ?? .null }
    /// The song's text, with each tab as the four spaces the song page draws for it.
    private var text: String { (song["body"]?.stringValue ?? "").replacingOccurrences(of: "\t", with: "    ") }

    var body: some View {
        let song = song, text = text
        let parts = memo.parts(song) { ChordPart.read(text, named: SongSheet(song).shown) }
        NavigationStack {
            ChordBoard(intro: "Hold a chord, then slide. It lands on a whole word.", parts: parts, text: text, start: start, move: move) { _ in EmptyView() }
                .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
                .navigationTitle("Move chords").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Undo", action: undo).disabled(before.isEmpty) }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .animation(.easeOut(duration: 0.25), value: question?.line)
        .fullScreenCover(isPresented: $filling) {
            FillRestView(text: text, pattern: song["pattern"], named: SongSheet(song).shown) { f in
                remember()
                save(f.body, f.pattern)
                question = nil
                tap(.medium)
            }
        }
        #if DEBUG
        .onAppear {
            if Demo.flag("-fill") || Demo.flag("-check") { filling = true }
            if Demo.flag("-ask") { askForAPicture() }
        }
        #endif
    }

    // MARK: The bar at the bottom

    @ViewBuilder private var bottom: some View {
        if let q = question {
            VStack(alignment: .leading, spacing: 10) {
                Text(Self.ask(q.name, q.spread.parts, in: q.part)).font(.sheetTitle).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(Self.sharing(q.spread.parts, in: q.part) + " Lines you changed by hand stay as they are.").font(.sub).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
                Button(Self.everywhere(q.spread.parts, in: q.part)) { everyone(q) }.buttonStyle(FilledButton()).accessibilityIdentifier("move-everywhere")
                Button("Just here") { question = nil }.buttonStyle(QuietButton())
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 10)
            .background { UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous).fill(Color.card).ignoresSafeArea(edges: .bottom).shadow(color: .black.opacity(0.25), radius: 12, y: -2) }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let line = Self.offer(songParts(text)) {
            VStack(spacing: 10) {
                Text(line).font(.sub).foregroundStyle(Color.ink2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                let fill = Button("Fill the rest") { filling = true }.accessibilityIdentifier("fill-the-rest")
                // it stands out only while parts are waiting for chords
                if songParts(text).contains(where: { $0.lines.contains { $0.chords.isEmpty } }) { fill.buttonStyle(FilledButton()) } else { fill.buttonStyle(QuietButton()) }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            .background { Color.card.ignoresSafeArea(edges: .bottom).overlay(alignment: .top) { Color.hairline.frame(height: 1) } }
        }
    }

    /// What the bar says about filling the rest. Nil when there is nothing to copy, or nowhere to put it.
    static func offer(_ parts: [SongPart]) -> String? {
        guard let from = FillRestView.best(parts) else { return nil }
        let others = parts.filter { $0.id != from.id }
        if others.isEmpty && !from.lines.contains(where: { $0.chords.isEmpty }) { return nil }
        let fit = others.filter { partFit($0, like: from).on }
        if fit.isEmpty { return others.isEmpty ? "The other lines of \(from.name) have no chords yet." : "Copy one part's chords to another." }
        let n = spelled(fit.count), what = allVerses(fit.map { $0.name } + [from.name]) ? "verse" : "part"
        return "\(from.name) \(from.lines.allSatisfy { !$0.chords.isEmpty } ? "is set" : "has chords"). \(n) more \(what)\(fit.count == 1 ? "" : "s") can use it."
    }

    static func spelled(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        f.locale = Locale(identifier: "en_US")
        let word = f.string(from: NSNumber(value: n)) ?? "\(n)"
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    static func allVerses(_ names: [String]) -> Bool { names.allSatisfy { $0.lowercased().hasPrefix("verse") } }

    static func ask(_ chord: String, _ others: [String], in part: String) -> String {
        if others.isEmpty { return "Move \(chord) on the other lines too?" }
        return "Move \(chord) in the other \(allVerses(others + [part]) ? "verse" : "part")\(others.count == 1 ? "" : "s") too?"
    }
    static func sharing(_ others: [String], in part: String) -> String {
        if others.isEmpty { return "Other lines of \(part) use this pattern." }
        if others.count > 4 { return "\(spelled(others.count)) other \(allVerses(others + [part]) ? "verses" : "parts") use this pattern." }
        return "\(others.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))) use\(others.count == 1 ? "s" : "") this pattern."
    }
    static func everywhere(_ others: [String], in part: String) -> String {
        others.isEmpty ? "Every line" : allVerses(others + [part]) ? "Every verse" : "Every part"
    }

    // MARK: Moving

    private func move(_ l: ChordPart.Line, _ s: ChordPart.Spot, _ to: Int) -> String? {
        let now = text
        let next = moveChord(now, line: l.line, nth: s.id, to: to)
        guard next != now else { return nil }
        // moves on one line are one question, asked from where the line began
        let from = question?.line == l.line ? question : nil
        let first = from?.text ?? now, pattern = from.map { $0.pattern } ?? song["pattern"], depth = from?.depth ?? before.count
        remember()
        if next == first {
            save(next, pattern)
            question = nil
            return nil
        }
        // the move is kept here at once; the other parts wait for an answer
        save(next, keepJustHere(next, line: l.line, pattern: pattern))
        let part = songParts(now).first { $0.id == l.spot.part }?.name ?? ""
        question = spreadMove(before: first, after: next, line: l.line, pattern: pattern).map {
            Question(line: l.line, name: s.name, part: part, spread: $0, text: first, pattern: pattern, depth: depth)
        }
        return question.map { Self.ask($0.name, $0.spread.parts, in: part) + " The answers are at the bottom of the page." }
    }

    private func everyone(_ q: Question) {
        // one Undo takes back the move and everything that followed it
        if before.count > q.depth + 1 { before.removeSubrange((q.depth + 1)...) }
        save(q.spread.body, q.spread.pattern)
        question = nil
        tap(.medium)
        UIAccessibility.post(notification: .announcement, argument: "\(q.name) moved")
    }

    private func undo() {
        guard let was = before.popLast() else { return }
        store.editSong(id) { s in
            s["body"] = was.body
            s["spots"] = was.spots
            s["pattern"] = was.pattern
        }
        question = nil
        tap()
    }

    private func remember() { before.append(Was(body: song["body"], spots: song["spots"], pattern: song["pattern"])) }

    private func save(_ text: String, _ pattern: Json?) {
        store.editSong(id) { s in
            s["body"] = .string(text)
            s["pattern"] = pattern
            // chords the player placed are never lined up again by the lyrics lookup
            if s["spots"] != nil || s["ai"] == .string("chart") { s["spots"] = .string("mine") }
        }
    }

    #if DEBUG
    private func askForAPicture() {
        let f = fillRest(text, pattern: nil, from: 0, .lineByLine, to: [1, 3])
        save(f.body, f.pattern)
        let l = ChordPart.read(f.body)[0].lines[0]
        _ = move(l, l.words.flatMap { $0.chords }[1], l.words[2].pos)
    }
    #endif
}
