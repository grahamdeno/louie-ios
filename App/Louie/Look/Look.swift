import SwiftUI
import UIKit

// The colors and type of the web app's Dark and Light looks (Road Ready), unchanged.

enum Ink {
    static func pair(_ dark: UInt32, _ light: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha)
        }
    }
    static let base = pair(0x141210, 0xF6EFE2)
    static let card = pair(0x1A1918, 0xFBF7EF)
    static let mesh = pair(0x2A2724, 0xE7E0D4)
    static let hairline = pair(0x46423C, 0xD3C8B6)
    static let text = pair(0xF6EEE0, 0x1E1914)
    static let text2 = pair(0xBEB4A4, 0x5C5248)
    static let muted = pair(0xABA294, 0x635A50)
    static let accent = pair(0x00C8B8, 0x065F5B)
    static let accentText = pair(0x20E0D0, 0x065F5B)
    static let onAccent = pair(0x082422, 0xFFFFFF)
    static let accentSoft = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0, green: 200 / 255, blue: 184 / 255, alpha: 0.16) : UIColor(red: 6 / 255, green: 95 / 255, blue: 91 / 255, alpha: 0.12) }
    static let good = pair(0xB8F34A, 0x0E7054)
    static let bad = pair(0xFF8A80, 0xBE1F35)
    static let lit = pair(0xFFD23F, 0xFFD23F)
    // the song page
    static let lyricNext = pair(0xC9C0B2, 0x3A332C)
    static let segment = pair(0x1A1918, 0xFBF7EF)
    static let segmentEdge = pair(0x38342F, 0xD3C8B6)
    static let segmentLip = pair(0xF6EEE0, 0x8C847A)
    static let tick = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 246 / 255, green: 238 / 255, blue: 224 / 255, alpha: 0.2) : UIColor(red: 30 / 255, green: 25 / 255, blue: 20 / 255, alpha: 0.18) }
    static let sweep = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 32 / 255, green: 224 / 255, blue: 208 / 255, alpha: 0.36) : UIColor(red: 6 / 255, green: 95 / 255, blue: 91 / 255, alpha: 0.22) }
}

extension Color {
    static let base = Color(Ink.base)
    static let card = Color(Ink.card)
    static let mesh = Color(Ink.mesh)
    static let hairline = Color(Ink.hairline)
    static let ink = Color(Ink.text)
    static let ink2 = Color(Ink.text2)
    static let muted = Color(Ink.muted)
    static let teal = Color(Ink.accent)
    static let tealText = Color(Ink.accentText)
    static let onTeal = Color(Ink.onAccent)
    static let tealSoft = Color(Ink.accentSoft)
    static let good = Color(Ink.good)
    static let bad = Color(Ink.bad)
}

enum Face: String {
    case title = "Sora-Bold", heading = "Sora-SemiBold"
    case text = "Inter-Regular", medium = "Inter-Medium", semibold = "Inter-SemiBold", bold = "Inter-Bold"
    case mono = "IBMPlexMono-SmBld"

    func ui(_ size: CGFloat, _ style: UIFont.TextStyle = .body, max: CGFloat? = nil) -> UIFont {
        let f = UIFont(name: rawValue, size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        let m = UIFontMetrics(forTextStyle: style)
        return max.map { m.scaledFont(for: f, maximumPointSize: $0) } ?? m.scaledFont(for: f)
    }
}

extension Font {
    static func louie(_ face: Face, _ size: CGFloat, _ style: Font.TextStyle = .body) -> Font { .custom(face.rawValue, size: size, relativeTo: style) }
    static let bigTitle = louie(.title, 34, .largeTitle)
    static let sheetTitle = louie(.title, 22, .title2)
    static let row = louie(.semibold, 17)
    static let sub = louie(.medium, 14, .subheadline)
    static let label = louie(.semibold, 13, .footnote)
}

/// The grained background of every page but the song page.
struct Grain: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color.base
            Image(scheme == .dark ? "tolex-dark" : "tolex-light").resizable(resizingMode: .tile)
                .overlay(scheme == .dark ? Color.black.opacity(0.45) : Color.clear)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct Plate: ViewModifier {
    var corner: CGFloat = 14
    func body(content: Content) -> some View {
        content.background(Color.card, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1))
    }
}

/// Controls that float over the page: Liquid Glass where the phone has it.
struct Glass: ViewModifier {
    var corner: CGFloat = 26
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(Color.card.opacity(0.55)), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape).background(Color.card.opacity(0.85), in: shape).overlay(shape.strokeBorder(Color.hairline, lineWidth: 1))
        }
    }
}

struct FilledButton: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.row).foregroundStyle(Color.onTeal)
            .frame(maxWidth: .infinity, minHeight: 50).padding(.horizontal, 12)
            .background(Color.teal, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(!on ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.row).foregroundStyle(Color.ink)
            .frame(maxWidth: .infinity, minHeight: 50).padding(.horizontal, 12)
            .modifier(Plate())
            .opacity(!on ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// A round 44 point button with a picture.
struct RoundIcon: View {
    let name: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.ink)
                .frame(width: 44, height: 44).modifier(Plate(corner: 12))
        }
        .accessibilityLabel(label)
    }
}

/// A minus and a plus around a value.
struct MinusPlus: View {
    let name: String
    let value: String
    let less: () -> Void
    let more: () -> Void
    var body: some View {
        HStack(spacing: 4) {
            Button(action: less) { Image(systemName: "minus").frame(width: 44, height: 44) }
            Text(value).font(.row.monospacedDigit()).frame(minWidth: 58)
            Button(action: more) { Image(systemName: "plus").frame(width: 44, height: 44) }
        }
        .foregroundStyle(Color.ink)
        .buttonStyle(.borderless)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { $0 == .increment ? more() : less() }
        .accessibilityIdentifier(name)
    }
}

func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) { UIImpactFeedbackGenerator(style: style).impactOccurred() }

func clockText(_ seconds: Double) -> String {
    let s = Int(max(0, min(86_400, seconds.isFinite ? seconds : 0)).rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
}

extension Color {
    /// What comes next, always beside a word or a ring, never by color alone.
    static let soon = Color(Ink.pair(0xFFD23F, 0x8A5200))
    /// The amber of a stage light.
    static let stage = Color(red: 1, green: 0.74, blue: 0.36)
}

func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }
