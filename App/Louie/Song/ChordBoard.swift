import SwiftUI
import LouieEngine

/// A song's parts with their chords, where a chord can be held and slid to another word.
/// The chord rides in a large tile above the finger, with the word it will land on, so nothing is hidden by a thumb.
struct ChordBoard<Side: View>: View {
    let intro: String
    let parts: [Part]
    /// The song's text, as `parts` was read from it.
    let text: String
    /// Lines whose chords are new: outlined, until they are kept.
    var fresh: Set<Int> = []
    /// Lines to mark as having no chords yet.
    var empty: Set<Int> = []
    /// Whether only the new chords can be moved.
    var freshOnly = false
    /// The chorded line to open at, counted from the first.
    var start = 0
    /// Moves a chord to a place in its line. Gives back anything VoiceOver should add.
    let move: (Line, Spot, Int) -> String?
    @ViewBuilder let side: (Part) -> Side
    @State private var drag: Drag?
    @State private var places = Places()
    @GestureState private var held = false
    @AccessibilityFocusState private var focus: String?

    typealias Part = ChordPart
    typealias Line = ChordPart.Line
    typealias Word = ChordPart.Word
    typealias Spot = ChordPart.Spot

    struct Drag: Equatable { var line: Int; var nth: Int; var name: String; var aim: Int; var word: Int; var at: CGPoint; var from: CGPoint; var moved = false }

    /// Where each word is on the screen. Not published: it changes with every scroll.
    @MainActor final class Places { var words: [Int: [Int: CGRect]] = [:] }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Text(intro).font(.sub).foregroundStyle(Color.ink2).padding(.horizontal, 8)
                    ForEach(parts) { p in
                        header(p)
                        if !p.folded { ForEach(p.lines) { l in row(l) } }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 12).padding(.bottom, 24)
            }
            .scrollDisabled(drag != nil)
            .onAppear {
                let chorded = parts.flatMap { $0.lines }.filter { $0.hasChords }
                if chorded.indices.contains(start), start > 0 { proxy.scrollTo(chorded[start].id, anchor: .center) }
            }
        }
        .background(Color.base)
        .overlay { if let d = drag { lens(d) } }
        // a hold that the phone cut short, by a call for one, lets go of the chord
        .onChange(of: held) { _, on in if !on { DispatchQueue.main.async { if !held { drag = nil } } } }
        .interactiveDismissDisabled(drag != nil)
        .sensoryFeedback(.selection, trigger: drag?.word) { a, b in a != nil && b != nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: drag != nil) { _, on in on }
    }

    private func header(_ p: Part) -> some View {
        HStack(alignment: .center) {
            Text(p.name.uppercased()).font(.label).kerning(1).foregroundStyle(Color.muted)
                .accessibilityLabel(p.name).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            side(p)
        }
        .padding(.horizontal, 8).padding(.top, 8)
    }

    private func row(_ l: Line) -> some View {
        let mine = drag?.line == l.id
        return Flow(across: 7, down: 6) {
            ForEach(l.words) { w in
                let target = mine && drag?.word == w.id
                VStack(alignment: .leading, spacing: 0) {
                    if !w.chords.isEmpty { HStack(spacing: 4) { ForEach(w.chords) { s in chip(l, w, s) } } }
                    Text(w.text).font(.louie(.bold, 22, .title2)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background { if target { RoundedRectangle(cornerRadius: 9).fill(Color.soon.opacity(0.2)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.soon, lineWidth: 2)) } }
                        .accessibilityHidden(l.hasChords)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { r in places.words[l.id, default: [:]][w.id] = r }
            }
            if empty.contains(l.id) {
                Text("No chords yet").font(.label).foregroundStyle(Color(red: 0.078, green: 0.07, blue: 0.063))
                    .padding(.horizontal, 9).padding(.vertical, 5).background(Color(Ink.lit), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card.opacity(mine ? 1 : 0), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .opacity(drag == nil || mine ? 1 : 0.4)
        .animation(.easeOut(duration: 0.2), value: mine)
        .modifier(Spoken(line: l, empty: empty.contains(l.id)))
        .id(l.id)
    }

    /// A line without chords is read as one; a line with chords holds them.
    private struct Spoken: ViewModifier {
        let line: Line
        let empty: Bool
        func body(content: Content) -> some View {
            let words = line.words.map { $0.text }.joined(separator: " ")
            if line.hasChords { content.accessibilityElement(children: .contain).accessibilityLabel(words) } else {
                content.accessibilityElement(children: .ignore).accessibilityLabel(empty ? "\(words). No chords yet" : words)
            }
        }
    }

    @ViewBuilder private func chip(_ l: Line, _ w: Word, _ s: Spot) -> some View {
        let holding = drag?.line == l.id && drag?.nth == s.id
        let new = fresh.contains(l.id)
        let face = Text(s.name).font(.louie(.mono, 19, .title3)).foregroundStyle(Color.tealText).lineLimit(1).fixedSize()
            .padding(.horizontal, new ? 6 : 0).padding(.vertical, new ? 1 : 0)
            .overlay { if new { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.tealText, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) } }
            .padding(.horizontal, 4).frame(minWidth: 44, minHeight: 44, alignment: .leading)
            .opacity(holding ? 0.25 : 1)
            .contentShape(Rectangle())
        let named = face.accessibilityElement()
            .accessibilityFocused($focus, equals: "\(l.id)-\(s.id)")
            .accessibilityLabel("\(new ? "New chord " : "")\(s.name), over \(w.text)")
            .accessibilityIdentifier("chord-\(l.line)-\(s.id)")
        if freshOnly && !new { named } else {
            named.gesture(slide(l, w, s))
                .accessibilityHint("Swipe up or down to move it to another word")
                .accessibilityAdjustableAction { way in step(l, w, s, way == .increment) }
        }
    }

    private func slide(_ l: Line, _ w: Word, _ s: Spot) -> some Gesture {
        LongPressGesture(minimumDuration: 0.22).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($held) { v, on, _ in if case .second(true, _) = v { on = true } }
            .onChanged { v in
                guard case .second(true, let d) = v, let d = d else { return }
                if let other = drag, other.line != l.id || other.nth != s.id { return }
                var now = drag ?? Drag(line: l.id, nth: s.id, name: s.name, aim: w.id, word: w.id, at: d.location, from: d.location)
                now.at = d.location
                // the chord stays put until the finger has clearly moved
                if hypot(d.location.x - now.from.x, d.location.y - now.from.y) > 12 { now.moved = true }
                if now.moved, let near = places.words[l.id].flatMap({ ChordPart.nearest(in: $0, to: d.location) }), near != now.aim {
                    now.aim = near
                    now.word = landing(l, s.id, near)?.word ?? w.id
                }
                drag = now
            }
            .onEnded { _ in if drag?.line == l.id, drag?.nth == s.id { drop(l) } }
    }

    private func step(_ l: Line, _ w: Word, _ s: Spot, _ on: Bool) {
        // a word whose place is taken is passed over
        let ahead = on ? Array(l.words.dropFirst(w.id + 1)) : Array(l.words.prefix(w.id).reversed())
        for to in ahead {
            guard let lands = landing(l, s.id, to.id), on ? lands.word > w.id : lands.word < w.id else { continue }
            let more = move(l, s, to.pos)
            UIAccessibility.post(notification: .announcement, argument: "\(s.name), over \(l.words[lands.word].text)" + (more.map { ". \($0)" } ?? ""))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focus = "\(l.id)-\(lands.nth)" }
            return
        }
        UIAccessibility.post(notification: .announcement, argument: "\(s.name) can't move further")
    }

    /// The tile above the finger. Near the top of the screen it goes to the side instead.
    private func lens(_ d: Drag) -> some View {
        let word = parts.flatMap { $0.lines }.first { $0.id == d.line }?.words.first { $0.id == d.word }?.text ?? ""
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

    private func drop(_ l: Line) {
        guard let d = drag else { return }
        drag = nil
        guard d.moved, let w = l.words.first(where: { $0.id == d.aim }), !w.chords.contains(where: { $0.id == d.nth }),
              let s = l.words.flatMap({ $0.chords }).first(where: { $0.id == d.nth }), landing(l, d.nth, w.id) != nil else { return }
        _ = move(l, s, w.pos)
        tap(.medium)
    }

    /// Where a chord really lands, and its number on the line then. Chords can't share a place, so a crowded line may
    /// push it along. Nil when it can't move there.
    private func landing(_ l: Line, _ nth: Int, _ to: Int) -> (word: Int, nth: Int)? {
        guard let next = movedChord(text, line: l.line, nth: nth, to: l.words[to].pos), next.body != text,
              let w = ChordPart.read(next.body).flatMap({ $0.lines }).first(where: { $0.id == l.id })?.words.first(where: { $0.chords.contains { $0.id == next.nth } }) else { return nil }
        return (min(w.id, l.words.count - 1), next.nth)
    }
}

/// A part of the song as the chord pages show it: its lines cut into words, each chord with the word it belongs to.
struct ChordPart: Identifiable, Equatable {
    struct Word: Identifiable, Equatable { let id: Int; let text: String; let pos: Int; var chords: [Spot] }
    struct Spot: Identifiable, Equatable { let id: Int; let name: String; let pos: Int }
    struct Line: Identifiable, Equatable {
        /// The part and the line in it, which stay the same when rows of chords are added.
        let spot: LineSpot
        /// The line's number in the song's text.
        let line: Int
        let words: [Word]
        var id: Int { spot.part * 100_000 + spot.line }
        var hasChords: Bool { words.contains { !$0.chords.isEmpty } }
    }
    let id: Int
    let name: String
    let lines: [Line]
    /// Only its name shows.
    var folded = false

    static func read(_ body: String, named: (String) -> String = { $0 }) -> [ChordPart] {
        songParts(body).map { p in
            ChordPart(id: p.id, name: p.name, lines: p.lines.enumerated().map { k, l in
                let sung = sungWords(l.text)
                var words = sung.enumerated().map { Word(id: $0.offset, text: $0.element.text, pos: $0.element.pos, chords: []) }
                for (n, c) in l.chords.enumerated() { if let w = wordUnder(c.pos, sung) { words[w].chords.append(Spot(id: n, name: named(c.chord), pos: c.pos)) } }
                return Line(spot: LineSpot(part: p.id, line: k), line: l.line, words: words)
            })
        }
    }

    static func nearest(in words: [Int: CGRect], to p: CGPoint) -> Int? {
        // a word without a chord is as tall to a finger as its neighbors with one, so a level slide goes from word to word
        let tall = words.mapValues { r in
            let top = words.values.filter { abs($0.maxY - r.maxY) < 2 }.map { $0.minY }.min() ?? r.minY
            return CGRect(x: r.minX, y: top, width: r.width, height: r.maxY - top)
        }
        return tall.min { far($0.value, p) < far($1.value, p) }?.key
    }
    private static func far(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        let dx = max(0, r.minX - p.x, p.x - r.maxX), dy = max(0, r.minY - p.y, p.y - r.maxY)
        return dx + dy * 3 // a word on the same row of text wins
    }
}

/// Lays words out like text, wrapping at the edge. The words of a row stand on one line, with room for chords only where there are some.
struct Flow: Layout {
    var across: CGFloat = 8
    var down: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        let p = place(w, subviews)
        return CGSize(width: w.isFinite ? w : p.width, height: p.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, at) in zip(subviews, place(b.width, subviews).points) { v.place(at: CGPoint(x: b.minX + at.x, y: b.minY + at.y), anchor: .bottomLeading, proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
    private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, most: CGFloat = 0
        var out: [CGPoint] = []
        var first = 0
        func stand() { for i in first..<out.count { out[i].y = y + row }; first = out.count }
        for v in views {
            let s = v.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + s.width > width { stand(); x = 0; y += row + down; row = 0 }
            out.append(CGPoint(x: x, y: y))
            x += s.width + across
            most = max(most, x - across)
            row = max(row, s.height)
        }
        stand()
        return (out, most, y + row)
    }
}
