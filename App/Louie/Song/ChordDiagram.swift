import SwiftUI
import LouieEngine

/// A chord's fingering, drawn as the web app draws it: six strings, dots with finger numbers, O and X above the nut.
struct ChordDiagram: View {
    let name: String
    var body: some View {
        Canvas { g, size in
            guard let c = chordShape(name) else { return }
            let k = size.width / 52
            func x(_ s: Int) -> CGFloat { (9 + CGFloat(s) * 7.2) * k }
            let top: CGFloat = 10, fret: CGFloat = 10
            func y(_ f: Int) -> CGFloat { (top + (CGFloat(f - c.base) + 0.5) * fret) * k }
            let wire = GraphicsContext.Shading.color(.muted.opacity(0.7))
            for f in 0...4 {
                var p = Path()
                p.move(to: CGPoint(x: x(0), y: (top + CGFloat(f) * fret) * k)); p.addLine(to: CGPoint(x: x(5), y: (top + CGFloat(f) * fret) * k))
                g.stroke(p, with: f == 0 && c.base == 1 ? .color(.ink) : wire, lineWidth: (f == 0 && c.base == 1 ? 2.2 : 0.7) * k)
            }
            for s in 0..<6 {
                var p = Path()
                p.move(to: CGPoint(x: x(s), y: top * k)); p.addLine(to: CGPoint(x: x(s), y: (top + 4 * fret) * k))
                g.stroke(p, with: wire, lineWidth: 0.7 * k)
                if c.frets[s] <= 0 {
                    g.draw(Text(c.frets[s] < 0 ? "\u{00D7}" : "\u{25CB}").font(.system(size: 7 * k, weight: .bold)).foregroundStyle(Color.ink2), at: CGPoint(x: x(s), y: 5 * k))
                }
            }
            if let b = c.barre {
                let r = CGRect(x: x(b.from) - 3.6 * k, y: y(b.fret) - 3.6 * k, width: x(b.to) - x(b.from) + 7.2 * k, height: 7.2 * k)
                g.fill(Path(roundedRect: r, cornerRadius: 3.6 * k), with: .color(.tealText))
            }
            for s in 0..<6 where c.frets[s] > 0 {
                let at = CGPoint(x: x(s), y: y(c.frets[s]))
                g.fill(Path(ellipseIn: CGRect(x: at.x - 3.6 * k, y: at.y - 3.6 * k, width: 7.2 * k, height: 7.2 * k)), with: .color(.tealText))
                if c.fingers[s] > 0 {
                    g.draw(Text("\(c.fingers[s])").font(.system(size: 5.6 * k, weight: .bold)).foregroundStyle(Color.onTeal), at: at)
                }
            }
            if c.base > 1 { g.draw(Text("\(c.base)").font(.system(size: 6.5 * k, weight: .semibold)).foregroundStyle(Color.ink2), at: CGPoint(x: 49 * k, y: y(c.base))) }
        }
        .aspectRatio(52 / 54, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        guard let c = chordShape(name) else { return name }
        let strings = ["low E", "A", "D", "G", "B", "high E"]
        return "\(name). " + (0..<6).map { "\(strings[$0]) \(c.frets[$0] < 0 ? "not played" : c.frets[$0] == 0 ? "open" : "fret \(c.frets[$0])")" }.joined(separator: ", ")
    }
}

struct ChordCard: View {
    let name: String
    var body: some View {
        VStack(spacing: 6) {
            Text(name).font(.custom(Face.heading.rawValue, size: 16, relativeTo: .callout)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6)
            ChordDiagram(name: name).frame(width: 46)
        }
        .padding(8).frame(width: 68).modifier(Plate(corner: 8))
        .accessibilityElement(children: .combine)
    }
}
