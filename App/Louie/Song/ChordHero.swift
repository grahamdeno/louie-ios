import SwiftUI
import LouieEngine

/// The chord being played and the one after it. Kept apart from the page, since it changes on every frame.
@MainActor
final class HeroModel: ObservableObject {
    @Published fileprivate(set) var now = ""
    @Published fileprivate(set) var next = ""
    /// How far through the chord the song is, in steps of a hundredth.
    @Published fileprivate(set) var share = 0.0
    @Published fileprivate(set) var songShare = 0.0

    func show(_ p: SongPlace, _ chords: [SheetChord]) {
        let a = chords.indices.contains(p.chord) ? chords[p.chord].name : now
        let b = chords.indices.contains(p.next) ? chords[p.next].name : ""
        if a != now { now = a }
        if b != next { next = b }
        let s = (p.chordShare * 100).rounded() / 100
        if s != share { share = s }
        let t = (p.songShare * 500).rounded() / 500
        if t != songShare { songShare = t }
    }
}

extension Color {
    /// What comes next, always beside a word or a ring, never by color alone.
    static let soon = Color(Ink.pair(0xFFD23F, 0x8A5200))
    /// The amber of a stage light.
    static let stage = Color(red: 1, green: 0.74, blue: 0.36)
}

/// While a song plays: the chord to hold now, large enough to read from a music stand, and the one to get ready for.
struct ChordHero: View {
    @ObservedObject var model: HeroModel
    let counting: Int?
    let small: Bool
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: small ? 2 : 8) {
                Text(counting.map { "\($0)" } ?? model.now)
                    .font(.custom(Face.title.rawValue, fixedSize: small ? 46 : 78)).foregroundStyle(counting == nil ? Color.tealText : Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.4).contentTransition(calm ? .identity : .interpolate)
                    .accessibilityHidden(true)
                if counting != nil {
                    Text("First chord: \(model.now)").font(.louie(.semibold, 17)).foregroundStyle(Color.ink2)
                } else if !model.next.isEmpty {
                    HStack(spacing: 9) {
                        Countdown(share: model.share).frame(width: 22, height: 22)
                        Text("then").font(.louie(.medium, 17)).foregroundStyle(Color.ink2)
                        Text(model.next).font(.louie(.title, 22, .title2)).foregroundStyle(Color.soon).lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LiveChord(name: model.now, next: counting == nil && model.share > 0.55 ? model.next : "")
                .frame(width: small ? 84 : 158, height: small ? 92 : 172)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(counting.map { "Count in, \($0)" } ?? "Now \(model.now)\(model.next.isEmpty ? "" : ", then \(model.next)")")
        .accessibilityIdentifier("chord-now")
    }
}

/// A ring that empties as the chord runs out.
private struct Countdown: View {
    let share: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.hairline, lineWidth: 3)
            Circle().trim(from: 0, to: max(0, 1 - share)).stroke(Color.soon, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

/// A chord's fingers on the neck. Each finger glides to its place in the next chord,
/// and rings show where the fingers go just before the change.
struct LiveChord: View {
    let name: String
    let next: String
    @Environment(\.accessibilityReduceMotion) private var calm

    struct Dot: Identifiable, Equatable { let id: String; let from: Int; let to: Int; let row: Int; let finger: Int }

    /// The fingers of a chord, named so that the same finger can be followed from one chord to the next.
    static func dots(_ s: LouieEngine.Shape) -> [Dot] {
        var out: [Dot] = []
        var used: [Int: Int] = [:]
        if let b = s.barre {
            let low = min(b.from, b.to), high = max(b.from, b.to)
            var f = 1
            for i in low...high where s.frets.indices.contains(i) && s.frets[i] == b.fret { f = s.fingers[i]; break }
            out.append(Dot(id: "finger \(f)", from: low, to: high, row: b.fret - s.base, finger: f))
            used[f] = 1
        }
        for i in s.frets.indices where s.frets[i] > 0 {
            if let b = s.barre, s.frets[i] == b.fret, (min(b.from, b.to)...max(b.from, b.to)).contains(i) { continue }
            let f = s.fingers[i]
            let n = used[f, default: 0]
            used[f] = n + 1
            out.append(Dot(id: n == 0 && f > 0 ? "finger \(f)" : "string \(i)", from: i, to: i, row: s.frets[i] - s.base, finger: f))
        }
        return out
    }

    private func spread(_ d: Dot, _ dx: CGFloat) -> CGFloat { dx * CGFloat(d.to - d.from) }
    private func middle(_ d: Dot, _ left: CGFloat, _ top: CGFloat, _ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
        CGPoint(x: left + dx * CGFloat(d.from + d.to) / 2, y: top + dy * (CGFloat(d.row) + 0.5))
    }
    private func finger(_ d: Dot, _ r: CGFloat) -> some View {
        Capsule().fill(Color.tealText).overlay {
            if d.finger > 0 { Text("\(d.finger)").font(.system(size: r * 1.15, weight: .heavy)).foregroundStyle(Color.onTeal) }
        }
    }

    var body: some View {
        GeometryReader { g in
            let shape = chordShape(name)
            let ahead = next.isEmpty ? nil : chordShape(next)
            let dx = g.size.width / 6.4
            let left = dx * 0.7
            let top = g.size.height * 0.13
            let dy = (g.size.height - top - 4) / 4
            let r = min(dx, dy) * 0.42
            ZStack(alignment: .topLeading) {
                Canvas { c, _ in
                    for f in 0...4 {
                        var p = Path()
                        p.move(to: CGPoint(x: left, y: top + dy * CGFloat(f))); p.addLine(to: CGPoint(x: left + dx * 5, y: top + dy * CGFloat(f)))
                        let nut = f == 0 && (shape?.base ?? 1) == 1
                        c.stroke(p, with: .color(nut ? .ink : .muted.opacity(0.5)), style: StrokeStyle(lineWidth: nut ? 5 : 1.5, lineCap: .round))
                    }
                    for s in 0..<6 {
                        var p = Path()
                        p.move(to: CGPoint(x: left + dx * CGFloat(s), y: top)); p.addLine(to: CGPoint(x: left + dx * CGFloat(s), y: top + dy * 4))
                        c.stroke(p, with: .color(.muted), lineWidth: 2.8 - CGFloat(s) * 0.34) // low strings are thicker
                    }
                    if let s = shape {
                        for i in 0..<6 where s.frets[i] <= 0 {
                            c.draw(Text(s.frets[i] < 0 ? "\u{00D7}" : "\u{25CB}").font(.system(size: r * 1.25, weight: .bold)).foregroundStyle(Color.ink2), at: CGPoint(x: left + dx * CGFloat(i), y: top * 0.42))
                        }
                        if s.base > 1 { c.draw(Text("\(s.base)").font(.system(size: r * 1.2, weight: .bold)).foregroundStyle(Color.ink2), at: CGPoint(x: left + dx * 5.5, y: top + dy / 2)) }
                    }
                }
                // drawn on the neck as it is now, so only when both chords sit at the same frets
                if let n = ahead, n.base == shape?.base {
                    ForEach(Self.dots(n)) { d in
                        Capsule().strokeBorder(Color.soon, lineWidth: 2.5)
                            .frame(width: spread(d, dx) + r * 2 + 5, height: r * 2 + 5)
                            .position(middle(d, left, top, dx, dy))
                    }
                    .transition(calm ? .identity : .opacity)
                }
                if let s = shape {
                    ForEach(Self.dots(s)) { d in
                        finger(d, r)
                            .frame(width: spread(d, dx) + r * 2, height: r * 2)
                            .position(middle(d, left, top, dx, dy))
                            .transition(calm ? .identity : .scale(scale: 0.3).combined(with: .opacity))
                    }
                }
            }
            .animation(calm ? nil : .snappy(duration: 0.28), value: name)
            .animation(calm ? nil : .easeInOut(duration: 0.25), value: next)
        }
        .accessibilityHidden(true)
    }
}
