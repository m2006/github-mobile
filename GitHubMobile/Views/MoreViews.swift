import SwiftUI
import UIKit
import LanCore

struct NotificationsView: View {
    @EnvironmentObject private var app: AppModel
    @State private var items: [GHNotification] = []
    @State private var error = ""
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !app.tokenSaved {
                    StatusBlock(title: "通知需要令牌", message: "GitHub 的通知接口必须登录。公开仓库、用户和代码在「搜索」。")
                } else if loading && items.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
                } else if !error.isEmpty {
                    StatusBlock(title: "通知没有读到", message: error) { Task { await load() } }
                } else if items.isEmpty {
                    StatusBlock(title: "没有通知", message: "接口返回的就是空列表。")
                } else {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.subject.type).font(.caption.weight(.semibold)).foregroundStyle(LanTheme.accent)
                                Spacer()
                                if item.unread { Circle().fill(LanTheme.accent).frame(width: 8, height: 8) }
                            }
                            Text(item.subject.title).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text)
                            Text("\(item.repository.fullName) · \(item.reason) · \(lanRelative(item.updatedAt))")
                                .font(.caption)
                                .foregroundStyle(LanTheme.tertiary)
                        }
                        .lanCard()
                    }
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle("通知")
        .navigationBarTitleDisplayMode(.large)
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
}

struct TagsView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var tags: [GHTag] = []
    @State private var error = ""

    var body: some View {
        resourceList(title: "标签", error: error, isEmpty: tags.isEmpty, empty: "没有标签") {
            ForEach(tags) { tag in
                HStack {
                    Text(tag.name).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text)
                    Spacer()
                    if let sha = tag.commit?.sha {
                        Text(String(sha.prefix(7))).font(.caption.monospaced()).foregroundStyle(LanTheme.tertiary)
                    }
                }
                .lanCard()
            }
        }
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
        resourceList(title: "发行版", error: error, isEmpty: releases.isEmpty, empty: "没有发行版") {
            ForEach(releases) { release in
                NavigationLink { ReleaseDetailView(release: release) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(release.name?.isEmpty == false ? release.name! : release.tagName)
                            .font(.body.weight(.semibold)).foregroundStyle(LanTheme.text)
                        Text(release.tagName).font(.caption.monospaced()).foregroundStyle(LanTheme.accent)
                        Text(lanRelative(release.publishedAt)).font(.caption).foregroundStyle(LanTheme.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lanCard()
                }
                .buttonStyle(.plain)
            }
        }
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
            VStack(alignment: .leading, spacing: 12) {
                Text(release.tagName).font(.headline).foregroundStyle(LanTheme.accent)
                MarkdownBody(text: release.body ?? "")
                if !release.assets.isEmpty {
                    SectionLabel(text: "附件")
                    ForEach(release.assets) { asset in
                        Button {
                            Task { await download(asset) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(asset.name).font(.subheadline).foregroundStyle(LanTheme.text)
                                    Text(byteCount(asset.size)).font(.caption).foregroundStyle(LanTheme.tertiary)
                                }
                                Spacer()
                                if busyID == asset.id {
                                    ProgressView()
                                } else {
                                    Image(systemName: "arrow.down.circle").foregroundStyle(LanTheme.accent)
                                }
                            }
                            .lanCard()
                        }
                        .buttonStyle(.plain)
                        .disabled(busyID != nil)
                    }
                }
                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundStyle(LanTheme.danger)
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
        resourceList(title: "Actions", error: error, isEmpty: runs.isEmpty, empty: "没有公开的运行记录") {
            ForEach(runs) { run in
                NavigationLink { ActionJobsView(repo: repo, run: run) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(run.displayTitle ?? run.name ?? "运行 \(run.runNumber)")
                            .font(.body.weight(.semibold)).foregroundStyle(LanTheme.text).lineLimit(2)
                        Text("\(run.conclusion ?? run.status ?? "") · \(run.headBranch ?? "") · \(lanRelative(run.createdAt))")
                            .font(.caption).foregroundStyle(LanTheme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lanCard()
                }
                .buttonStyle(.plain)
            }
        }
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
        resourceList(title: "作业", error: error, isEmpty: jobs.isEmpty, empty: "没有作业") {
            ForEach(jobs) { job in
                HStack {
                    Text(job.name).foregroundStyle(LanTheme.text)
                    Spacer()
                    Text(job.conclusion ?? job.status ?? "").font(.caption).foregroundStyle(LanTheme.secondary)
                }
                .lanCard()
            }
        }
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
        resourceList(title: "Wiki", error: error, isEmpty: pages.isEmpty, empty: "没有公开 Wiki") {
                ForEach(pages.filter { $0.type == "file" }) { page in
                NavigationLink {
                    WikiPageView(owner: repo.owner.login, repo: repo.name, path: page.path, name: page.name)
                } label: {
                    Text(page.name).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(LanTheme.text).lanCard()
                }
                .buttonStyle(.plain)
            }
        }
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
        resourceList(title: "项目", error: error, isEmpty: projects.isEmpty, empty: "没有经典 Projects") {
            ForEach(projects) { project in
                VStack(alignment: .leading, spacing: 6) {
                    Text(project.name).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text)
                    Text(project.state).font(.caption).foregroundStyle(LanTheme.secondary)
                    if let body = project.body, !body.isEmpty {
                        Text(body).font(.footnote).foregroundStyle(LanTheme.tertiary).lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lanCard()
            }
        }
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
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("这些文件会用 Git Data API 打成一次提交：先建 blob，再基于当前分支建 tree 和 commit，最后移动分支指针。没有令牌不会发出请求。")
                    .font(.footnote)
                    .foregroundStyle(LanTheme.secondary)
                if app.drafts.isEmpty {
                    StatusBlock(title: "没有待提交的文件", message: "编辑文件时点「加入本次提交」。")
                } else {
                    ForEach(grouped, id: \.key) { group in
                        Text(group.key).font(.caption.weight(.semibold)).foregroundStyle(LanTheme.tertiary)
                        ForEach(group.items) { draft in
                            HStack {
                                Text(draft.path).font(.subheadline.monospaced()).foregroundStyle(LanTheme.text).lineLimit(2)
                                Spacer()
                                Button("移除") { app.unstage(draft.id) }
                                    .font(.caption.weight(.semibold))
                            }
                            .lanCard()
                        }
                    }
                    TextField("提交说明", text: $message)
                        .padding(12)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(LanTheme.danger) }
                    Button { Task { await commitAll() } } label: {
                        if busy { ProgressView().tint(LanTheme.accentInk) } else { Text("提交全部") }
                    }
                    .buttonStyle(PrimaryButtonStyle(enabled: !busy))
                    .disabled(busy)
                }
            }
            .padding(16)
        }
        .lanScreen()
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
                    Text(error).foregroundStyle(LanTheme.danger)
                } else if text.isEmpty {
                    ProgressView()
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

private struct ResourceList<Content: View>: View {
    var title: String
    var error: String
    var isEmpty: Bool
    var empty: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !error.isEmpty {
                    StatusBlock(title: title, message: error)
                } else if isEmpty {
                    Text(empty).foregroundStyle(LanTheme.secondary).padding(.top, 12)
                } else {
                    content
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private func resourceList<Content: View>(title: String, error: String, isEmpty: Bool, empty: String, @ViewBuilder content: () -> Content) -> some View {
    ResourceList(title: title, error: error, isEmpty: isEmpty, empty: empty, content: content())
}
