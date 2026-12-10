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
    static let danger = Color(red: 1.0, green: 0.482, blue: 0.447)
    static let codeBG = Color(red: 0.047, green: 0.059, blue: 0.090)

    static func syntax(_ kind: HighlightToken.Kind) -> Color {
        switch kind {
        case .plain: return text
        case .keyword, .type, .attribute: return accent
        case .string, .number: return Color(red: 0.780, green: 0.930, blue: 0.900)
        case .comment, .punctuation: return tertiary
        }
    }

    static func languageColor(_ name: String?) -> Color { accent }
}

struct LanBackground: ViewModifier {
    func body(content: Content) -> some View {
        ZStack {
            LanTheme.bg.ignoresSafeArea()
            // 顶部柔和白光
            Circle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -120, y: -360)
                .allowsHitTesting(false)
            // 主青色光
            Circle()
                .fill(LanTheme.accent.opacity(0.22))
                .frame(width: 320, height: 320)
                .blur(radius: 80)
                .offset(x: 150, y: -300)
                .allowsHitTesting(false)
            // 底部淡青，拉开层次
            Ellipse()
                .fill(LanTheme.accent.opacity(0.08))
                .frame(width: 420, height: 220)
                .blur(radius: 70)
                .offset(y: 360)
                .allowsHitTesting(false)
            content
        }
    }
}

private struct GlassShape: View {
    var radius: CGFloat
    var fillOpacity: Double
    var highlight: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white.opacity(fillOpacity))
            )
            .overlay {
                if highlight {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.42),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.04)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                }
            }
            .overlay(alignment: .top) {
                if highlight {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.18), Color.white.opacity(0)],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                        .frame(height: max(18, radius))
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func lanScreen() -> some View { modifier(LanBackground()) }

    func lanCard(padding: CGFloat = 14, radius: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .background {
                GlassShape(radius: radius, fillOpacity: 0.045, highlight: true)
            }
            .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
    }

    /// 输入框、小块列表等半透玻璃底。
    func lanGlassField(radius: CGFloat = 14) -> some View {
        self
            .background {
                GlassShape(radius: radius, fillOpacity: 0.05, highlight: true)
            }
    }

    func lanGlassPanel(radius: CGFloat = 16) -> some View {
        self
            .background {
                GlassShape(radius: radius, fillOpacity: 0.04, highlight: true)
            }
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
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LanTheme.accent.opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.35))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.28), lineWidth: 0.6)
                    )
            }
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(LanTheme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background {
                GlassShape(radius: 14, fillOpacity: configuration.isPressed ? 0.08 : 0.05, highlight: true)
            }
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
