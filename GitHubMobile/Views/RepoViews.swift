import SwiftUI
import UIKit
import LanCore

struct RepoListView: View {
    enum Source { case mine, starred }
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var mirrors: MirrorSettings
    var source: Source
    @State private var repos: [GHRepo] = []
    @State private var remote: [GHRepo] = []
    @State private var query = ""
    @State private var searching = false
    @State private var nextPage: Int?
    @State private var remoteNext: Int?
    @State private var loading = false
    @State private var error = ""
    @State private var showCreate = false

    private var shown: [GHRepo] {
        if searching { return remote }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return repos }
        return repos.filter {
            $0.fullName.lowercased().contains(trimmed)
                || ($0.description ?? "").lowercased().contains(trimmed)
                || ($0.language ?? "").lowercased().contains(trimmed)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                connectionChip
                if !(source == .starred && !app.tokenSaved) {
                    searchField
                }
                if searching {
                    HStack {
                        Text(remote.isEmpty && !loading ? "没有匹配的公开仓库" : "公开仓库")
                            .font(.subheadline)
                            .foregroundStyle(LanTheme.secondary)
                        Spacer()
                        Button(app.tokenSaved ? "回到我的仓库" : "清空") {
                            searching = false
                            remote = []
                            query = ""
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
                if source == .starred && !app.tokenSaved {
                    StatusBlock(title: "星标需要令牌", message: "没有保存令牌。公开仓库可以在「仓库」里搜索，代码和 README 不用登录。")
                } else if loading && shown.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else if !error.isEmpty && shown.isEmpty {
                    StatusBlock(title: "没有加载出来", message: error) { Task { await reload() } }
                } else if shown.isEmpty {
                    StatusBlock(
                        title: guestMine ? "搜索公开仓库" : (source == .mine ? "还没有仓库" : "还没有星标"),
                        message: guestMine ? "不用登录。输入名字后搜索，可以看公开的代码和 README。我的仓库、私有仓库和提交修改需要令牌。" : (source == .mine ? "点右上角新建一个，或换个关键词。" : "在仓库页点星标后会出现在这里。")
                    )
                } else {
                    ForEach(shown) { repo in
                        NavigationLink { RepoDetailView(preview: repo) } label: { RepoCard(repo: repo) }
                            .buttonStyle(.plain)
                    }
                }
                if let page = searching ? remoteNext : nextPage, !shown.isEmpty {
                    Button(loading ? "加载中" : "加载更多") { Task { await loadMore(page) } }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(loading)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .lanScreen()
        .navigationTitle(guestMine ? "公开仓库" : (source == .mine ? "仓库" : "星标"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if source == .mine {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if app.requireToken() { showCreate = true }
                    } label: { Image(systemName: "plus") }
                }
            }
        }
        .refreshable {
            if guestMine {
                if searching { await search() }
            } else {
                await reload()
            }
        }
        .task {
            guard app.tokenSaved, repos.isEmpty else { return }
            await reload()
        }
        .onChange(of: app.tokenSaved) { _, signedIn in
            if signedIn { Task { await reload() } }
        }
        .sheet(isPresented: $showCreate) {
            CreateRepoSheet { Task { await reload() } }
        }
    }

    private var guestMine: Bool { source == .mine && !app.tokenSaved }

    private var connectionChip: some View {
        let endpoint = app.tokenSaved ? mirrors.authEndpoint : mirrors.publicEndpoint
        let cooling = (mirrors.apiCooldownUntil ?? .distantPast) > Date()
        let text = app.tokenSaved
            ? (cooling ? "官方 API 刚才失败，90 秒内改文件仍会再试官方" : "登录走 \(endpoint?.name ?? "官方 GitHub")")
            : "未登录。公开内容按镜像顺序读取，不发送令牌。"
        return HStack(spacing: 8) {
            Circle()
                .fill(app.tokenSaved && !cooling ? LanTheme.accent : LanTheme.star)
                .frame(width: 8, height: 8)
            Text(text)
                .font(.caption)
                .foregroundStyle(LanTheme.secondary)
            Spacer()
        }
    }

    private var searchField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(LanTheme.tertiary)
                TextField(guestMine ? "搜索公开仓库，例如 swift" : (source == .mine ? "过滤我的仓库" : "过滤星标"), text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = ""; searching = false } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(LanTheme.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(LanTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if source == .mine, query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 {
                Button(searching ? "重新搜索" : (guestMine ? "搜索公开仓库" : "在整个 GitHub 搜索")) { Task { await search() } }
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func reload() async {
        loading = true
        error = ""
        searching = false
        defer { loading = false }
        do {
            let page = source == .mine ? try await app.client.listRepos(page: 1) : try await app.client.listStarred(page: 1)
            repos = page.items
            nextPage = page.nextPage
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func loadMore(_ page: Int) async {
        loading = true
        defer { loading = false }
        do {
            if searching {
                let result = try await app.client.searchRepos(query: query, page: page)
                remote.append(contentsOf: result.items)
                remoteNext = result.nextPage
            } else {
                let result = source == .mine ? try await app.client.listRepos(page: page) : try await app.client.listStarred(page: page)
                repos.append(contentsOf: result.items)
                nextPage = result.nextPage
            }
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }

    private func search() async {
        loading = true
        error = ""
        defer { loading = false }
        do {
            let result = try await app.client.searchRepos(query: query, page: 1)
            remote = result.items
            remoteNext = result.nextPage
            searching = true
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct RepoDetailView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var mirrors: MirrorSettings
    var preview: GHRepo
    @State private var repo: GHRepo?
    @State private var starred = false
    @State private var error = ""
    @State private var editing = false
    @State private var descriptionDraft = ""
    @Environment(\.openURL) private var openURL

    private var shown: GHRepo { repo ?? preview }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                actionGrid
                cloneSection
                if !error.isEmpty {
                    Text(error).font(.footnote).foregroundStyle(LanTheme.danger)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle(shown.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(starred ? "取消星标" : "星标") { Task { await toggleStar() } }
                    Button("派生到我的账号") { Task { await fork() } }
                    if app.tokenSaved, let url = shown.htmlUrl {
                        Button("在浏览器打开") { openURL(url) }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task { await load() }
        .sheet(isPresented: $editing) {
            EditDescriptionSheet(repo: shown, text: descriptionDraft) { updated in
                repo = updated
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                AvatarView(url: shown.owner.avatarUrl, name: shown.owner.login, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown.owner.login).font(.subheadline).foregroundStyle(LanTheme.secondary)
                    Text(shown.name).font(.system(size: 26, weight: .bold, design: .rounded))
                }
                Spacer()
                Button { Task { await toggleStar() } } label: {
                    Image(systemName: starred ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(starred ? LanTheme.star : LanTheme.secondary)
                        .frame(width: 40, height: 40)
                        .background(LanTheme.bgRaised)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            Text(shown.description?.isEmpty == false ? shown.description! : "还没有简介")
                .foregroundStyle(shown.description?.isEmpty == false ? LanTheme.text : LanTheme.tertiary)
            Button("编辑简介") {
                guard app.requireToken() else { return }
                descriptionDraft = shown.description ?? ""
                editing = true
            }
            .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                Pill(text: shown.isPrivate ? "私有" : "公开", color: shown.isPrivate ? LanTheme.purple : LanTheme.green)
                if let language = shown.language {
                    Pill(text: language, color: LanTheme.languageColor(language))
                }
                Pill(text: "默认 \(shown.defaultBranch)", color: LanTheme.blue)
            }
            HStack(spacing: 16) {
                Label(lanCount(shown.stargazersCount), systemImage: "star")
                Label(lanCount(shown.forksCount), systemImage: "arrow.triangle.branch")
                Label(lanCount(shown.openIssuesCount), systemImage: "smallcircle.filled.circle")
            }
            .font(.subheadline)
            .foregroundStyle(LanTheme.secondary)
        }
        .lanCard(padding: 16, radius: 22)
    }

    private var actionGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            actionLink("代码", "chevron.left.forwardslash.chevron.right", LanTheme.accent) {
                CodeBrowser(repo: shown, branch: BranchMemory.branch(for: shown.fullName, fallback: shown.defaultBranch), path: "")
            }
            actionLink("议题", "circle.circle", LanTheme.green) { IssueListView(repo: shown) }
            actionLink("合并请求", "arrow.triangle.merge", LanTheme.blue) { PullListView(repo: shown) }
            actionLink("分支", "arrow.triangle.branch", LanTheme.star) { BranchListView(repo: shown) }
            actionLink("提交", "point.topleft.down.to.point.bottomright.curvepath", LanTheme.purple) {
                CommitListView(repo: shown, branch: BranchMemory.branch(for: shown.fullName, fallback: shown.defaultBranch))
            }
            actionLink("说明", "text.alignleft", LanTheme.secondary) { ReadmeView(repo: shown) }
        }
    }

    private func actionLink<Destination: View>(_ title: String, _ symbol: String, _ tint: Color, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 42, height: 42)
                    .background(tint.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(LanTheme.text)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(LanTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(LanTheme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var cloneSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "克隆")
            Text("这些地址不含令牌。第三方前缀只适合公开仓库。")
                .font(.footnote)
                .foregroundStyle(LanTheme.tertiary)
            ForEach(cloneChoices, id: \.url) { choice in
                Button {
                    copyText(choice.url)
                    app.flash("已复制 \(choice.name)")
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(choice.name).font(.subheadline.weight(.semibold)).foregroundStyle(LanTheme.text)
                            Text(choice.url).font(.caption.monospaced()).foregroundStyle(LanTheme.secondary).lineLimit(3)
                        }
                        Spacer()
                        Image(systemName: "doc.on.doc").foregroundStyle(LanTheme.accent)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .lanCard()
    }

    private var cloneChoices: [(name: String, url: String)] {
        let official = shown.cloneUrl?.absoluteString ?? "https://github.com/\(shown.fullName).git"
        var rows = [(name: "官方", url: official)]
        for endpoint in mirrors.endpoints where endpoint.enabled && endpoint.trust == .thirdParty {
            if let prefix = PrefixRule.normalize(endpoint.prefix) {
                rows.append((name: endpoint.name, url: prefix + "/" + official))
            }
        }
        return rows
    }

    private func load() async {
        do {
            repo = try await app.client.repo(owner: shown.owner.login, name: shown.name)
            if app.tokenSaved {
                starred = (try? await app.client.isStarred(owner: shown.owner.login, name: shown.name)) ?? false
            }
            error = ""
        } catch {
            var text = lanMessage(error)
            if !app.tokenSaved {
                text += "\n私有仓库需要令牌。公开仓库的代码和 README 不需要。"
            }
            self.error = text
        }
    }

    private func toggleStar() async {
        guard app.requireToken() else { return }
        let next = !starred
        starred = next
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        do {
            try await app.client.setStar(owner: shown.owner.login, name: shown.name, starred: next)
            app.flash(next ? "已加星标" : "已取消星标")
        } catch {
            starred = !next
            app.flash(lanMessage(error), good: false)
        }
    }

    private func fork() async {
        guard app.requireToken() else { return }
        do {
            let message = try await app.client.fork(owner: shown.owner.login, name: shown.name)
            app.flash(message)
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }
}

struct CreateRepoSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var onCreated: () -> Void
    @State private var name = ""
    @State private var about = ""
    @State private var isPrivate = true
    @State private var readme = true
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    field("仓库名", text: $name, prompt: "lan-notes")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("简介").font(.caption.weight(.semibold)).foregroundStyle(LanTheme.tertiary)
                        TextField("这个仓库是做什么的", text: $about, axis: .vertical)
                            .lineLimit(3...6)
                            .padding(12)
                            .background(LanTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Toggle("私有仓库", isOn: $isPrivate).tint(LanTheme.accent)
                    Toggle("添加 README", isOn: $readme).tint(LanTheme.accent)
                    if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger).font(.footnote) }
                    Button { Task { await create() } } label: {
                        if busy { ProgressView().tint(LanTheme.accentInk) } else { Text("创建") }
                    }
                    .buttonStyle(PrimaryButtonStyle(enabled: valid && !busy))
                    .disabled(!valid || busy)
                }
                .padding(20)
            }
            .lanScreen()
            .navigationTitle("新建仓库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    private var valid: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && trimmed.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
    }

    private func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(LanTheme.tertiary)
            TextField(prompt, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(LanTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func create() async {
        guard app.requireToken() else { return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            _ = try await app.client.createRepo(
                name: name.trimmingCharacters(in: .whitespaces),
                description: about.trimmingCharacters(in: .whitespacesAndNewlines),
                isPrivate: isPrivate,
                autoInit: readme
            )
            onCreated()
            dismiss()
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct EditDescriptionSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var repo: GHRepo
    @State var text: String
    var onSaved: (GHRepo) -> Void
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("简介", text: $text, axis: .vertical)
                    .lineLimit(4...8)
                    .padding(12)
                    .background(LanTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(LanTheme.danger) }
                Spacer()
            }
            .padding(20)
            .lanScreen()
            .navigationTitle("编辑简介")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "保存中" : "保存") { Task { await save() } }.disabled(busy)
                }
            }
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            let updated = try await app.client.updateDescription(owner: repo.owner.login, name: repo.name, description: text)
            onSaved(updated)
            dismiss()
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct BranchListView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var branches: [GHBranch] = []
    @State private var error = ""
    @State private var current = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger).font(.footnote) }
                ForEach(branches) { branch in
                    Button {
                        current = branch.name
                        BranchMemory.save(branch.name, fullName: repo.fullName)
                        app.flash("代码将使用 \(branch.name)")
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(branch.name).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text)
                                if let sha = branch.commit?.sha {
                                    Text(String(sha.prefix(7))).font(.caption.monospaced()).foregroundStyle(LanTheme.tertiary)
                                }
                            }
                            Spacer()
                            if branch.protected { Pill(text: "保护", color: LanTheme.star) }
                            if branch.name == current {
                                Image(systemName: "checkmark").foregroundStyle(LanTheme.accent)
                            }
                        }
                        .lanCard()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle("分支")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        current = BranchMemory.branch(for: repo.fullName, fallback: repo.defaultBranch)
        do { branches = try await app.client.branches(owner: repo.owner.login, name: repo.name) }
        catch { self.error = lanMessage(error) }
    }
}

struct CommitListView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    var branch: String
    @State private var commits: [GHCommit] = []
    @State private var nextPage: Int?
    @State private var error = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger) }
                ForEach(commits) { commit in
                    NavigationLink { CommitDetailView(repo: repo, sha: commit.sha, preview: commit) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(commit.title).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text).lineLimit(2)
                            HStack {
                                Text(commit.author?.login ?? commit.commit.author?.name ?? "未知")
                                Text(String(commit.sha.prefix(7))).font(.caption.monospaced())
                                Spacer()
                                Text(lanRelative(commit.commit.author?.parsedDate))
                            }
                            .font(.caption)
                            .foregroundStyle(LanTheme.tertiary)
                        }
                        .lanCard()
                    }
                    .buttonStyle(.plain)
                }
                if let nextPage {
                    Button("更早的提交") { Task { await load(page: nextPage, reset: false) } }
                        .buttonStyle(QuietButtonStyle())
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle(branch)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(page: 1, reset: true) }
    }

    private func load(page: Int, reset: Bool) async {
        do {
            let result = try await app.client.commits(owner: repo.owner.login, name: repo.name, sha: branch, page: page)
            commits = reset ? result.items : commits + result.items
            nextPage = result.nextPage
            error = ""
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct CommitDetailView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    var sha: String
    var preview: GHCommit
    @State private var commit: GHCommit?

    var body: some View {
        let shown = commit ?? preview
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(shown.commit.message)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(shown.sha.prefix(12)))
                    .font(.caption.monospaced())
                    .foregroundStyle(LanTheme.tertiary)
                ForEach(shown.files) { file in
                    HStack {
                        Text(file.filename).font(.subheadline.monospaced()).lineLimit(2)
                        Spacer()
                        Text("+\(file.additions) -\(file.deletions)")
                            .font(.caption.monospaced())
                            .foregroundStyle(LanTheme.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle("提交")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            commit = try? await app.client.commit(owner: repo.owner.login, name: repo.name, sha: sha)
        }
    }
}

struct ReadmeView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var content: GHContent?
    @State private var fallback = ""
    @State private var error = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !error.isEmpty && content == nil && fallback.isEmpty {
                    StatusBlock(title: "没有说明文件", message: error)
                } else if !fallback.isEmpty && content == nil {
                    Text("这条说明来自公开镜像，没有发送令牌。")
                        .font(.footnote)
                        .foregroundStyle(LanTheme.tertiary)
                    MarkdownBody(text: fallback)
                } else if let content {
                    MarkdownBody(text: content.textContent() ?? "这个 README 不是文本。")
                    if content.type == "file" {
                        NavigationLink {
                            FileScreen(repo: repo, branch: BranchMemory.branch(for: repo.fullName, fallback: repo.defaultBranch), path: content.path, name: content.name)
                        } label: { Text("打开文件") }
                        .buttonStyle(QuietButtonStyle())
                    }
                } else {
                    ProgressView()
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle("README")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        let branch = BranchMemory.branch(for: repo.fullName, fallback: repo.defaultBranch)
        do {
            content = try await app.client.readme(owner: repo.owner.login, name: repo.name, ref: branch)
            error = ""
        } catch {
            guard !repo.isPrivate else {
                self.error = lanMessage(error) + "\n私有仓库需要令牌。"
                return
            }
            for name in ["README.md", "README.markdown", "README", "readme.md"] {
                if let data = try? await app.client.publicRaw(owner: repo.owner.login, name: repo.name, ref: branch, path: name),
                   let text = String(data: data, encoding: .utf8), !text.isEmpty {
                    fallback = text
                    self.error = ""
                    return
                }
            }
            self.error = lanMessage(error)
        }
    }
}
