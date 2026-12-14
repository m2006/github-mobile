import SwiftUI
import UIKit
import LanCore

struct NotificationsView: View {
    @EnvironmentObject private var app: AppModel
    @State private var items: [GHNotification] = []
    @State private var error = ""
    @State private var loading = false

    var body: some View {
        List {
            if !app.tokenSaved {
                Section {
                    StatusBlock(title: "通知需要登录", message: "在「设置」里保存个人访问令牌后就能看到 GitHub 通知。公开内容可以在「搜索」里浏览。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if loading && items.isEmpty {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if !error.isEmpty {
                Section {
                    StatusBlock(title: "通知没有读到", message: error) { Task { await load() } }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if items.isEmpty {
                Section {
                    StatusBlock(title: "没有通知", message: "有新的议题、合并请求或提及时会出现在这里。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(item.unread ? LanTheme.accent : Color.clear)
                                .frame(width: 8, height: 8)
                                .padding(.top, 6)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.subject.title)
                                    .font(.body.weight(item.unread ? .semibold : .regular))
                                    .foregroundStyle(LanTheme.text)
                                    .lineLimit(3)
                                Text("\(item.repository.fullName) · \(item.reason) · \(lanRelative(item.updatedAt))")
                                    .font(.caption)
                                    .foregroundStyle(LanTheme.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 3)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if item.unread {
                                Button {
                                    Task { await markRead(item) }
                                } label: {
                                    Label("已读", systemImage: "checkmark.circle")
                                }
                                .tint(LanTheme.accent)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("通知")
        .toolbar {
            if app.tokenSaved && items.contains(where: \.unread) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("全部已读") {
                        Task { await markAllRead() }
                    }
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard app.tokenSaved else { return }
        loading = true
        defer { loading = false }
        do {
            items = try await app.client.notifications()
            error = ""
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func markRead(_ item: GHNotification) async {
        do {
            try await app.client.markNotificationRead(id: item.id)
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].unread = false
            }
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }

    private func markAllRead() async {
        do {
            try await app.client.markAllNotificationsRead()
            for index in items.indices {
                items[index].unread = false
            }
            app.flash("已全部标为已读")
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }
}

struct TagsView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var tags: [GHTag] = []
    @State private var error = ""

    var body: some View {
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if tags.isEmpty {
                Section {
                    StatusBlock(title: "没有标签", message: "这个仓库还没有标签。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(tags) { tag in
                        HStack {
                            Text(tag.name)
                                .font(.body.weight(.medium))
                                .foregroundStyle(LanTheme.text)
                            Spacer()
                            if let sha = tag.commit?.sha {
                                Text(String(sha.prefix(7)))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(LanTheme.tertiary)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("标签")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do { tags = try await app.client.tags(owner: repo.owner.login, name: repo.name); error = "" }
        catch { self.error = lanMessage(error) }
    }
}

struct ReleasesView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var releases: [GHRelease] = []
    @State private var error = ""

    var body: some View {
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if releases.isEmpty {
                Section {
                    StatusBlock(title: "没有发行版", message: "这个仓库还没有发布版本。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(releases) { release in
                        NavigationLink {
                            ReleaseDetailView(release: release)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(release.name?.isEmpty == false ? release.name! : release.tagName)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(LanTheme.text)
                                HStack(spacing: 8) {
                                    Text(release.tagName)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(LanTheme.accent)
                                    Text(lanRelative(release.publishedAt))
                                        .font(.caption)
                                        .foregroundStyle(LanTheme.tertiary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("发行版")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do { releases = try await app.client.releases(owner: repo.owner.login, name: repo.name); error = "" }
        catch { self.error = lanMessage(error) }
    }
}

struct ReleaseDetailView: View {
    @EnvironmentObject private var app: AppModel
    var release: GHRelease
    @State private var busyID: Int?
    @State private var message = ""
    @State private var shareURL: URL?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(release.tagName)
                    .font(.subheadline.monospaced().weight(.semibold))
                    .foregroundStyle(LanTheme.accent)
                MarkdownBody(text: release.body ?? "")
                if !release.assets.isEmpty {
                    SectionLabel(text: "附件")
                    VStack(spacing: 0) {
                        ForEach(release.assets.indices, id: \.self) { index in
                            let asset = release.assets[index]
                            Button {
                                Task { await download(asset) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asset.name)
                                            .font(.subheadline)
                                            .foregroundStyle(LanTheme.text)
                                        Text(byteCount(asset.size))
                                            .font(.caption)
                                            .foregroundStyle(LanTheme.tertiary)
                                    }
                                    Spacer()
                                    if busyID == asset.id {
                                        ProgressView()
                                    } else {
                                        Image(systemName: "arrow.down.circle")
                                            .foregroundStyle(LanTheme.accent)
                                    }
                                }
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            .disabled(busyID != nil)
                            if index < release.assets.count - 1 {
                                Divider().overlay(LanTheme.separator)
                            }
                        }
                    }
                    .lanCard(padding: 14)
                }
                if !message.isEmpty {
                    InlineNotice(text: message, tone: .error)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle(release.tagName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL {
                ShareSheet(url: shareURL)
            }
        }
    }

    private func download(_ asset: GHReleaseAsset) async {
        guard let url = asset.browserDownloadUrl else {
            message = "这个附件没有下载地址。"
            return
        }
        busyID = asset.id
        message = ""
        defer { busyID = nil }
        do {
            let file = try await app.client.downloadReleaseAsset(from: url, fileName: asset.name)
            shareURL = file
            app.flash("已下载到本机，可以保存或分享")
        } catch {
            message = lanMessage(error)
        }
    }

    private func byteCount(_ size: Int) -> String {
        if size < 1024 { return "\(size) B" }
        if size < 1024 * 1024 { return String(format: "%.1f KB", Double(size) / 1024) }
        return String(format: "%.1f MB", Double(size) / 1024 / 1024)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ActionsListView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var runs: [GHWorkflowRun] = []
    @State private var error = ""

    var body: some View {
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if runs.isEmpty {
                Section {
                    StatusBlock(title: "没有运行记录", message: "这个仓库还没有公开的 Actions 运行记录。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(runs) { run in
                        NavigationLink {
                            ActionJobsView(repo: repo, run: run)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(run.displayTitle ?? run.name ?? "运行 \(run.runNumber)")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(LanTheme.text)
                                    .lineLimit(2)
                                Text("\(run.conclusion ?? run.status ?? "") · \(run.headBranch ?? "") · \(lanRelative(run.createdAt))")
                                    .font(.caption)
                                    .foregroundStyle(LanTheme.secondary)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("Actions")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do { runs = try await app.client.workflowRuns(owner: repo.owner.login, name: repo.name); error = "" }
        catch { self.error = lanMessage(error) }
    }
}

struct ActionJobsView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    var run: GHWorkflowRun
    @State private var jobs: [GHWorkflowJob] = []
    @State private var error = ""

    var body: some View {
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if jobs.isEmpty {
                Section {
                    StatusBlock(title: "没有作业", message: "这次运行没有返回作业信息。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(jobs) { job in
                        HStack {
                            Text(job.name)
                                .foregroundStyle(LanTheme.text)
                            Spacer()
                            Text(job.conclusion ?? job.status ?? "")
                                .font(.caption)
                                .foregroundStyle(LanTheme.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("作业")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do { jobs = try await app.client.workflowJobs(owner: repo.owner.login, name: repo.name, runID: run.id); error = "" }
        catch { self.error = lanMessage(error) }
    }
}

struct WikiView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var pages: [GHContent] = []
    @State private var error = ""

    var body: some View {
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if pages.filter({ $0.type == "file" }).isEmpty {
                Section {
                    StatusBlock(title: "没有公开 Wiki", message: "这个仓库没有可读取的 Wiki 页面。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(pages.filter { $0.type == "file" }) { page in
                        NavigationLink {
                            WikiPageView(owner: repo.owner.login, repo: repo.name, path: page.path, name: page.name)
                        } label: {
                            Text(page.name)
                                .foregroundStyle(LanTheme.text)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("Wiki")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do { pages = try await app.client.wikiPages(owner: repo.owner.login, name: repo.name); error = "" }
        catch {
            let text = lanMessage(error)
            self.error = text.contains("没有找到") ? "这个仓库没有公开 Wiki。" : text
        }
    }
}

struct ProjectsView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var projects: [GHProject] = []
    @State private var error = ""

    var body: some View {
        List {
            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if projects.isEmpty {
                Section {
                    StatusBlock(title: "没有经典 Projects", message: "这个仓库没有可读取的经典 Projects。Projects v2 没有对等的 REST 列表接口。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(projects) { project in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(project.name)
                                .font(.body.weight(.medium))
                                .foregroundStyle(LanTheme.text)
                            Text(project.state)
                                .font(.caption)
                                .foregroundStyle(LanTheme.secondary)
                            if let body = project.body, !body.isEmpty {
                                Text(body)
                                    .font(.footnote)
                                    .foregroundStyle(LanTheme.secondary)
                                    .lineLimit(3)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("项目")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do { projects = try await app.client.projects(owner: repo.owner.login, name: repo.name); error = "" }
        catch { self.error = lanMessage(error) }
    }
}

struct ChangesView: View {
    @EnvironmentObject private var app: AppModel
    @State private var message = "更新多个文件"
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        List {
            if app.drafts.isEmpty {
                Section {
                    StatusBlock(title: "没有待提交的文件", message: "编辑文件时点「加入本次提交」。")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                ForEach(grouped, id: \.key) { group in
                    Section(group.key) {
                        ForEach(group.items) { draft in
                            HStack {
                                Text(draft.path)
                                    .font(.subheadline.monospaced())
                                    .foregroundStyle(LanTheme.text)
                                    .lineLimit(2)
                                Spacer()
                                Button("移除", role: .destructive) {
                                    app.unstage(draft.id)
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }
                }

                Section {
                    TextField("提交说明", text: $message)
                } footer: {
                    Text("这些文件会通过 Git Data API 打成一次提交。")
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
                        Task { await commitAll() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("提交全部").font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(busy)
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("更改")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var grouped: [(key: String, items: [FileDraft])] {
        let keys = Array(Set(app.drafts.map { "\($0.owner)/\($0.repo) @ \($0.branch)" })).sorted()
        return keys.map { key in
            (key, app.drafts.filter { "\($0.owner)/\($0.repo) @ \($0.branch)" == key })
        }
    }

    private func commitAll() async {
        guard app.requireToken() else { return }
        let note = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { error = "写一句提交说明"; return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            for group in grouped {
                guard let first = group.items.first else { continue }
                let sha = try await app.client.commitFiles(
                    owner: first.owner,
                    name: first.repo,
                    branch: first.branch,
                    message: note,
                    files: group.items.map { ($0.path, $0.text) }
                )
                for item in group.items { app.unstage(item.id) }
                app.flash("已提交 \(String(sha.prefix(7)))")
            }
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct WikiPageView: View {
    @EnvironmentObject private var app: AppModel
    var owner: String
    var repo: String
    var path: String
    var name: String
    @State private var text = ""
    @State private var error = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !error.isEmpty {
                    InlineNotice(text: error, tone: .error)
                } else if text.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    MarkdownBody(text: text)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        for ref in ["master", "main"] {
            if let payload = try? await app.client.contents(owner: owner, name: repo + ".wiki", path: path, ref: ref),
               case .file(let file) = payload,
               let decoded = file.textContent() {
                text = decoded
                error = ""
                return
            }
        }
        error = "没有读到这一页。"
    }
}
