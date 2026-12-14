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
    @State private var nextPage: Int?

    var body: some View {
        List {
            Section {
                Picker("搜索类型", selection: $kind) {
                    ForEach(ExploreKind.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
            }

            if kind == .code && !app.tokenSaved {
                Section {
                    InlineNotice(text: "代码搜索需要令牌，这是 GitHub 接口的规定。仓库和用户搜索不用登录。")
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
            }

            Section {
                if loading && currentEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if !error.isEmpty {
                    StatusBlock(title: "搜索没有完成", message: error) {
                        Task { await search(reset: true) }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if !searched {
                    StatusBlock(title: "搜索 GitHub", message: "可以搜索公开仓库和用户，不需要登录。在右上角输入关键词后按搜索。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if currentEmpty {
                    StatusBlock(title: "没有匹配", message: "换一个关键词试试。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    results
                    if nextPage != nil {
                        Button(loading ? "加载中…" : "加载更多") {
                            Task { await loadMore() }
                        }
                        .frame(maxWidth: .infinity)
                        .disabled(loading)
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("搜索")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(placeholder))
        .onSubmit(of: .search) {
            Task { await search(reset: true) }
        }
        .onChange(of: kind) { _, _ in
            clear()
        }
        .onChange(of: query) { _, value in
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                clear()
            }
        }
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
                NavigationLink {
                    RepoDetailView(preview: repo)
                } label: {
                    RepoRow(repo: repo)
                }
            }
        case .users:
            ForEach(users) { user in
                NavigationLink {
                    UserDetailView(login: user.login)
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(url: user.avatarUrl, name: user.login, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.login)
                                .font(.body.weight(.medium))
                                .foregroundStyle(LanTheme.text)
                            if let name = user.name, !name.isEmpty {
                                Text(name)
                                    .font(.caption)
                                    .foregroundStyle(LanTheme.secondary)
                            }
                        }
                        Spacer()
                    }
                }
            }
        case .code:
            ForEach(codes) { item in
                NavigationLink {
                    FileScreen(repo: item.repository, branch: item.repository.defaultBranch, path: item.path, name: item.name)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.path)
                            .font(.subheadline.monospaced())
                            .foregroundStyle(LanTheme.text)
                            .lineLimit(2)
                        Text(item.repository.fullName)
                            .font(.caption)
                            .foregroundStyle(LanTheme.secondary)
                    }
                }
            }
        }
    }

    private func clear() {
        repos = []
        users = []
        codes = []
        error = ""
        searched = false
        nextPage = nil
    }

    private func search(reset: Bool) async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return }
        loading = true
        error = ""
        defer { loading = false; searched = true }
        let page = reset ? 1 : (nextPage ?? 1)
        do {
            switch kind {
            case .repos:
                let result = try await app.client.searchRepos(query: text, page: page)
                repos = reset ? result.items : repos + result.items
                nextPage = result.nextPage
            case .users:
                let result = try await app.client.searchUsers(query: text, page: page)
                users = reset ? result.items : users + result.items
                nextPage = result.nextPage
            case .code:
                let result = try await app.client.searchCode(query: text, page: page)
                codes = reset ? result.items : codes + result.items
                nextPage = result.nextPage
            }
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func loadMore() async {
        await search(reset: false)
    }
}

struct UserDetailView: View {
    @EnvironmentObject private var app: AppModel
    var login: String
    @State private var user: GHUser?
    @State private var repos: [GHRepo] = []
    @State private var error = ""

    var body: some View {
        List {
            if let user {
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        AvatarView(url: user.avatarUrl, name: user.login, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.name?.isEmpty == false ? user.name! : user.login)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(LanTheme.text)
                            Text("@\(user.login)")
                                .font(.subheadline)
                                .foregroundStyle(LanTheme.secondary)
                            if let bio = user.bio, !bio.isEmpty {
                                Text(bio)
                                    .font(.footnote)
                                    .foregroundStyle(LanTheme.secondary)
                            }
                            if let followers = user.followers, let following = user.following {
                                Text("\(followers) 关注者 · \(following) 正在关注")
                                    .font(.caption)
                                    .foregroundStyle(LanTheme.tertiary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }

            if !repos.isEmpty {
                Section("仓库") {
                    ForEach(repos) { repo in
                        NavigationLink {
                            RepoDetailView(preview: repo)
                        } label: {
                            RepoRow(repo: repo)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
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
