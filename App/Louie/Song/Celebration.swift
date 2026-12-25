import SwiftUI
import LouieEngine

/// The end of a song: the stage light comes up and Louie celebrates. The next song is one tap away.
struct Celebration: View {
    let title: String
    let times: Int
    let next: String?
    let playNext: () -> Void
    let again: () -> Void
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var type
    @State private var lit = false
    @State private var landed = false
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.base.ignoresSafeArea()
            Image("tolex-dark").resizable(resizingMode: .tile).opacity(0.5).ignoresSafeArea()
            StageLight().opacity(lit ? 1 : 0).ignoresSafeArea()
            if landed && !calm { Sparks().ignoresSafeArea().allowsHitTesting(false) }
            VStack(spacing: 0) {
                HStack { Spacer(); Button("Done", action: done).font(.row).frame(minWidth: 60, minHeight: 44).accessibilityIdentifier("celebration-done") }
                ScrollView {
                    VStack(spacing: 14) {
                        Image(times % 2 == 1 ? "louie-horns" : "louie-cheer").resizable().scaledToFit()
                            .frame(maxWidth: type.isAccessibilitySize ? 170 : 310)
                            .shadow(color: .black.opacity(0.55), radius: 18, y: 20)
                            .scaleEffect(landed || calm ? 1 : 0.55, anchor: .bottom)
                            .offset(y: landed || calm ? 0 : 60)
                            .opacity(landed ? 1 : 0)
                            .accessibilityHidden(true)
                        VStack(spacing: 10) {
                            Text(times <= 1 ? "Your first time through" : "You played it through").font(.louie(.title, 32, .largeTitle)).foregroundStyle(Color.ink)
                            Text(times <= 1 ? title : "\(title), \(times) times now").font(.louie(.medium, 18)).foregroundStyle(Color.ink2)
                        }
                        .multilineTextAlignment(.center).padding(.top, 16)
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
                        .accessibilityIdentifier("celebration")
                    }
                    .frame(maxWidth: .infinity).padding(.top, type.isAccessibilitySize ? 8 : 70)
                }
                .scrollBounceBehavior(.basedOnSize)
                VStack(spacing: 4) {
                    if let n = next {
                        Button(action: playNext) { Label("Next: \(n)", systemImage: "play.fill").lineLimit(2) }.buttonStyle(FilledButton())
                        Button("Play it again", action: again).font(.row).foregroundStyle(Color.tealText).frame(maxWidth: .infinity, minHeight: 50)
                    } else {
                        Button(action: again) { Label("Play it again", systemImage: "play.fill") }.buttonStyle(FilledButton())
                    }
                }
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 24)
        }
        .environment(\.colorScheme, .dark) // a stage is dark in either look
        .accessibilityAddTraits(.isModal)
        .onAppear {
            withAnimation(.easeOut(duration: calm ? 0.2 : 0.5)) { lit = true }
            withAnimation(calm ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.55).delay(0.2)) { landed = true }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { focused = true }
        }
    }
}

/// One amber light from above, and its pool on the floor.
struct StageLight: View {
    var body: some View {
        Canvas { c, s in
            var beam = Path()
            beam.move(to: CGPoint(x: s.width * 0.44, y: -20)); beam.addLine(to: CGPoint(x: s.width * 0.56, y: -20))
            beam.addLine(to: CGPoint(x: s.width * 0.98, y: s.height * 0.62)); beam.addLine(to: CGPoint(x: s.width * 0.02, y: s.height * 0.62))
            c.drawLayer { l in
                l.addFilter(.blur(radius: 26))
                l.fill(beam, with: .linearGradient(Gradient(colors: [.stage.opacity(0.5), .stage.opacity(0.06)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height * 0.62)))
            }
            let pool = CGRect(x: -s.width * 0.1, y: s.height * 0.48, width: s.width * 1.2, height: s.height * 0.22)
            c.fill(Path(ellipseIn: pool), with: .radialGradient(Gradient(colors: [.stage.opacity(0.42), .clear]), center: CGPoint(x: pool.midX, y: pool.midY), startRadius: 0, endRadius: s.width * 0.55))
        }
        .accessibilityHidden(true)
    }
}

/// A short burst of warm sparks. It ends by itself.
private struct Sparks: View {
    @State private var start = Date()
    @State private var over = false
    var body: some View {
        TimelineView(.animation(paused: over)) { t in
            Canvas { c, s in
                let age = t.date.timeIntervalSince(start)
                guard age < 2.4 else { return }
                for i in 0..<44 {
                    let a = Double(i) * 2.399 // even all around
                    let speed = 130 + Double((i * 37) % 100) * 2.1
                    let x = s.width / 2 + cos(a) * speed * age * 0.8
                    let y = s.height * 0.36 + sin(a) * speed * age * 0.7 + 190 * age * age
                    let life = max(0, 1 - age / (1.4 + Double(i % 5) * 0.2))
                    let r = (1.6 + Double(i % 4)) * life
                    c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color((i % 3 == 0 ? Color.white : Color.stage).opacity(life)))
                }
            }
        }
        .accessibilityHidden(true)
        .task { try? await Task.sleep(for: .seconds(2.5)); over = true }
    }
}
