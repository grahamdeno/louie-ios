import SwiftUI
import LouieEngine

/// Fill the rest: choose the part to copy from and the parts to fill, look it over, then keep it. Nothing is saved until then.
struct FillRestView: View {
    @Environment(\.dismiss) private var dismiss
    let text: String
    let pattern: Json?
    let named: (String) -> String
    let keep: (Filled) -> Void

    @State private var parts: [SongPart]
    @State private var from: Int
    @State private var same: Bool
    @State private var line: Int
    @State private var chosen: Set<Int>
    @State private var checking = false

    init(text: String, pattern: Json?, named: @escaping (String) -> String, keep: @escaping (Filled) -> Void) {
        (self.text, self.pattern, self.named, self.keep) = (text, pattern, named, keep)
        let parts = songParts(text)
        let first = Self.best(parts)
        let same = first.map(Self.oneLine) ?? false
        _parts = State(initialValue: parts)
        _from = State(initialValue: first?.id ?? 0)
        _same = State(initialValue: same)
        _line = State(initialValue: first.map(Self.firstLine) ?? 0)
        _chosen = State(initialValue: first.map { Self.usual(parts, $0) } ?? [])
    }

    /// The part to copy from unless the player picks another: the first with a chord on every line, or else the first with any.
    static func best(_ parts: [SongPart]) -> SongPart? {
        parts.first { $0.lines.allSatisfy { !$0.chords.isEmpty } } ?? parts.first { $0.hasChords }
    }
    /// A part with chords on only one of its lines is most likely one pattern for every line.
    static func oneLine(_ p: SongPart) -> Bool { p.lines.count > 1 && p.lines.filter { !$0.chords.isEmpty }.count == 1 }
    static func firstLine(_ p: SongPart) -> Int { p.lines.firstIndex { !$0.chords.isEmpty } ?? 0 }
    /// The parts that start out chosen. The one the chords come from is among them for its own empty lines.
    static func usual(_ parts: [SongPart], _ from: SongPart) -> Set<Int> {
        Set(parts.filter { $0.id == from.id ? hasRoom($0) : partFit($0, like: from).on }.map { $0.id })
    }
    static func hasRoom(_ p: SongPart) -> Bool { p.lines.contains { $0.chords.isEmpty } }

    private var way: FillWay { same ? .sameEveryLine(line) : .lineByLine }
    private var source: SongPart? { parts.indices.contains(from) ? parts[from] : nil }
    /// The parts that can be filled. The one the chords come from is there only for its empty lines.
    private var others: [SongPart] { parts.filter { p in p.id == from ? same && Self.hasRoom(p) : true } }
    private var targets: Set<Int> { chosen.intersection(others.map { $0.id }) }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let s = source {
                    VStack(alignment: .leading, spacing: 10) {
                        title("Copy the chords from")
                        fromCard(s)
                        title("How it repeats").padding(.top, 10)
                        ways
                        title("Fill these").padding(.top, 10)
                        fillCard(s)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }
            }
            .background(Color.base)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Show me") { checking = true }.buttonStyle(FilledButton()).disabled(targets.isEmpty).accessibilityIdentifier("show-me")
                    .padding(.horizontal, 16).padding(.vertical, 10).background { Color.base.ignoresSafeArea(edges: .bottom) }
            }
            .navigationTitle("Fill the rest").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(isPresented: $checking) {
                CheckFillView(text: text, pattern: pattern, named: named, from: from, way: way, targets: targets, names: Dictionary(uniqueKeysWithValues: parts.map { ($0.id, $0.name) })) { f in
                    keep(f)
                    dismiss()
                }
            }
        }
        #if DEBUG
        .onAppear { if Demo.flag("-check") { checking = true } }
        #endif
    }

    private func title(_ t: String) -> some View {
        Text(t).font(.louie(.semibold, 14, .subheadline)).foregroundStyle(Color.ink2).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
    }

    private func fromCard(_ s: SongPart) -> some View {
        let chords = (same ? [s.lines[line]] : s.lines).flatMap { $0.chords.map { named($0.chord) } }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let more = parts.filter { $0.hasChords }
        let lines = s.lines.indices.filter { !s.lines[$0].chords.isEmpty }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(s.name).font(.row).foregroundStyle(Color.ink)
                Spacer()
                if more.count > 1 {
                    Menu("Change") {
                        Picker("Copy from", selection: Binding(get: { from }, set: pick)) { ForEach(more) { Text($0.name).tag($0.id) } }
                    }
                    .font(.row).foregroundStyle(Color.tealText).frame(minWidth: 44, minHeight: 44).accessibilityLabel("Change the part to copy from")
                }
            }
            .frame(minHeight: 44)
            if same {
                let words = s.lines[line].text.trimmingCharacters(in: .whitespaces)
                if lines.count > 1 {
                    Menu {
                        Picker("Line", selection: $line) { ForEach(lines, id: \.self) { Text(s.lines[$0].text.trimmingCharacters(in: .whitespaces)).tag($0) } }
                    } label: {
                        HStack { Text(words).multilineTextAlignment(.leading); Spacer(); Image(systemName: "chevron.up.chevron.down") }.font(.sub).foregroundStyle(Color.tealText).frame(minHeight: 44)
                    }
                    .accessibilityLabel("Line to copy: \(words)")
                } else { Text(words).font(.sub).foregroundStyle(Color.ink2) }
            }
            Flow(across: 8, down: 8) {
                ForEach(chords, id: \.self) { c in
                    Text(c).font(.louie(.mono, 18, .title3)).foregroundStyle(Color.tealText).padding(.horizontal, 13).padding(.vertical, 7).background(Color.mesh, in: RoundedRectangle(cornerRadius: 9))
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Chords: \(chords.joined(separator: ", "))")
        }
        .padding(.horizontal, 16).padding(.vertical, 10).modifier(Plate(corner: 16))
    }

    private func pick(_ id: Int) {
        from = id
        line = Self.firstLine(parts[id])
        same = Self.oneLine(parts[id])
        chosen = Self.usual(parts, parts[id])
    }

    private var ways: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { wayButton("Line by line", !same) { same = false }; wayButton("Same every line", same) { same = true } }
            VStack(spacing: 0) { wayButton("Line by line", !same, wraps: true) { same = false }; wayButton("Same every line", same, wraps: true) { same = true } }
        }
        .padding(3).background(Color.mesh, in: RoundedRectangle(cornerRadius: 14))
    }
    private func wayButton(_ name: String, _ on: Bool, wraps: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button { act(); tap() } label: {
            Text(name).font(.louie(.semibold, 16)).foregroundStyle(on ? Color.base : Color.ink).multilineTextAlignment(.center).fixedSize(horizontal: !wraps, vertical: true)
                .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Color.ink : .clear, in: RoundedRectangle(cornerRadius: 11)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func fillCard(_ s: SongPart) -> some View {
        VStack(spacing: 0) {
            ForEach(others) { p in
                let on = chosen.contains(p.id)
                Button { if on { chosen.remove(p.id) } else { chosen.insert(p.id) }; tap() } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.name).font(.row).foregroundStyle(Color.ink)
                            Text(Self.about(p, like: s, on: on, same: same)).font(.sub).foregroundStyle(Color.ink2)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 25)).foregroundStyle(on ? Color.tealText : Color.muted)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 62).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("fill-\(p.id)")
                if p.id != others.last?.id { Color.hairline.frame(height: 1) }
            }
            if others.isEmpty { Text("There are no other parts to fill.").font(.sub).foregroundStyle(Color.ink2).padding(16).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .modifier(Plate(corner: 16))
    }

    /// The line under a part's name: how it compares, and why it is off.
    static func about(_ p: SongPart, like s: SongPart, on: Bool, same: Bool) -> String {
        if p.id == s.id {
            let n = p.lines.filter { $0.chords.isEmpty }.count
            return n == 1 ? "Its one line without chords" : "Its \(n) lines without chords"
        }
        let f = partFit(p, like: s)
        if f.hasChords { return on ? "Its chords will be replaced" : "Has chords already, so it is off" }
        if !f.alike && !on { return "Looks different, so it is off" }
        let n = p.lines.count, lines = "\(n) line\(n == 1 ? "" : "s")"
        if same { return lines }
        if f.more == 0 { return "\(lines), same as \(s.name)" }
        let k = abs(f.more), count = MoveChordsView.spelled(k)
        return f.more > 0 ? "\(count) extra line\(k == 1 ? "" : "s"), left for you" : "\(count) line\(k == 1 ? "" : "s") shorter than \(s.name)"
    }
}

/// The filled parts, before anything is saved. New chords are outlined and can be slid, and any part can be skipped.
private struct CheckFillView: View {
    @Environment(\.dismiss) private var dismiss
    let text: String
    let pattern: Json?
    let named: (String) -> String
    let from: Int
    let way: FillWay
    let targets: Set<Int>
    let names: [Int: String]
    let keep: (Filled) -> Void
    @State private var skipped: Set<Int> = []
    @State private var slid: [LineSpot: [ChordSpot]] = [:]
    @State private var shown: (filled: Filled, parts: [ChordPart])?

    var body: some View {
        let left = targets.subtracting(skipped)
        VStack(spacing: 0) {
            if let s = shown {
                let lines = s.parts.flatMap { $0.lines }
                ChordBoard(intro: "New chords are outlined. Hold one to slide it.", parts: s.parts, text: s.filled.body,
                           fresh: Set(lines.filter { s.filled.fresh.contains($0.spot) }.map { $0.id }),
                           empty: Set(lines.filter { s.filled.empty.contains($0.spot) }.map { $0.id }), freshOnly: true, move: slide) { p in
                    Button { if p.folded { skipped.remove(p.id) } else { skipped.insert(p.id) }; tap(); work() } label: {
                        Text(p.folded ? "Skipped. Use it" : "Skip").font(.louie(.semibold, 15, .subheadline)).foregroundStyle(Color.tealText).frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                    .accessibilityLabel(p.folded ? "\(p.name) is skipped. Use it" : "Skip \(p.name)").accessibilityIdentifier("skip-\(p.id)")
                }
            } else { Color.base }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                Button(Self.keepName(left.sorted().map { names[$0] ?? "" })) { if let f = shown?.filled { keep(f) } }
                    .buttonStyle(FilledButton()).disabled(left.isEmpty || shown?.filled.fresh.isEmpty != false).accessibilityIdentifier("keep")
                Text("Undo takes all of it back.").font(.sub).foregroundStyle(Color.ink2)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            .background { Color.card.ignoresSafeArea(edges: .bottom).overlay(alignment: .top) { Color.hairline.frame(height: 1) } }
        }
        .navigationTitle("Check it").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .onAppear { if shown == nil { work() } }
    }

    private func work() {
        let f = fillRest(text, pattern: pattern, from: from, way, to: targets.subtracting(skipped), slid: slid)
        let parts = ChordPart.read(f.body, named: named).filter { targets.contains($0.id) }.map { p in
            var p = p
            p.folded = skipped.contains(p.id)
            return p
        }
        shown = (f, parts)
    }

    private func slide(_ l: ChordPart.Line, _ s: ChordPart.Spot, _ to: Int) -> String? {
        guard let f = shown?.filled else { return nil }
        let next = moveChord(f.body, line: l.line, nth: s.id, to: to)
        let parts = songParts(next)
        guard next != f.body, parts.indices.contains(l.spot.part), parts[l.spot.part].lines.indices.contains(l.spot.line) else { return nil }
        slid[l.spot] = parts[l.spot.part].lines[l.spot.line].chords
        work()
        return nil
    }

    static func keepName(_ names: [String]) -> String {
        let verses = MoveChordsView.allVerses(names)
        switch names.count {
        case 0: return "Nothing to keep"
        case 1: return "Keep \(names[0])"
        case 2: return verses ? "Keep both verses" : "Keep both parts"
        default: return "Keep all \(names.count) \(verses ? "verses" : "parts")"
        }
    }
}
