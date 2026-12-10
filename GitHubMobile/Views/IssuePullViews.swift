import SwiftUI
import LanCore

struct IssueListView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var issues: [GHIssue] = []
    @State private var state = "open"
    @State private var error = ""
    @State private var creating = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Picker("状态", selection: $state) {
                    Text("打开").tag("open")
                    Text("已关闭").tag("closed")
                }
                .pickerStyle(.segmented)
                if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger).font(.footnote) }
                let visible = issues.filter { !$0.isPullRequest }
                if visible.isEmpty && error.isEmpty {
                    Text(state == "open" ? "没有打开的议题" : "没有已关闭的议题")
                        .foregroundStyle(LanTheme.secondary)
                        .padding(.top, 20)
                }
                ForEach(visible) { issue in
                    NavigationLink { IssueDetailView(repo: repo, number: issue.number, preview: issue) } label: {
                        issueRow(issue)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle("议题")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if app.requireToken() { creating = true }
                } label: { Image(systemName: "plus") }
            }
        }
        .task(id: state) { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $creating) { NewIssueSheet(repo: repo) { Task { await load() } } }
    }

    private func issueRow(_ issue: GHIssue) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Pill(text: issue.state == "open" ? "打开" : "关闭", color: issue.state == "open" ? LanTheme.accent : LanTheme.secondary)
                Text("#\(issue.number)").font(.caption.monospaced()).foregroundStyle(LanTheme.tertiary)
                Spacer()
                Label("\(issue.comments)", systemImage: "bubble.right").font(.caption).foregroundStyle(LanTheme.tertiary)
            }
            Text(issue.title).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text).lineLimit(3)
            if !issue.labels.isEmpty {
                HStack(spacing: 6) {
                    ForEach(issue.labels.prefix(3)) { label in
                        Text(label.name)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(LanTheme.accent)
                            .foregroundStyle(LanTheme.accentInk)
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .lanCard()
    }

    private func load() async {
        do {
            let page = try await app.client.issues(owner: repo.owner.login, name: repo.name, state: state, page: 1)
            issues = page.items
            error = ""
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct IssueDetailView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    var number: Int
    var preview: GHIssue
    @State private var issue: GHIssue?
    @State private var comments: [GHComment] = []
    @State private var draft = ""
    @State private var error = ""
    @State private var busy = false

    private var shown: GHIssue { issue ?? preview }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Pill(text: shown.state == "open" ? "打开" : "已关闭", color: shown.state == "open" ? LanTheme.accent : LanTheme.secondary)
                        Text("#\(shown.number)").font(.caption.monospaced()).foregroundStyle(LanTheme.tertiary)
                        Spacer()
                        Text(shown.user?.login ?? "").font(.caption).foregroundStyle(LanTheme.secondary)
                    }
                    Text(shown.title).font(.title3.weight(.bold))
                    MarkdownBody(text: shown.body ?? "")
                    ForEach(comments) { comment in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(comment.user?.login ?? "某人").font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(lanRelative(comment.createdAt)).font(.caption).foregroundStyle(LanTheme.tertiary)
                            }
                            MarkdownBody(text: comment.body)
                        }
                        .lanCard()
                    }
                    if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(LanTheme.danger) }
                }
                .padding(16)
            }
            composer
        }
        .lanScreen()
        .navigationTitle("议题")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(shown.state == "open" ? "关闭" : "重新打开") {
                    guard app.requireToken() else { return }
                    Task { await toggle() }
                }
            }
        }
        .task { await load() }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("写评论", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(10)
                .background(LanTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Button(busy ? "…" : "发送") { Task { await send() } }
                .font(.subheadline.weight(.bold))
                .disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(12)
        .background(LanTheme.bgRaised)
    }

    private func load() async {
        do {
            issue = try await app.client.issue(owner: repo.owner.login, name: repo.name, number: number)
            comments = try await app.client.comments(owner: repo.owner.login, name: repo.name, number: number)
            error = ""
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func send() async {
        guard app.requireToken() else { return }
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let comment = try await app.client.addComment(owner: repo.owner.login, name: repo.name, number: number, body: body)
            comments.append(comment)
            draft = ""
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func toggle() async {
        guard app.requireToken() else { return }
        let next = shown.state == "open" ? "closed" : "open"
        do {
            issue = try await app.client.setIssueState(owner: repo.owner.login, name: repo.name, number: number, state: next)
            app.flash(next == "closed" ? "已关闭" : "已重新打开")
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }
}

struct NewIssueSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var repo: GHRepo
    var onCreated: () -> Void
    @State private var title = ""
    @State private var bodyText = ""
    @State private var error = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("标题", text: $title)
                        .padding(12)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    TextField("说明", text: $bodyText, axis: .vertical)
                        .lineLimit(5...10)
                        .padding(12)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger).font(.footnote) }
                    Button { Task { await create() } } label: {
                        if busy { ProgressView().tint(LanTheme.accentInk) } else { Text("发布议题") }
                    }
                    .buttonStyle(PrimaryButtonStyle(enabled: !title.trimmingCharacters(in: .whitespaces).isEmpty && !busy))
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
                .padding(20)
            }
            .lanScreen()
            .navigationTitle("新建议题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }

    private func create() async {
        guard app.requireToken() else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await app.client.createIssue(
                owner: repo.owner.login,
                name: repo.name,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: bodyText
            )
            onCreated()
            dismiss()
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct PullListView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var pulls: [GHPull] = []
    @State private var state = "open"
    @State private var error = ""
    @State private var creating = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Picker("状态", selection: $state) {
                    Text("打开").tag("open")
                    Text("已关闭").tag("closed")
                }
                .pickerStyle(.segmented)
                if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger).font(.footnote) }
                if pulls.isEmpty && error.isEmpty {
                    Text("没有合并请求").foregroundStyle(LanTheme.secondary).padding(.top, 20)
                }
                ForEach(pulls) { pull in
                    NavigationLink { PullDetailView(repo: repo, number: pull.number, preview: pull) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Pill(text: pull.draft ? "草稿" : (pull.merged ? "已合并" : pull.state), color: LanTheme.accent)
                                Text("#\(pull.number)").font(.caption.monospaced()).foregroundStyle(LanTheme.tertiary)
                            }
                            Text(pull.title).font(.body.weight(.semibold)).foregroundStyle(LanTheme.text).lineLimit(3)
                            if let head = pull.head?.ref, let base = pull.base?.ref {
                                Text("\(head) → \(base)").font(.caption.monospaced()).foregroundStyle(LanTheme.secondary)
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
        .navigationTitle("合并请求")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if app.requireToken() { creating = true }
                } label: { Image(systemName: "plus") }
            }
        }
        .task(id: state) { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $creating) { NewPullSheet(repo: repo) { Task { await load() } } }
    }

    private func load() async {
        do {
            let page = try await app.client.pulls(owner: repo.owner.login, name: repo.name, state: state, page: 1)
            pulls = page.items
            error = ""
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct PullDetailView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    var number: Int
    var preview: GHPull
    @State private var pull: GHPull?
    @State private var comments: [GHComment] = []
    @State private var files: [GHPullFile] = []
    @State private var draft = ""
    @State private var reviews: [GHReviewComment] = []
    @State private var reviewBody = ""
    @State private var reviewPath = ""
    @State private var reviewLine = ""
    @State private var error = ""
    @State private var confirmMerge = false

    private var shown: GHPull { pull ?? preview }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(shown.title).font(.title3.weight(.bold))
                    if let head = shown.head?.ref, let base = shown.base?.ref {
                        Text("\(head) → \(base)").font(.subheadline.monospaced()).foregroundStyle(LanTheme.accent)
                    }
                    Text("\(shown.commits) 个提交 · \(shown.changedFiles) 个文件")
                        .font(.caption)
                        .foregroundStyle(LanTheme.tertiary)
                    MarkdownBody(text: shown.body ?? "")
                    if !files.isEmpty {
                        SectionLabel(text: "文件")
                        ForEach(files) { file in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(file.filename).font(.caption.monospaced()).lineLimit(2)
                                    Spacer()
                                    Text("+\(file.additions) -\(file.deletions)").font(.caption2.monospaced()).foregroundStyle(LanTheme.secondary)
                                }
                                if let patch = file.patch, !patch.isEmpty {
                                    Text(patch)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(LanTheme.secondary)
                                        .lineLimit(12)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                    if !reviews.isEmpty {
                        SectionLabel(text: "行内评论")
                        ForEach(reviews) { review in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(review.path)\(review.line.map { ":\($0)" } ?? "")")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(LanTheme.accent)
                                Text(review.user?.login ?? "").font(.caption).foregroundStyle(LanTheme.tertiary)
                                Text(review.body).font(.subheadline).foregroundStyle(LanTheme.text).textSelection(.enabled)
                            }
                            .lanCard()
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "写行内评论")
                        TextField("文件路径", text: $reviewPath)
                        TextField("行号", text: $reviewLine).keyboardType(.numberPad)
                        TextField("评论", text: $reviewBody, axis: .vertical).lineLimit(2...4)
                        Button("发表行内评论") { Task { await sendReview() } }
                            .buttonStyle(QuietButtonStyle())
                        Text(app.tokenSaved ? "写评论需要令牌，并且只发给官方。" : "没有令牌时只能看，不能发表。")
                            .font(.caption2)
                            .foregroundStyle(LanTheme.tertiary)
                    }
                    .padding(12)
                    .background(LanTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    ForEach(comments) { comment in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(comment.user?.login ?? "某人").font(.subheadline.weight(.semibold))
                            MarkdownBody(text: comment.body)
                        }
                        .lanCard()
                    }
                    if shown.state == "open" && !shown.merged {
                        Button("合并到目标分支") { confirmMerge = true }
                            .buttonStyle(QuietButtonStyle())
                    }
                    if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(LanTheme.danger) }
                }
                .padding(16)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("写评论", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(10)
                    .background(LanTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button("发送") { Task { await send() } }
                    .font(.subheadline.weight(.bold))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(12)
            .background(LanTheme.bgRaised)
        }
        .lanScreen()
        .navigationTitle("合并请求")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("合并后会写入目标分支。", isPresented: $confirmMerge, titleVisibility: .visible) {
            Button("合并", role: .destructive) { Task { await merge() } }
            Button("取消", role: .cancel) {}
        }
        .task { await load() }
    }

    private func load() async {
        do {
            pull = try await app.client.pull(owner: repo.owner.login, name: repo.name, number: number)
            comments = try await app.client.comments(owner: repo.owner.login, name: repo.name, number: number)
            files = try await app.client.pullFiles(owner: repo.owner.login, name: repo.name, number: number)
            reviews = (try? await app.client.reviewComments(owner: repo.owner.login, name: repo.name, number: number)) ?? []
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func sendReview() async {
        guard app.requireToken() else { return }
        guard let line = Int(reviewLine), !reviewPath.isEmpty, !reviewBody.isEmpty else {
            error = "需要文件路径、行号和评论内容。"
            return
        }
        let commitID = shown.head?.sha ?? ""
        guard !commitID.isEmpty else {
            error = "还没有这个合并请求的提交号。"
            return
        }
        do {
            let review = try await app.client.addReviewComment(
                owner: repo.owner.login,
                name: repo.name,
                number: number,
                body: reviewBody,
                commitID: commitID,
                path: reviewPath,
                line: line
            )
            reviews.append(review)
            reviewBody = ""
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func send() async {
        guard app.requireToken() else { return }
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        do {
            let comment = try await app.client.addComment(owner: repo.owner.login, name: repo.name, number: number, body: body)
            comments.append(comment)
            draft = ""
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func merge() async {
        guard app.requireToken() else { return }
        do {
            try await app.client.mergePull(owner: repo.owner.login, name: repo.name, number: number)
            app.flash("已合并")
            await load()
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }
}

struct NewPullSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var repo: GHRepo
    var onCreated: () -> Void
    @State private var title = ""
    @State private var bodyText = ""
    @State private var head = ""
    @State private var base = ""
    @State private var branches: [GHBranch] = []
    @State private var error = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("标题", text: $title)
                        .padding(12)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    TextField("说明", text: $bodyText, axis: .vertical)
                        .lineLimit(4...8)
                        .padding(12)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("从").font(.caption).foregroundStyle(LanTheme.tertiary)
                    TextField("head 分支", text: $head)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("合并到").font(.caption).foregroundStyle(LanTheme.tertiary)
                    TextField("base 分支", text: $base)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    if !branches.isEmpty {
                        Text("已有分支：" + branches.prefix(8).map(\.name).joined(separator: "、"))
                            .font(.caption)
                            .foregroundStyle(LanTheme.secondary)
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(LanTheme.danger).font(.footnote) }
                    Button { Task { await create() } } label: {
                        if busy { ProgressView().tint(LanTheme.accentInk) } else { Text("创建合并请求") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                }
                .padding(20)
            }
            .lanScreen()
            .navigationTitle("新建合并请求")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .task { await loadBranches() }
        }
    }

    private func loadBranches() async {
        base = repo.defaultBranch
        head = BranchMemory.branch(for: repo.fullName, fallback: repo.defaultBranch)
        branches = (try? await app.client.branches(owner: repo.owner.login, name: repo.name)) ?? []
    }

    private func create() async {
        guard app.requireToken() else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await app.client.createPull(
                owner: repo.owner.login,
                name: repo.name,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                head: head.trimmingCharacters(in: .whitespacesAndNewlines),
                base: base.trimmingCharacters(in: .whitespacesAndNewlines),
                body: bodyText
            )
            onCreated()
            dismiss()
        } catch {
            self.error = lanMessage(error)
        }
    }
}
