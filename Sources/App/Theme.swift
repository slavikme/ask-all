import SwiftUI

enum Theme {
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }

    static let card = dynamic(light: NSColor(white: 1, alpha: 0.86), dark: NSColor(white: 0.13, alpha: 0.88))
    static let well = dynamic(light: NSColor(white: 0, alpha: 0.045), dark: NSColor(white: 1, alpha: 0.07))
    static let line = dynamic(light: NSColor(white: 0, alpha: 0.10), dark: NSColor(white: 1, alpha: 0.13))
    static let code = dynamic(light: NSColor(red: 0.955, green: 0.957, blue: 0.97, alpha: 1), dark: NSColor(red: 0.085, green: 0.09, blue: 0.105, alpha: 1))
    /// A thin veil over the glass, so text stays readable over any wallpaper.
    static let veil = dynamic(light: NSColor(white: 1, alpha: 0.38), dark: NSColor(white: 0.08, alpha: 0.42))
    static let shine = LinearGradient(
        stops: [.init(color: glint, location: 0), .init(color: glint.opacity(0.15), location: 0.45), .init(color: glint.opacity(0.55), location: 1)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let glint = dynamic(light: NSColor(white: 1, alpha: 0.95), dark: NSColor(white: 1, alpha: 0.38))
    static let ink = dynamic(light: NSColor(white: 0.08, alpha: 1), dark: NSColor(white: 0.97, alpha: 1))
    static let onInk = dynamic(light: .white, dark: NSColor(white: 0.06, alpha: 1))
    /// The colours light splits into, as in the app icon.
    static let spectrum = [Color(hex: "#FF6B6B"), Color(hex: "#FFB347"), Color(hex: "#4CD4A9"), Color(hex: "#4C9DFF"), Color(hex: "#A66BFF")]
}

extension Color {
    init(hex: String?) {
        let value = hex.flatMap { UInt32($0.dropFirst(), radix: 16) } ?? 0x6E7787
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

/// A coloured tile with the provider's initial. Official logos are trademarks, so they aren't used.
struct ProviderBadge: View {
    var provider: ProviderConfig
    var size: CGFloat = 24

    var body: some View {
        Text(provider.name.first.map { String($0).uppercased() } ?? "?")
            .font(.system(size: size * 0.54, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: provider.color).gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The prism from the app icon: one line in, several out.
struct PrismMark: View {
    /// Makes the rays shimmer.
    var isActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isActive || reduceMotion)) { timeline in
            drawing(time: isActive && !reduceMotion ? timeline.date.timeIntervalSinceReferenceDate : nil)
        }
        .accessibilityHidden(true)
    }

    private func drawing(time: Double?) -> some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            var beam = Path()
            beam.move(to: CGPoint(x: 0, y: h * 0.56))
            beam.addLine(to: CGPoint(x: w * 0.40, y: h * 0.50))
            context.stroke(beam, with: .color(.primary), style: StrokeStyle(lineWidth: h * 0.075, lineCap: .round))
            for (index, color) in Theme.spectrum.enumerated() {
                var ray = Path()
                ray.move(to: CGPoint(x: w * 0.60, y: h * 0.50))
                ray.addLine(to: CGPoint(x: w * 0.97, y: h * (0.30 + 0.125 * Double(index))))
                let strength = time.map { 0.55 + 0.45 * sin($0 * 5 - Double(index) * 0.9) } ?? 1
                context.stroke(ray, with: .color(color.opacity(strength)), style: StrokeStyle(lineWidth: h * 0.075, lineCap: .round))
            }
            var prism = Path()
            prism.move(to: CGPoint(x: w * 0.5, y: h * 0.14))
            prism.addLine(to: CGPoint(x: w * 0.76, y: h * 0.80))
            prism.addLine(to: CGPoint(x: w * 0.24, y: h * 0.80))
            prism.closeSubpath()
            context.stroke(prism, with: .color(.primary), style: StrokeStyle(lineWidth: h * 0.08, lineJoin: .round))
        }
    }
}

struct IconButton: View {
    var symbol: String
    var help: String
    var isOn = false
    var action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 28, height: 28)
                .background(isHovered || isOn ? Theme.well : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

extension View {
    /// Liquid Glass with the veil that keeps text readable and a bright edge where light would catch it.
    func glass(in shape: some Shape) -> some View {
        background(Theme.veil, in: shape)
            .glassEffect(.regular, in: shape)
            .overlay { shape.stroke(Theme.shine, lineWidth: 1).allowsHitTesting(false) }
    }
}

/// Light running around the prompt bar while answers arrive.
struct SpectrumEdge<S: InsettableShape>: View {
    var shape: S
    var isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isActive {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                    let angle = Angle.degrees(reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 5) * 72)
                    let light = AngularGradient(colors: Theme.spectrum + [Theme.spectrum[0]], center: .center, angle: angle)
                    ZStack {
                        shape.strokeBorder(light, lineWidth: 5).blur(radius: 7).opacity(0.55)
                        shape.strokeBorder(light, lineWidth: 1.5).opacity(0.9)
                    }
                    .clipShape(shape)
                }
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.5), value: isActive)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(duration: 0.22, bounce: 0.35), value: configuration.isPressed)
    }
}

/// A hairline between the parts of a card.
struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}
