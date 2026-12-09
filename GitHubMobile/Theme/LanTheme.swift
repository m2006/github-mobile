import SwiftUI
import LanCore

enum LanTheme {
    static let bg = Color(red: 0.035, green: 0.043, blue: 0.067)
    static let bgRaised = Color(red: 0.067, green: 0.082, blue: 0.118)
    static let card = Color(red: 0.102, green: 0.122, blue: 0.173)
    static let stroke = Color.white.opacity(0.08)
    static let text = Color(red: 0.945, green: 0.957, blue: 0.980)
    static let secondary = Color(red: 0.655, green: 0.710, blue: 0.780)
    static let tertiary = Color(red: 0.455, green: 0.510, blue: 0.588)
    static let accent = Color(red: 0.275, green: 0.878, blue: 0.769)
    static let accentInk = Color(red: 0.035, green: 0.090, blue: 0.086)
    static let star = Color(red: 0.969, green: 0.761, blue: 0.420)
    static let danger = Color(red: 1.0, green: 0.482, blue: 0.447)
    static let blue = Color(red: 0.490, green: 0.725, blue: 1.0)
    static let green = Color(red: 0.369, green: 0.839, blue: 0.620)
    static let purple = Color(red: 0.788, green: 0.651, blue: 1.0)
    static let codeBG = Color(red: 0.047, green: 0.059, blue: 0.090)

    static func syntax(_ kind: HighlightToken.Kind) -> Color {
        switch kind {
        case .plain: return text
        case .keyword: return Color(red: 0.980, green: 0.494, blue: 0.616)
        case .type: return Color(red: 0.490, green: 0.820, blue: 1.0)
        case .string: return Color(red: 0.655, green: 0.890, blue: 0.620)
        case .comment: return Color(red: 0.480, green: 0.530, blue: 0.590)
        case .number: return Color(red: 0.980, green: 0.760, blue: 0.470)
        case .punctuation: return Color(red: 0.720, green: 0.760, blue: 0.820)
        case .attribute: return Color(red: 0.780, green: 0.670, blue: 1.0)
        }
    }

    static func languageColor(_ name: String?) -> Color {
        switch name?.lowercased() {
        case "swift": return Color(red: 0.96, green: 0.45, blue: 0.29)
        case "javascript", "typescript": return Color(red: 0.94, green: 0.86, blue: 0.27)
        case "python": return Color(red: 0.22, green: 0.49, blue: 0.72)
        case "go": return Color(red: 0.00, green: 0.68, blue: 0.84)
        case "rust": return Color(red: 0.87, green: 0.40, blue: 0.18)
        case "java": return Color(red: 0.69, green: 0.45, blue: 0.18)
        case "kotlin": return Color(red: 0.66, green: 0.40, blue: 0.91)
        case "html": return Color(red: 0.89, green: 0.29, blue: 0.18)
        case "css": return Color(red: 0.33, green: 0.42, blue: 0.85)
        case "shell", "dockerfile": return Color(red: 0.52, green: 0.78, blue: 0.31)
        case "c", "c++", "objective-c": return Color(red: 0.33, green: 0.55, blue: 0.76)
        case "ruby": return Color(red: 0.70, green: 0.13, blue: 0.13)
        case "php": return Color(red: 0.47, green: 0.51, blue: 0.75)
        default: return tertiary
        }
    }
}

struct LanBackground: ViewModifier {
    func body(content: Content) -> some View {
        ZStack {
            LanTheme.bg.ignoresSafeArea()
            Circle()
                .fill(LanTheme.accent.opacity(0.16))
                .frame(width: 280, height: 280)
                .blur(radius: 70)
                .offset(x: 140, y: -320)
                .allowsHitTesting(false)
            content
        }
    }
}

extension View {
    func lanScreen() -> some View { modifier(LanBackground()) }

    func lanCard(padding: CGFloat = 14, radius: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .background(LanTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(LanTheme.stroke, lineWidth: 1)
            )
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundStyle(LanTheme.accentInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(LanTheme.accent.opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.35))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(LanTheme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(LanTheme.card.opacity(configuration.isPressed ? 0.7 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(LanTheme.accent.opacity(0.35), lineWidth: 1)
            )
    }
}

struct RippleMark: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for index in 0..<4 {
                let radius = size.width * (0.16 + CGFloat(index) * 0.11)
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(LanTheme.accent.opacity(0.95 - Double(index) * 0.18)),
                    lineWidth: max(1.5, size.width * 0.025)
                )
            }
            let core = size.width * 0.075
            let coreRect = CGRect(x: center.x - core, y: center.y - core, width: core * 2, height: core * 2)
            context.fill(Path(ellipseIn: coreRect), with: .color(LanTheme.accent))
        }
        .accessibilityLabel("澜")
    }
}
