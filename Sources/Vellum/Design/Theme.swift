import SwiftUI
import AppKit

// MARK: - Motion

enum Motion {
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)
    static let bouncy = Animation.spring(response: 0.5, dampingFraction: 0.68)
    static let quick = Animation.snappy(duration: 0.22)
    static let gentle = Animation.easeInOut(duration: 0.35)
}

// MARK: - Typography (SF Pro for UI, New York serif for editorial moments)

enum Typography {
    static func display(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
    static let sheetTitle = Font.system(.title2, design: .serif).weight(.semibold)
    static let eyebrow = Font.system(.caption2, design: .rounded).weight(.semibold)
}

// MARK: - Ink palette

struct InkColor: Identifiable, Hashable {
    let id: String
    let name: String
    let red: Double
    let green: Double
    let blue: Double

    var color: Color { Color(red: red, green: green, blue: blue) }
    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    static let palette: [InkColor] = [
        InkColor(id: "saffron", name: "Saffron", red: 0.98, green: 0.78, blue: 0.25),
        InkColor(id: "coral", name: "Coral", red: 0.96, green: 0.45, blue: 0.40),
        InkColor(id: "rose", name: "Rose", red: 0.91, green: 0.42, blue: 0.62),
        InkColor(id: "iris", name: "Iris", red: 0.48, green: 0.42, blue: 0.92),
        InkColor(id: "lagoon", name: "Lagoon", red: 0.20, green: 0.60, blue: 0.86),
        InkColor(id: "sage", name: "Sage", red: 0.40, green: 0.70, blue: 0.50),
        InkColor(id: "graphite", name: "Graphite", red: 0.20, green: 0.20, blue: 0.24),
    ]
}

// MARK: - Canvas behind the pages

enum CanvasStyle: String, CaseIterable, Identifiable {
    case studio, linen, slate, night

    var id: String { rawValue }
    var title: String {
        switch self {
        case .studio: return "Studio"
        case .linen: return "Linen"
        case .slate: return "Slate"
        case .night: return "Night"
        }
    }
    var nsColor: NSColor {
        switch self {
        case .studio:
            return NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    ? NSColor(white: 0.14, alpha: 1)
                    : NSColor(white: 0.925, alpha: 1)
            }
        case .linen: return NSColor(srgbRed: 0.94, green: 0.91, blue: 0.86, alpha: 1)
        case .slate: return NSColor(srgbRed: 0.79, green: 0.82, blue: 0.86, alpha: 1)
        case .night: return NSColor(srgbRed: 0.08, green: 0.08, blue: 0.11, alpha: 1)
        }
    }
    var swatch: Color { Color(nsColor: nsColor) }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Aurora: the slowly drifting mesh behind the welcome window

struct AuroraBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let t = Float(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
            MeshGradient(width: 3, height: 3, points: points(t), colors: colors)
        }
        .ignoresSafeArea()
    }

    private func points(_ t: Float) -> [SIMD2<Float>] {
        let top: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(0.5 + 0.08 * sin(t * 0.31), 0), SIMD2(1, 0)]
        let middle: [SIMD2<Float>] = [
            SIMD2(0, 0.5 + 0.10 * cos(t * 0.27)),
            SIMD2(0.5 + 0.14 * sin(t * 0.40), 0.5 + 0.12 * cos(t * 0.35)),
            SIMD2(1, 0.5 + 0.10 * sin(t * 0.22)),
        ]
        let bottom: [SIMD2<Float>] = [SIMD2(0, 1), SIMD2(0.5 + 0.10 * cos(t * 0.29), 1), SIMD2(1, 1)]
        return top + middle + bottom
    }

    private var colors: [Color] {
        if scheme == .dark {
            return [
                Color(red: 0.10, green: 0.09, blue: 0.16), Color(red: 0.17, green: 0.12, blue: 0.26), Color(red: 0.08, green: 0.12, blue: 0.20),
                Color(red: 0.22, green: 0.12, blue: 0.22), Color(red: 0.30, green: 0.18, blue: 0.36), Color(red: 0.10, green: 0.20, blue: 0.30),
                Color(red: 0.08, green: 0.08, blue: 0.12), Color(red: 0.16, green: 0.10, blue: 0.20), Color(red: 0.06, green: 0.10, blue: 0.16),
            ]
        }
        return [
            Color(red: 0.99, green: 0.95, blue: 0.90), Color(red: 0.98, green: 0.88, blue: 0.84), Color(red: 0.92, green: 0.90, blue: 0.99),
            Color(red: 0.99, green: 0.91, blue: 0.86), Color(red: 0.95, green: 0.84, blue: 0.92), Color(red: 0.86, green: 0.92, blue: 0.99),
            Color(red: 0.97, green: 0.96, blue: 0.93), Color(red: 0.93, green: 0.90, blue: 0.97), Color(red: 0.89, green: 0.95, blue: 0.94),
        ]
    }
}

// MARK: - Glass surfaces (Liquid Glass on macOS 26, materials before that)

struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
    }
}

struct HoverLift: ViewModifier {
    var scale: CGFloat = 1.03
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering ? scale : 1)
            .animation(Motion.quick, value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func glassCapsule() -> some View { modifier(GlassCapsule()) }
    func hoverLift(_ scale: CGFloat = 1.03) -> some View { modifier(HoverLift(scale: scale)) }
}

// MARK: - Shared sheet chrome

struct SheetScaffold<Content: View>: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    let primaryTitle: String?
    let primaryDisabled: Bool
    let primary: (() -> Void)?
    let content: Content

    @Environment(\.dismiss) private var dismiss
    @State private var appeared = false

    /// A sheet with a primary action button.
    init(symbol: String, title: String, subtitle: String, tint: Color = .accentColor,
         primaryTitle: String, primaryDisabled: Bool = false, primary: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.tint = tint
        self.primaryTitle = primaryTitle
        self.primaryDisabled = primaryDisabled
        self.primary = primary
        self.content = content()
    }

    /// An informational sheet with only a Done button.
    init(symbol: String, title: String, subtitle: String, tint: Color = .accentColor,
         @ViewBuilder content: () -> Content) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.tint = tint
        self.primaryTitle = nil
        self.primaryDisabled = false
        self.primary = nil
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: tint.opacity(0.35), radius: 8, y: 4)
                    .scaleEffect(appeared ? 1 : 0.6)
                    .rotationEffect(.degrees(appeared ? 0 : -12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Typography.sheetTitle)
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content
            HStack {
                Spacer()
                Button(primaryTitle == nil ? "Done" : "Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if let primaryTitle, let primary {
                    Button(primaryTitle) { primary() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .disabled(primaryDisabled)
                }
            }
        }
        .padding(24)
        .onAppear { withAnimation(Motion.bouncy.delay(0.05)) { appeared = true } }
    }
}

// MARK: - Colour swatches

struct ColorSwatches: View {
    var selected: InkColor?
    var onSelect: (InkColor) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(InkColor.palette) { ink in
                let isOn = ink == selected
                Button { withAnimation(Motion.spring) { onSelect(ink) } } label: {
                    Circle()
                        .fill(ink.color.gradient)
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                        .padding(3)
                        .overlay(Circle().strokeBorder(ink.color, lineWidth: isOn ? 2 : 0))
                        .scaleEffect(isOn ? 1.08 : 1)
                }
                .buttonStyle(.plain)
                .help(ink.name)
                .accessibilityLabel(ink.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}
