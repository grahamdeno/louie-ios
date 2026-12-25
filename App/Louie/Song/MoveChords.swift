import SwiftUI
import LouieEngine

/// Moves a song's chords along its words: hold a chord, slide, and it lands on a whole word.
/// The chord rides in a large tile above the finger, with the word it will land on, so nothing is hidden by a thumb.
struct MoveChordsView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    /// The sung line to open at, counted from the first.
    var start = 0
    @State private var before: [String] = []
    @State private var drag: Drag?
    @State private var places = Places()

    struct Drag: Equatable { var line: Int; var nth: Int; var name: String; var word: Int; var at: CGPoint; var from: CGPoint; var moved = false }

    /// Where each word is on the screen. Not published: it changes with every scroll.
    @MainActor final class Places { var words: [Int: [Int: CGRect]] = [:] }

    struct Word: Identifiable { let id: Int; let text: String; let pos: Int; var chords: [Spot] }
    struct Spot: Identifiable { let id: Int; let name: String }
    struct Line: Identifiable { let id: Int; let words: [Word] }

    private var body_: String { store.song(id)?["body"]?.stringValue ?? "" }

    var body: some View {
        let lines = Self.lines(body_)
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Text("Hold a chord, then slide. It lands on a whole word.").font(.sub).foregroundStyle(Color.ink2)
                        ForEach(lines) { l in row(l) }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).padding(.bottom, 80)
                }
                .scrollDisabled(drag != nil)
                .onAppear { if lines.indices.contains(start), start > 0 { proxy.scrollTo(lines[start].id, anchor: .center) } }
            }
            .background(Color.base)
            .navigationTitle("Move chords").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Undo", action: undo).disabled(before.isEmpty) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .overlay { if let d = drag { lens(d, lines) } }
        .interactiveDismissDisabled(drag != nil)
        .sensoryFeedback(.selection, trigger: drag?.word) { a, b in a != nil && b != nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: drag != nil) { _, on in on }
    }

    private func row(_ l: Line) -> some View {
        let mine = drag?.line == l.id
        return Flow(across: 9, down: 8) {
            ForEach(l.words) { w in
                let target = mine && drag?.word == w.id
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        ForEach(w.chords) { s in chip(l, w, s) }
                    }
                    .frame(minHeight: 44, alignment: .bottomLeading)
                    Text(w.text).font(.louie(.bold, 27, .title)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background { if target { RoundedRectangle(cornerRadius: 10).fill(Color.soon.opacity(0.2)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.soon, lineWidth: 2)) } }
                        .accessibilityHidden(true)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { r in places.words[l.id, default: [:]][w.id] = r }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card.opacity(mine ? 1 : 0), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .opacity(drag == nil || mine ? 1 : 0.4)
        .animation(.easeOut(duration: 0.2), value: mine)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l.words.map { $0.text }.joined(separator: " "))
        .id(l.id)
    }

    private func chip(_ l: Line, _ w: Word, _ s: Spot) -> some View {
        let held = drag?.line == l.id && drag?.nth == s.id
        return Text(s.name).font(.louie(.mono, 21, .title3)).foregroundStyle(Color.tealText).lineLimit(1).fixedSize()
            .padding(.horizontal, 5).frame(minWidth: 44, minHeight: 44, alignment: .leading)
            .opacity(held ? 0.25 : 1)
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.22).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                    .onChanged { v in
                        guard case .second(true, let d) = v, let d = d else { return }
                        var now = drag ?? Drag(line: l.id, nth: s.id, name: s.name, word: w.id, at: d.location, from: d.location)
                        now.at = d.location
                        // the chord stays put until the finger has clearly moved
                        if hypot(d.location.x - now.from.x, d.location.y - now.from.y) > 12 { now.moved = true }
                        if now.moved, let near = nearest(l.id, d.location) { now.word = near }
                        drag = now
                    }
                    .onEnded { _ in drop(l) }
            )
            .accessibilityElement()
            .accessibilityLabel("\(s.name), over \(w.text)")
            .accessibilityHint("Swipe up or down to move it to another word")
            .accessibilityIdentifier("chord-\(l.id)-\(s.id)")
            .accessibilityAdjustableAction { way in
                let to = way == .increment ? w.id + 1 : w.id - 1
                guard l.words.indices.contains(to) else { return }
                move(l.id, s.id, l.words[to])
                UIAccessibility.post(notification: .announcement, argument: "\(s.name), over \(l.words[to].text)")
            }
    }

    /// The tile above the finger. Near the top of the screen it goes to the side instead.
    private func lens(_ d: Drag, _ lines: [Line]) -> some View {
        let word = lines.first { $0.id == d.line }?.words.first { $0.id == d.word }?.text ?? ""
        return GeometryReader { g in
            let o = g.frame(in: .global).origin
            let x = d.at.x - o.x, y = d.at.y - o.y
            let high = y > 200
            VStack(spacing: 2) {
                Text(d.name).font(.custom(Face.title.rawValue, fixedSize: 58)).lineLimit(1).minimumScaleFactor(0.5)
                Text(word).font(.louie(.semibold, 18, .body)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(Color(Ink.pair(0x2A1E00, 0xFFFFFF)))
            .padding(.horizontal, 14).frame(minWidth: 118, maxWidth: 200, minHeight: 112)
            .background(Color.soon, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            .fixedSize()
            .position(x: high ? min(g.size.width - 84, max(84, x)) : (x < g.size.width / 2 ? g.size.width - 90 : 90), y: high ? y - 128 : max(70, y))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .allowsHitTesting(false).accessibilityHidden(true)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private func nearest(_ line: Int, _ p: CGPoint) -> Int? {
        places.words[line]?.min { far($0.value, p) < far($1.value, p) }?.key
    }
    private func far(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        let dx = max(0, r.minX - p.x, p.x - r.maxX), dy = max(0, r.minY - p.y, p.y - r.maxY)
        return dx + dy * 3 // a word on the same row of text wins
    }

    private func drop(_ l: Line) {
        guard let d = drag else { return }
        drag = nil
        guard d.moved, let w = l.words.first(where: { $0.id == d.word }), !w.chords.contains(where: { $0.id == d.nth }) else { return }
        move(d.line, d.nth, w)
        tap(.medium)
    }

    private func move(_ line: Int, _ nth: Int, _ w: Word) {
        let was = body_
        let next = moveChord(was, line: line, nth: nth, to: w.pos)
        guard next != was else { return }
        before.append(was)
        save(next)
    }

    private func undo() {
        guard let was = before.popLast() else { return }
        save(was)
        tap()
    }

    private func save(_ text: String) {
        places.words = [:]
        store.editSong(id) { s in
            s["body"] = .string(text)
            // chords the player placed are never lined up again by the lyrics lookup
            if s["spots"] != nil || s["ai"] == .string("chart") { s["spots"] = .string("mine") }
        }
    }

    /// The song's sung lines that have chords, cut into words. A chord belongs to the word it starts in or after.
    static func lines(_ body: String) -> [Line] {
        chordModel(body).compactMap { l in
            guard case .lyric(let i, _, _, let text, let chords) = l, !chords.isEmpty else { return nil }
            var words: [Word] = []
            var at = 0
            var part = ""
            var from = 0
            for c in text {
                if c.isWhitespace { if !part.isEmpty { words.append(Word(id: words.count, text: part, pos: from, chords: [])); part = "" } } else {
                    if part.isEmpty { from = at }
                    part.append(c)
                }
                at += c.utf16.count
            }
            if !part.isEmpty { words.append(Word(id: words.count, text: part, pos: from, chords: [])) }
            guard !words.isEmpty else { return nil }
            let order = chords.enumerated().sorted { ($0.element.pos, $0.offset) < ($1.element.pos, $1.offset) }
            for (n, c) in order.enumerated() {
                let w = words.lastIndex { $0.pos <= c.element.pos } ?? 0
                words[w].chords.append(Spot(id: n, name: c.element.chord))
            }
            return Line(id: i, words: words)
        }
    }
}

/// Lays words out like text, wrapping at the edge.
struct Flow: Layout {
    var across: CGFloat = 8
    var down: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        let p = place(w, subviews)
        return CGSize(width: w.isFinite ? w : p.width, height: p.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, at) in zip(subviews, place(b.width, subviews).points) { v.place(at: CGPoint(x: b.minX + at.x, y: b.minY + at.y), proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
    private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, most: CGFloat = 0
        var out: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + s.width > width { x = 0; y += row + down; row = 0 }
            out.append(CGPoint(x: x, y: y))
            x += s.width + across
            most = max(most, x - across)
            row = max(row, s.height)
        }
        return (out, most, y + row)
    }
}
