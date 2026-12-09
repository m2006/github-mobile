import SwiftUI
import UIKit
import LanCore

struct AvatarView: View {
    @EnvironmentObject private var app: AppModel
    var url: URL?
    var name: String
    var size: CGFloat = 36
    @State private var data: Data?

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                    .foregroundStyle(LanTheme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LanTheme.accent.opacity(0.16))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(LanTheme.stroke, lineWidth: 1))
        .task(id: url?.absoluteString) {
            guard let url else { return }
            data = try? await app.client.publicBytes(officialURL: url)
        }
    }
}

struct Pill: View {
    var text: String
    var color: Color = LanTheme.secondary
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

struct StatusBlock: View {
    var title: String
    var message: String
    var retry: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 28))
                .foregroundStyle(LanTheme.star)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(LanTheme.secondary)
                .multilineTextAlignment(.center)
            if let retry {
                Button("重试", action: retry)
                    .buttonStyle(QuietButtonStyle())
                    .frame(maxWidth: 180)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

struct MarkdownBody: View {
    var text: String
    var body: some View {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("没有描述")
                .foregroundStyle(LanTheme.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if let attributed = try? AttributedString(markdown: text) {
            Text(attributed)
                .tint(LanTheme.blue)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(LanTheme.tertiary)
            .textCase(.uppercase)
            .tracking(0.6)
    }
}

struct RepoCard: View {
    var repo: GHRepo
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(repo.owner.login)
                    .font(.subheadline)
                    .foregroundStyle(LanTheme.secondary)
                Spacer(minLength: 8)
                if repo.isPrivate {
                    Pill(text: "私有", color: LanTheme.purple)
                }
            }
            Text(repo.name)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(LanTheme.text)
            if let description = repo.description, !description.isEmpty {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(LanTheme.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 12) {
                if let language = repo.language {
                    HStack(spacing: 6) {
                        Circle().fill(LanTheme.languageColor(language)).frame(width: 8, height: 8)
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
        .lanCard()
    }
}
