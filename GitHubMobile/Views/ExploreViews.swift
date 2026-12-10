import SwiftUI
import LanCore

enum ExploreKind: String, CaseIterable, Identifiable {
    case repos = "仓库"
    case users = "用户"
    case code = "代码"
    var id: String { rawValue }
}

struct ExploreView: View {
    @EnvironmentObject private var app: AppModel
    @State private var kind: ExploreKind = .repos
    @State private var query = ""
    @State private var repos: [GHRepo] = []
    @State private var users: [GHUser] = []
    @State private var codes: [GHCodeItem] = []
    @State private var error = ""
    @State private var loading = false
    @State private var searched = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LineStatusBar()
                Picker("搜索", selection: $kind) {
                    ForEach(ExploreKind.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(LanTheme.tertiary)
                    TextField(placeholder, text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { Task { await search() } }
                    if !query.isEmpty {
                        Button { query = ""; clear() } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(LanTheme.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(LanTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 {
                    Button(loading ? "搜索中" : "搜索") { Task { await search() } }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(loading)
                }
                if kind == .code && !app.tokenSaved {
                    Text("代码搜索要带令牌，这是 GitHub 接口的规定。令牌只发给官方，不经过镜像。仓库和用户搜索不用登录。")
                        .font(.footnote)
                        .foregroundStyle(LanTheme.tertiary)
                }
                if loading && currentEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                } else if !error.isEmpty {
                    StatusBlock(title: "没有结果", message: error) { Task { await search() } }
                } else if !searched {
                    StatusBlock(title: "搜索公开的 GitHub", message: "可以搜仓库和用户，不用登录。打开一个仓库后能看代码、README、提交、分支、标签、发行版、议题、合并请求和 Actions。")
                } else if currentEmpty {
                    Text("没有匹配").foregroundStyle(LanTheme.secondary)
                } else {
                    results
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.large)
    }

    private var placeholder: String {
        switch kind {
        case .repos: return "搜索公开仓库"
        case .users: return "搜索用户"
        case .code: return "搜索代码，例如 repo:m2006/7 print"
        }
    }

    private var currentEmpty: Bool {
        switch kind {
        case .repos: return repos.isEmpty
        case .users: return users.isEmpty
        case .code: return codes.isEmpty
        }
    }

    @ViewBuilder private var results: some View {
        switch kind {
        case .repos:
            ForEach(repos) { repo in
                NavigationLink { RepoDetailView(preview: repo) } label: { RepoCard(repo: repo) }
                    .buttonStyle(.plain)
            }
        case .users:
            ForEach(users) { user in
                NavigationLink { UserDetailView(login: user.login) } label: {
                    HStack(spacing: 12) {
                        AvatarView(url: user.avatarUrl, name: user.login, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.login).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text)
                            if let name = user.name, !name.isEmpty {
                                Text(name).font(.caption).foregroundStyle(LanTheme.secondary)
                            }
                        }
                        Spacer()
                    }
                    .lanCard()
                }
                .buttonStyle(.plain)
            }
        case .code:
            ForEach(codes) { item in
                NavigationLink {
                    FileScreen(repo: item.repository, branch: item.repository.defaultBranch, path: item.path, name: item.name)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.path).font(.subheadline.monospaced()).foregroundStyle(LanTheme.text).lineLimit(2)
                        Text(item.repository.fullName).font(.caption).foregroundStyle(LanTheme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lanCard()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func clear() {
        repos = []
        users = []
        codes = []
        error = ""
        searched = false
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return }
        loading = true
        error = ""
        defer { loading = false; searched = true }
        do {
            switch kind {
            case .repos:
                let page = try await app.client.searchRepos(query: text, page: 1)
                repos = page.items
            case .users:
                let page = try await app.client.searchUsers(query: text, page: 1)
                users = page.items
            case .code:
                let page = try await app.client.searchCode(query: text, page: 1)
                codes = page.items
            }
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct UserDetailView: View {
    @EnvironmentObject private var app: AppModel
    var login: String
    @State private var user: GHUser?
    @State private var repos: [GHRepo] = []
    @State private var error = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let user {
                    HStack(spacing: 12) {
                        AvatarView(url: user.avatarUrl, name: user.login, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.name?.isEmpty == false ? user.name! : user.login).font(.title3.weight(.bold))
                            Text("@\(user.login)").foregroundStyle(LanTheme.secondary)
                            if let bio = user.bio, !bio.isEmpty {
                                Text(bio).font(.footnote).foregroundStyle(LanTheme.tertiary)
                            }
                        }
                    }
                    .lanCard()
                }
                if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger).font(.footnote) }
                ForEach(repos) { repo in
                    NavigationLink { RepoDetailView(preview: repo) } label: { RepoCard(repo: repo) }
                        .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle(login)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do {
            user = try await app.client.user(login: login)
            let page = try await app.client.userRepos(login: login, page: 1)
            repos = page.items
            error = ""
        } catch {
            self.error = lanMessage(error)
        }
    }
}
