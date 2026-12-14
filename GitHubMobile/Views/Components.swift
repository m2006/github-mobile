import SwiftUI
import UIKit
import LanCore

struct AvatarView: View {
    @EnvironmentObject private var app: AppModel
    var url: URL?
    var name: String
    var size: CGFloat = 36
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(LanTheme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LanTheme.accent.opacity(0.12))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(LanTheme.stroke, lineWidth: 1))
        .task(id: url?.absoluteString) {
            guard let url else { return }
            let key = url.absoluteString
            if let cached = ImageCache.shared.image(for: key) {
                image = cached
                return
            }
            if let data = try? await app.client.publicBytes(officialURL: url),
               let decoded = UIImage(data: data) {
                ImageCache.shared.insert(decoded, for: key)
                image = decoded
            }
        }
    }
}

struct InlineNotice: View {
    enum Tone { case info, error, success }
    var text: String
    var tone: Tone = .info

    private var color: Color {
        switch tone {
        case .info: return LanTheme.secondary
        case .error: return LanTheme.danger
        case .success: return LanTheme.success
        }
    }

    private var symbol: String {
        switch tone {
        case .info: return "info.circle"
        case .error: return "exclamationmark.circle"
        case .success: return "checkmark.circle"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(color)
                .padding(.top, 1)
            Text(text)
                .font(.footnote)
                .foregroundStyle(tone == .error ? LanTheme.danger : LanTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: LanTheme.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LanTheme.controlRadius, style: .continuous)
                .stroke(tone == .error ? LanTheme.danger.opacity(0.35) : LanTheme.stroke, lineWidth: 1)
        )
    }
}

struct SearchField: View {
    @Binding var text: String
    var placeholder: String
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(LanTheme.tertiary)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(LanTheme.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: LanTheme.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LanTheme.controlRadius, style: .continuous)
                .stroke(LanTheme.stroke, lineWidth: 1)
        )
    }
}

struct Pill: View {
    var text: String
    var color: Color = LanTheme.secondary
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct StatusBlock: View {
    var title: String
    var message: String
    var retry: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: retry == nil ? "tray" : "exclamationmark.circle")
                .font(.title2)
                .foregroundStyle(LanTheme.tertiary)
            Text(title)
                .font(.headline)
                .foregroundStyle(LanTheme.text)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(LanTheme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let retry {
                Button("重试", action: retry)
                    .buttonStyle(QuietButtonStyle())
                    .frame(maxWidth: 160)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
    }
}

struct MarkdownBody: View {
    var text: String

    var body: some View {
        let blocks = MarkdownBlocks.parse(text)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("没有描述")
                .font(.subheadline)
                .foregroundStyle(LanTheme.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if blocks.isEmpty {
            Text(text)
                .font(.body)
                .foregroundStyle(LanTheme.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(blocks.indices, id: \.self) { index in
                    blockView(blocks[index])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(font(for: level))
                .foregroundStyle(LanTheme.text)
                .textSelection(.enabled)
        case .paragraph(let text):
            Text(inline(text))
                .font(.body)
                .foregroundStyle(LanTheme.text)
                .tint(LanTheme.accent)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .codeBlock(let language, let code):
            VStack(alignment: .leading, spacing: 6) {
                if let language, !language.isEmpty {
                    Text(language)
                        .font(.caption.monospaced())
                        .foregroundStyle(LanTheme.secondary)
                }
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(LanTheme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(LanTheme.codeBG, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(LanTheme.stroke, lineWidth: 1)
            )
        case .quote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(LanTheme.stroke)
                    .frame(width: 3)
                Text(inline(text))
                    .font(.body)
                    .foregroundStyle(LanTheme.secondary)
                    .tint(LanTheme.accent)
                    .textSelection(.enabled)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .foregroundStyle(LanTheme.secondary)
                        Text(inline(items[index]))
                            .font(.body)
                            .foregroundStyle(LanTheme.text)
                            .tint(LanTheme.accent)
                            .textSelection(.enabled)
                    }
                }
            }
        case .orderedList(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(LanTheme.secondary)
                        Text(inline(items[index]))
                            .font(.body)
                            .foregroundStyle(LanTheme.text)
                            .tint(LanTheme.accent)
                            .textSelection(.enabled)
                    }
                }
            }
        case .taskList(let tasks):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(tasks.indices, id: \.self) { index in
                    let task = tasks[index]
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: task.checked ? "checkmark.square.fill" : "square")
                            .foregroundStyle(task.checked ? LanTheme.accent : LanTheme.tertiary)
                        Text(inline(task.text))
                            .font(.body)
                            .foregroundStyle(LanTheme.text)
                            .tint(LanTheme.accent)
                            .textSelection(.enabled)
                    }
                }
            }
        case .divider:
            Divider()
                .overlay(LanTheme.separator)
        }
    }

    private func inline(_ text: String) -> AttributedString {
        if let attributed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return attributed
        }
        return AttributedString(text)
    }

    private func font(for level: Int) -> Font {
        switch level {
        case 1: return .title2.weight(.bold)
        case 2: return .title3.weight(.semibold)
        case 3: return .headline
        default: return .subheadline.weight(.semibold)
        }
    }
}

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(LanTheme.secondary)
    }
}

struct RepoRow: View {
    var repo: GHRepo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: repo.isPrivate ? "lock.fill" : "book.closed")
                    .font(.caption)
                    .foregroundStyle(LanTheme.tertiary)
                Text(repo.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(LanTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if repo.isPrivate {
                    Pill(text: "私有", color: LanTheme.secondary)
                }
            }
            if let description = repo.description, !description.isEmpty {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(LanTheme.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 12) {
                if let language = repo.language, !language.isEmpty {
                    HStack(spacing: 5) {
                        Circle().fill(LanTheme.languageColor(language)).frame(width: 7, height: 7)
                        Text(language)
                    }
                }
                Label(lanCount(repo.stargazersCount), systemImage: "star")
                Label(lanCount(repo.forksCount), systemImage: "arrow.triangle.branch")
                Spacer()
                Text(lanRelative(repo.updatedAt))
            }
            .font(.caption)
            .foregroundStyle(LanTheme.tertiary)
        }
        .padding(.vertical, 4)
    }
}

/// 兼容旧引用：详情页等位置仍可使用统一的简洁容器。
struct RepoCard: View {
    var repo: GHRepo
    var body: some View {
        RepoRow(repo: repo).lanCard()
    }
}
