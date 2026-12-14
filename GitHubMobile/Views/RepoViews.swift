import SwiftUI
import UIKit
import LanCore

struct RepoListView: View {
    enum Source { case mine, starred }
    @EnvironmentObject private var app: AppModel
    @State private var source: Source

    init(source: Source = .mine) {
        _source = State(initialValue: source)
    }
    @State private var repos: [GHRepo] = []
    @State private var query = ""
    @State private var nextPage: Int?
    @State private var loading = false
    @State private var error = ""
    @State private var showCreate = false

    private var shown: [GHRepo] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return repos }
        return repos.filter {
            $0.fullName.lowercased().contains(trimmed)
                || ($0.description ?? "").lowercased().contains(trimmed)
                || ($0.language ?? "").lowercased().contains(trimmed)
        }
    }

    var body: some View {
        List {
            Section {
                Picker("范围", selection: $source) {
                    Text("我的").tag(Source.mine)
                    Text("星标").tag(Source.starred)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
            }

            if !app.drafts.isEmpty {
                Section {
                    NavigationLink {
                        ChangesView()
                    } label: {
                        Label("\(app.drafts.count) 个文件待提交", systemImage: "square.and.pencil")
                            .foregroundStyle(LanTheme.accent)
                    }
                }
            }

            if !app.tokenSaved {
                Section {
                    StatusBlock(
                        title: source == .mine ? "登录后查看你的仓库" : "星标需要登录",
                        message: "在「设置」里粘贴个人访问令牌即可查看。公开仓库、用户和代码可以直接在「搜索」里浏览。"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else if loading && shown.isEmpty {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if !error.isEmpty && shown.isEmpty {
                Section {
                    StatusBlock(title: "没有加载出来", message: error) { Task { await reload() } }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if shown.isEmpty {
                Section {
                    StatusBlock(
                        title: query.isEmpty ? (source == .mine ? "还没有仓库" : "还没有星标") : "没有匹配的仓库",
                        message: query.isEmpty
                            ? (source == .mine ? "点右上角新建一个仓库。" : "在仓库页点星标后会出现在这里。")
                            : "换一个过滤词试试。"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(shown) { repo in
                        NavigationLink {
                            RepoDetailView(preview: repo)
                        } label: {
                            RepoRow(repo: repo)
                        }
                    }
                }

                if let page = nextPage {
                    Section {
                        Button(loading ? "加载中…" : "加载更多") {
                            Task { await loadMore(page) }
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
        .navigationTitle(source == .mine ? "我的仓库" : "星标")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text(source == .mine ? "过滤我的仓库" : "过滤星标"))
        .toolbar {
            if source == .mine {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if app.requireToken() { showCreate = true }
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("新建仓库")
                }
            }
        }
        .refreshable { await reload() }
        .task {
            guard app.tokenSaved, repos.isEmpty else { return }
            await reload()
        }
        .onChange(of: app.tokenSaved) { _, signedIn in
            if signedIn {
                Task { await reload() }
            } else {
                repos = []
                nextPage = nil
            }
        }
        .onChange(of: source) { _, _ in
            repos = []
            nextPage = nil
            Task { await reload() }
        }
        .sheet(isPresented: $showCreate) {
            CreateRepoSheet { Task { await reload() } }
        }
    }

    private func reload() async {
        guard app.tokenSaved else {
            repos = []
            error = ""
            return
        }
        loading = true
        error = ""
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
            let result = source == .mine ? try await app.client.listRepos(page: page) : try await app.client.listStarred(page: page)
            repos.append(contentsOf: result.items)
            nextPage = result.nextPage
        } catch {
            app.flash(lanMessage(error), good: false)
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
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
            }

            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    quickLink("代码", "chevron.left.forwardslash.chevron.right") {
                        CodeBrowser(repo: shown, branch: BranchMemory.branch(for: shown.fullName, fallback: shown.defaultBranch), path: "")
                    }
                    quickLink("说明", "doc.text") {
                        ReadmeView(repo: shown)
                    }
                    quickLink("议题", "circle.circle") {
                        IssueListView(repo: shown)
                    }
                    quickLink("合并请求", "arrow.triangle.merge") {
                        PullListView(repo: shown)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
            }

            Section("更多") {
                NavigationLink {
                    CommitListView(repo: shown, branch: BranchMemory.branch(for: shown.fullName, fallback: shown.defaultBranch))
                } label: {
                    Label("提交", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                NavigationLink {
                    BranchListView(repo: shown)
                } label: {
                    Label("分支", systemImage: "arrow.triangle.branch")
                }
                NavigationLink {
                    TagsView(repo: shown)
                } label: {
                    Label("标签", systemImage: "tag")
                }
                NavigationLink {
                    ReleasesView(repo: shown)
                } label: {
                    Label("发行版", systemImage: "shippingbox")
                }
                NavigationLink {
                    ActionsListView(repo: shown)
                } label: {
                    Label("Actions", systemImage: "play.circle")
                }
                NavigationLink {
                    WikiView(repo: shown)
                } label: {
                    Label("Wiki", systemImage: "book")
                }
                NavigationLink {
                    ProjectsView(repo: shown)
                } label: {
                    Label("项目", systemImage: "rectangle.3.group")
                }
            }

            Section {
                ForEach(cloneChoices, id: \.url) { choice in
                    Button {
                        copyText(choice.url)
                        app.flash("已复制 \(choice.name) 克隆地址")
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(choice.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(LanTheme.text)
                                Text(choice.url)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(LanTheme.secondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: "doc.on.doc")
                                .font(.footnote)
                                .foregroundStyle(LanTheme.accent)
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("克隆地址")
            } footer: {
                Text("这些地址不含令牌。第三方前缀只适合公开仓库。")
            }

            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle(shown.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { await toggleStar() }
                } label: {
                    Image(systemName: starred ? "star.fill" : "star")
                        .foregroundStyle(starred ? LanTheme.accent : LanTheme.secondary)
                }
                .accessibilityLabel(starred ? "取消星标" : "加星标")
                Menu {
                    Button(starred ? "取消星标" : "星标") { Task { await toggleStar() } }
                    Button("派生到我的账号") { Task { await fork() } }
                    Button("编辑简介") {
                        guard app.requireToken() else { return }
                        descriptionDraft = shown.description ?? ""
                        editing = true
                    }
                    if let url = shown.htmlUrl {
                        Button("在浏览器打开") { openURL(url) }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                AvatarView(url: shown.owner.avatarUrl, name: shown.owner.login, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown.owner.login)
                        .font(.subheadline)
                        .foregroundStyle(LanTheme.secondary)
                    Text(shown.name)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(LanTheme.text)
                }
                Spacer(minLength: 0)
                if shown.isPrivate {
                    Pill(text: "私有", color: LanTheme.secondary)
                }
            }
            Text(shown.description?.isEmpty == false ? shown.description! : "还没有简介")
                .font(.subheadline)
                .foregroundStyle(shown.description?.isEmpty == false ? LanTheme.text : LanTheme.tertiary)
            HStack(spacing: 14) {
                Label(lanCount(shown.stargazersCount), systemImage: "star")
                Label(lanCount(shown.forksCount), systemImage: "arrow.triangle.branch")
                Label(lanCount(shown.openIssuesCount), systemImage: "smallcircle.filled.circle")
                if let language = shown.language, !language.isEmpty {
                    Text(language)
                }
            }
            .font(.caption)
            .foregroundStyle(LanTheme.secondary)
        }
    }

    private func quickLink<Destination: View>(_ title: String, _ symbol: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(LanTheme.accent)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LanTheme.text)
            }
            .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
            .padding(14)
            .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(LanTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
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
            List {
                Section {
                    TextField("仓库名", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("简介（可选）", text: $about, axis: .vertical)
                        .lineLimit(3...6)
                } header: {
                    Text("基本信息")
                } footer: {
                    if !name.isEmpty && !valid {
                        Text("仓库名只能包含字母、数字、点、下划线和连字符。")
                    }
                }

                Section("选项") {
                    Toggle("私有仓库", isOn: $isPrivate)
                        .tint(LanTheme.accent)
                    Toggle("添加 README", isOn: $readme)
                        .tint(LanTheme.accent)
                }

                if !error.isEmpty {
                    Section {
                        InlineNotice(text: error, tone: .error)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                }

                Section {
                    Button {
                        Task { await create() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy {
                                ProgressView()
                            } else {
                                Text("创建")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                    }
                    .disabled(!valid || busy)
                }
            }
            .listStyle(.insetGrouped)
            .lanListBackground()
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
            self.error = createRepoMessage(error)
        }
    }
}

private func createRepoMessage(_ error: Error) -> String {
    let text = lanMessage(error)
    if text.localizedCaseInsensitiveContains("Resource not accessible by personal access token") {
        return "这个令牌没有新建仓库的权限。私有仓库需要经典令牌并勾选 repo；细粒度令牌通常不能新建仓库。"
    }
    return text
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
            List {
                Section {
                    TextField("简介", text: $text, axis: .vertical)
                        .lineLimit(4...8)
                } footer: {
                    Text("留空会清除仓库简介。")
                }
                if !error.isEmpty {
                    Section {
                        InlineNotice(text: error, tone: .error)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                }
            }
            .listStyle(.insetGrouped)
            .lanListBackground()
            .navigationTitle("编辑简介")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "保存中" : "保存") { Task { await save() } }
                        .disabled(busy)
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
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                ForEach(branches) { branch in
                    Button {
                        current = branch.name
                        BranchMemory.save(branch.name, fullName: repo.fullName)
                        app.flash("代码将使用 \(branch.name)")
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(branch.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(LanTheme.text)
                                if let sha = branch.commit?.sha {
                                    Text(String(sha.prefix(7)))
                                        .font(.caption.monospaced())
                                        .foregroundStyle(LanTheme.tertiary)
                                }
                            }
                            Spacer()
                            if branch.protected { Pill(text: "保护", color: LanTheme.secondary) }
                            if branch.name == current {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(LanTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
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
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                ForEach(commits) { commit in
                    NavigationLink {
                        CommitDetailView(repo: repo, sha: commit.sha, preview: commit)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(commit.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(LanTheme.text)
                                .lineLimit(2)
                            HStack {
                                Text(commit.author?.login ?? commit.commit.author?.name ?? "未知")
                                Text(String(commit.sha.prefix(7))).font(.caption.monospaced())
                                Spacer()
                                Text(lanRelative(commit.commit.author?.parsedDate))
                            }
                            .font(.caption)
                            .foregroundStyle(LanTheme.tertiary)
                        }
                    }
                }
            }
            if let nextPage {
                Section {
                    Button("加载更早的提交") {
                        Task { await load(page: nextPage, reset: false) }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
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
                    .foregroundStyle(LanTheme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(shown.sha.prefix(12)))
                    .font(.caption.monospaced())
                    .foregroundStyle(LanTheme.tertiary)
                if !shown.files.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(shown.files.indices, id: \.self) { index in
                            let file = shown.files[index]
                            HStack {
                                Text(file.filename)
                                    .font(.subheadline.monospaced())
                                    .foregroundStyle(LanTheme.text)
                                    .lineLimit(2)
                                Spacer()
                                Text("+\(file.additions) -\(file.deletions)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(LanTheme.secondary)
                            }
                            .padding(.vertical, 9)
                            if index < shown.files.count - 1 {
                                Divider().overlay(LanTheme.separator)
                            }
                        }
                    }
                    .lanCard(padding: 12)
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
                    InlineNotice(text: "这条说明来自公开镜像，没有发送令牌。")
                    MarkdownBody(text: fallback)
                } else if let content {
                    MarkdownBody(text: content.textContent() ?? "这个 README 不是文本。")
                    if content.type == "file" {
                        NavigationLink {
                            FileScreen(repo: repo, branch: BranchMemory.branch(for: repo.fullName, fallback: repo.defaultBranch), path: content.path, name: content.name)
                        } label: {
                            Text("打开文件")
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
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
