import SwiftUI
import UIKit
import LanCore

/// 统一的视觉令牌。浅色 / 深色都使用中性底色 + 单一青色强调色，
/// 让内容本身成为焦点，减少装饰、阴影和嵌套卡片。
enum LanTheme {
    private static func adaptive(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha
            )
        })
    }

    static let bg = adaptive(light: 0xF5F6F8, dark: 0x0B0F14)
    static let bgRaised = adaptive(light: 0xFFFFFF, dark: 0x141A22)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x141A22)
    static let surfaceSunken = adaptive(light: 0xEEF1F5, dark: 0x0F141B)
    static let card = surface
    static let stroke = adaptive(light: 0xE2E8F0, dark: 0xFFFFFF, alpha: 0.09)
    static let separator = adaptive(light: 0xE9EDF2, dark: 0xFFFFFF, alpha: 0.07)
    static let text = adaptive(light: 0x0F172A, dark: 0xF1F5F9)
    static let secondary = adaptive(light: 0x64748B, dark: 0x94A3B8)
    static let tertiary = adaptive(light: 0x94A3B8, dark: 0x64748B)
    static let accent = adaptive(light: 0x0D9488, dark: 0x2DD4BF)
    static let accentInk = adaptive(light: 0xFFFFFF, dark: 0x042F2E)
    static let danger = adaptive(light: 0xDC2626, dark: 0xF87171)
    static let success = adaptive(light: 0x059669, dark: 0x34D399)
    static let warning = adaptive(light: 0xB45309, dark: 0xFBBF24)
    static let codeBG = adaptive(light: 0xF6F8FA, dark: 0x0D1117)

    static func syntax(_ kind: HighlightToken.Kind) -> Color {
        switch kind {
        case .plain: return text
        case .keyword, .type, .attribute: return accent
        case .string, .number: return adaptive(light: 0x0F766E, dark: 0x7DD3FC)
        case .comment, .punctuation: return tertiary
        }
    }

    static func languageColor(_ name: String?) -> Color { accent }

    static let cornerRadius: CGFloat = 16
    static let controlRadius: CGFloat = 12
}

struct LanBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(LanTheme.bg.ignoresSafeArea())
    }
}

extension View {
    func lanScreen() -> some View { modifier(LanBackground()) }

    /// 轻量内容容器：纯色表面 + 极细描边，不使用装饰光斑和厚重阴影。
    func lanCard(padding: CGFloat = 14, radius: CGFloat = LanTheme.cornerRadius) -> some View {
        self
            .padding(padding)
            .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(LanTheme.stroke, lineWidth: 1)
            )
    }

    func lanGlassField(radius: CGFloat = LanTheme.controlRadius) -> some View {
        self
            .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(LanTheme.stroke, lineWidth: 1)
            )
    }

    func lanGlassPanel(radius: CGFloat = LanTheme.cornerRadius) -> some View {
        self
            .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(LanTheme.stroke, lineWidth: 1)
            )
    }

    /// 原生分组列表背景。
    func lanListBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(LanTheme.bg.ignoresSafeArea())
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(LanTheme.accentInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(LanTheme.accent, in: RoundedRectangle(cornerRadius: LanTheme.controlRadius, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.82 : 1) : 0.4)
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(LanTheme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: LanTheme.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LanTheme.controlRadius, style: .continuous)
                    .stroke(LanTheme.stroke, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct RippleMark: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for index in 0..<3 {
                let radius = size.width * (0.18 + CGFloat(index) * 0.15)
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(LanTheme.accent.opacity(0.9 - Double(index) * 0.25)),
                    lineWidth: max(1.2, size.width * 0.022)
                )
            }
            let core = size.width * 0.08
            let coreRect = CGRect(x: center.x - core, y: center.y - core, width: core * 2, height: core * 2)
            context.fill(Path(ellipseIn: coreRect), with: .color(LanTheme.accent))
        }
        .accessibilityLabel("澜")
    }
}
