import SwiftUI
import LanCore

struct IssueListView: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    @State private var issues: [GHIssue] = []
    @State private var state = "open"
    @State private var error = ""
    @State private var loading = false
    @State private var nextPage: Int?
    @State private var creating = false

    private var visible: [GHIssue] {
        issues.filter { !$0.isPullRequest }
    }

    var body: some View {
        List {
            Section {
                Picker("状态", selection: $state) {
                    Text("打开").tag("open")
                    Text("已关闭").tag("closed")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
            }

            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if loading && visible.isEmpty {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if visible.isEmpty {
                Section {
                    StatusBlock(
                        title: state == "open" ? "没有打开的议题" : "没有已关闭的议题",
                        message: state == "open" ? "点右上角可以新建一个议题。" : "关闭后的议题会出现在这里。"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(visible) { issue in
                        NavigationLink {
                            IssueDetailView(repo: repo, number: issue.number, preview: issue)
                        } label: {
                            issueRow(issue)
                        }
                    }
                }
                if nextPage != nil {
                    Section {
                        Button(loading ? "加载中…" : "加载更多") {
                            Task { await load(reset: false) }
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
        .navigationTitle("议题")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if app.requireToken() { creating = true }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel("新建议题")
            }
        }
        .task(id: state) { await load(reset: true) }
        .refreshable { await load(reset: true) }
        .sheet(isPresented: $creating) {
            NewIssueSheet(repo: repo) { Task { await load(reset: true) } }
        }
    }

    private func issueRow(_ issue: GHIssue) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: issue.state == "open" ? "circle.circle" : "checkmark.circle")
                .font(.subheadline)
                .foregroundStyle(issue.state == "open" ? LanTheme.accent : LanTheme.tertiary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(issue.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(LanTheme.text)
                    .lineLimit(3)
                HStack(spacing: 8) {
                    Text("#\(issue.number)")
                        .font(.caption.monospaced())
                        .foregroundStyle(LanTheme.tertiary)
                    if !issue.labels.isEmpty {
                        Text(issue.labels.prefix(2).map(\.name).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(LanTheme.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if issue.comments > 0 {
                        Label("\(issue.comments)", systemImage: "bubble.right")
                            .font(.caption)
                            .foregroundStyle(LanTheme.tertiary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func load(reset: Bool) async {
        if !reset {
            guard nextPage != nil else { return }
        }
        loading = true
        defer { loading = false }
        let page = reset ? 1 : (nextPage ?? 1)
        do {
            let result = try await app.client.issues(owner: repo.owner.login, name: repo.name, state: state, page: page)
            issues = reset ? result.items : issues + result.items
            nextPage = result.nextPage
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
    @State private var closing = false

    private var shown: GHIssue { issue ?? preview }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: shown.state == "open" ? "circle.circle" : "checkmark.circle")
                                .foregroundStyle(shown.state == "open" ? LanTheme.accent : LanTheme.tertiary)
                            Text("#\(shown.number)")
                                .font(.caption.monospaced())
                                .foregroundStyle(LanTheme.tertiary)
                            Spacer()
                            if let login = shown.user?.login {
                                Text(login)
                                    .font(.caption)
                                    .foregroundStyle(LanTheme.secondary)
                            }
                        }
                        Text(shown.title)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(LanTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if !shown.labels.isEmpty {
                            Text(shown.labels.map(\.name).joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(LanTheme.secondary)
                        }
                        MarkdownBody(text: shown.body ?? "")
                    }
                    .lanCard(padding: 16)

                    if !comments.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionLabel(text: "评论 \(comments.count)")
                            ForEach(comments.indices, id: \.self) { index in
                                let comment = comments[index]
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        AvatarView(url: comment.user?.avatarUrl, name: comment.user?.login ?? "某", size: 22)
                                        Text(comment.user?.login ?? "某人")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(LanTheme.text)
                                        Spacer()
                                        Text(lanRelative(comment.createdAt))
                                            .font(.caption)
                                            .foregroundStyle(LanTheme.tertiary)
                                    }
                                    MarkdownBody(text: comment.body)
                                }
                                .padding(.vertical, 4)
                                if index < comments.count - 1 {
                                    Divider().overlay(LanTheme.separator)
                                }
                            }
                        }
                        .lanCard(padding: 14)
                    }

                    if !error.isEmpty {
                        InlineNotice(text: error, tone: .error)
                    }
                }
                .padding(16)
            }
            composer
        }
        .background(LanTheme.bg.ignoresSafeArea())
        .navigationTitle("议题")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(shown.state == "open" ? "关闭" : "重新打开") {
                    guard app.requireToken() else { return }
                    closing = true
                }
                .disabled(closing)
            }
        }
        .confirmationDialog(shown.state == "open" ? "关闭这个议题？" : "重新打开这个议题？", isPresented: $closing, titleVisibility: .visible) {
            Button(shown.state == "open" ? "关闭" : "重新打开") { Task { await toggle() } }
            Button("取消", role: .cancel) {}
        }
        .task { await load() }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("写评论", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .lanGlassField()
            Button(busy ? "…" : "发送") { Task { await send() } }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LanTheme.accent)
                .padding(.vertical, 10)
                .disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(LanTheme.surface)
        .overlay(alignment: .top) {
            Divider().overlay(LanTheme.separator)
        }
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
            List {
                Section("议题") {
                    TextField("标题", text: $title)
                    TextField("说明（支持 Markdown）", text: $bodyText, axis: .vertical)
                        .lineLimit(5...12)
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
                            if busy { ProgressView() } else { Text("发布议题").font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
            }
            .listStyle(.insetGrouped)
            .lanListBackground()
            .navigationTitle("新建议题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    private func create() async {
        guard app.requireToken() else { return }
        busy = true
        error = ""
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
    @State private var loading = false
    @State private var nextPage: Int?
    @State private var creating = false

    var body: some View {
        List {
            Section {
                Picker("状态", selection: $state) {
                    Text("打开").tag("open")
                    Text("已关闭").tag("closed")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
            }

            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else if loading && pulls.isEmpty {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if pulls.isEmpty {
                Section {
                    StatusBlock(
                        title: "没有合并请求",
                        message: state == "open" ? "点右上角可以新建一个合并请求。" : "关闭或合并后的请求会出现在这里。"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(pulls) { pull in
                        NavigationLink {
                            PullDetailView(repo: repo, number: pull.number, preview: pull)
                        } label: {
                            pullRow(pull)
                        }
                    }
                }
                if nextPage != nil {
                    Section {
                        Button(loading ? "加载中…" : "加载更多") {
                            Task { await load(reset: false) }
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
        .navigationTitle("合并请求")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if app.requireToken() { creating = true }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel("新建合并请求")
            }
        }
        .task(id: state) { await load(reset: true) }
        .refreshable { await load(reset: true) }
        .sheet(isPresented: $creating) {
            NewPullSheet(repo: repo) { Task { await load(reset: true) } }
        }
    }

    private func pullRow(_ pull: GHPull) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: pull.merged ? "arrow.triangle.merge" : (pull.state == "open" ? "arrow.triangle.pull" : "checkmark.circle"))
                    .font(.subheadline)
                    .foregroundStyle(pull.state == "open" && !pull.merged ? LanTheme.accent : LanTheme.tertiary)
                    .padding(.top, 2)
                Text(pull.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(LanTheme.text)
                    .lineLimit(3)
            }
            HStack(spacing: 8) {
                Text("#\(pull.number)")
                    .font(.caption.monospaced())
                if pull.draft { Text("草稿") }
                if pull.merged { Text("已合并") }
                if let head = pull.head?.ref, let base = pull.base?.ref {
                    Text("\(head) → \(base)").font(.caption.monospaced())
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(LanTheme.tertiary)
            .padding(.leading, 24)
        }
        .padding(.vertical, 2)
    }

    private func load(reset: Bool) async {
        if !reset {
            guard nextPage != nil else { return }
        }
        loading = true
        defer { loading = false }
        let page = reset ? 1 : (nextPage ?? 1)
        do {
            let result = try await app.client.pulls(owner: repo.owner.login, name: repo.name, state: state, page: page)
            pulls = reset ? result.items : pulls + result.items
            nextPage = result.nextPage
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
    @State private var reviewing = false
    @State private var showReviewForm = false

    private var shown: GHPull { pull ?? preview }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !files.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel(text: "文件 \(files.count)")
                            ForEach(files.indices, id: \.self) { index in
                                let file = files[index]
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(file.filename)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(LanTheme.text)
                                            .lineLimit(2)
                                        Spacer()
                                        Text("+\(file.additions) -\(file.deletions)")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(LanTheme.secondary)
                                    }
                                    if let patch = file.patch, !patch.isEmpty {
                                        Text(patch)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(LanTheme.secondary)
                                            .lineLimit(10)
                                            .textSelection(.enabled)
                                    }
                                }
                                if index < files.count - 1 {
                                    Divider().overlay(LanTheme.separator)
                                }
                            }
                        }
                        .lanCard(padding: 14)
                    }

                    if !reviews.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel(text: "行内评论 \(reviews.count)")
                            ForEach(reviews.indices, id: \.self) { index in
                                let review = reviews[index]
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(review.path)\(review.line.map { ":\($0)" } ?? "")")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(LanTheme.accent)
                                    Text(review.user?.login ?? "")
                                        .font(.caption)
                                        .foregroundStyle(LanTheme.tertiary)
                                    Text(review.body)
                                        .font(.subheadline)
                                        .foregroundStyle(LanTheme.text)
                                        .textSelection(.enabled)
                                }
                                if index < reviews.count - 1 {
                                    Divider().overlay(LanTheme.separator)
                                }
                            }
                        }
                        .lanCard(padding: 14)
                    }

                    DisclosureGroup(isExpanded: $showReviewForm) {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("文件路径", text: $reviewPath)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(10)
                                .lanGlassField()
                            TextField("行号", text: $reviewLine)
                                .keyboardType(.numberPad)
                                .padding(10)
                                .lanGlassField()
                            TextField("评论内容", text: $reviewBody, axis: .vertical)
                                .lineLimit(2...5)
                                .padding(10)
                                .lanGlassField()
                            Button("发表行内评论") { Task { await sendReview() } }
                                .buttonStyle(QuietButtonStyle())
                            Text(app.tokenSaved ? "评论只发送给 GitHub 官方接口。" : "没有令牌时只能查看，不能发表评论。")
                                .font(.caption)
                                .foregroundStyle(LanTheme.tertiary)
                        }
                        .padding(.top, 8)
                    } label: {
                        Label("写行内评论", systemImage: "text.bubble")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(LanTheme.text)
                    }
                    .lanCard(padding: 14)

                    if !comments.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionLabel(text: "评论 \(comments.count)")
                            ForEach(comments.indices, id: \.self) { index in
                                let comment = comments[index]
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        AvatarView(url: comment.user?.avatarUrl, name: comment.user?.login ?? "某", size: 22)
                                        Text(comment.user?.login ?? "某人")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(LanTheme.text)
                                        Spacer()
                                        Text(lanRelative(comment.createdAt))
                                            .font(.caption)
                                            .foregroundStyle(LanTheme.tertiary)
                                    }
                                    MarkdownBody(text: comment.body)
                                }
                                if index < comments.count - 1 {
                                    Divider().overlay(LanTheme.separator)
                                }
                            }
                        }
                        .lanCard(padding: 14)
                    }

                    if shown.state == "open" && !shown.merged {
                        VStack(spacing: 10) {
                            Button("提交审查") { reviewing = true }
                                .buttonStyle(QuietButtonStyle())
                            Button("合并到目标分支") { confirmMerge = true }
                                .buttonStyle(QuietButtonStyle())
                        }
                    }
                    if !error.isEmpty {
                        InlineNotice(text: error, tone: .error)
                    }
                }
                .padding(16)
            }
            composer
        }
        .background(LanTheme.bg.ignoresSafeArea())
        .navigationTitle("合并请求")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("选择合并方式", isPresented: $confirmMerge, titleVisibility: .visible) {
            Button("创建合并提交") { Task { await merge(method: "merge") } }
            Button("压缩合并") { Task { await merge(method: "squash") } }
            Button("变基合并") { Task { await merge(method: "rebase") } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("合并后会写入目标分支。")
        }
        .sheet(isPresented: $reviewing) {
            ReviewSheet(repo: repo, number: number) {
                app.flash("审查已提交")
                Task { await load() }
            }
        }
        .task { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: shown.merged ? "arrow.triangle.merge" : "arrow.triangle.pull")
                    .foregroundStyle(shown.merged ? LanTheme.tertiary : LanTheme.accent)
                Text("#\(shown.number)")
                    .font(.caption.monospaced())
                    .foregroundStyle(LanTheme.tertiary)
                if shown.draft { Pill(text: "草稿", color: LanTheme.secondary) }
                if shown.merged { Pill(text: "已合并", color: LanTheme.secondary) }
                Spacer()
            }
            Text(shown.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(LanTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            if let head = shown.head?.ref, let base = shown.base?.ref {
                Text("\(head) → \(base)")
                    .font(.subheadline.monospaced())
                    .foregroundStyle(LanTheme.accent)
            }
            Text("\(shown.commits) 个提交 · \(shown.changedFiles) 个文件")
                .font(.caption)
                .foregroundStyle(LanTheme.tertiary)
            MarkdownBody(text: shown.body ?? "")
        }
        .lanCard(padding: 16)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("写评论", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .lanGlassField()
            Button("发送") { Task { await send() } }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LanTheme.accent)
                .padding(.vertical, 10)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(LanTheme.surface)
        .overlay(alignment: .top) {
            Divider().overlay(LanTheme.separator)
        }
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

    private func merge(method: String) async {
        guard app.requireToken() else { return }
        do {
            try await app.client.mergePull(owner: repo.owner.login, name: repo.name, number: number, method: method)
            app.flash(method == "merge" ? "已合并" : (method == "squash" ? "已压缩合并" : "已变基合并"))
            await load()
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }
}

struct ReviewSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var repo: GHRepo
    var number: Int
    var onSubmitted: () -> Void
    @State private var event = "APPROVE"
    @State private var bodyText = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("结论", selection: $event) {
                        Text("批准").tag("APPROVE")
                        Text("请求修改").tag("REQUEST_CHANGES")
                        Text("评论").tag("COMMENT")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("审查结论")
                } footer: {
                    Text(event == "APPROVE" ? "批准这个合并请求。" : (event == "REQUEST_CHANGES" ? "请求作者修改后再合并。" : "只留下审查评论，不批准也不阻止。"))
                }

                Section {
                    TextField("审查说明", text: $bodyText, axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("说明")
                } footer: {
                    Text("请求修改时建议写明需要调整的地方。")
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
                        Task { await submit() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("提交审查").font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(busy)
                }
            }
            .listStyle(.insetGrouped)
            .lanListBackground()
            .navigationTitle("提交审查")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    private func submit() async {
        guard app.requireToken() else { return }
        if event == "REQUEST_CHANGES" && bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error = "请求修改时请写一句说明。"
            return
        }
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await app.client.submitReview(
                owner: repo.owner.login,
                name: repo.name,
                number: number,
                event: event,
                body: bodyText
            )
            onSubmitted()
            dismiss()
        } catch {
            self.error = lanMessage(error)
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
            List {
                Section("合并请求") {
                    TextField("标题", text: $title)
                    TextField("说明（支持 Markdown）", text: $bodyText, axis: .vertical)
                        .lineLimit(4...10)
                }
                Section {
                    TextField("head 分支", text: $head)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("base 分支", text: $base)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !branches.isEmpty {
                        Text("已有分支：" + branches.prefix(8).map(\.name).joined(separator: "、"))
                            .font(.caption)
                            .foregroundStyle(LanTheme.secondary)
                    }
                } header: {
                    Text("分支")
                } footer: {
                    Text("从 head 分支合并到 base 分支。")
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
                            if busy { ProgressView() } else { Text("创建合并请求").font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(busy)
                }
            }
            .listStyle(.insetGrouped)
            .lanListBackground()
            .navigationTitle("新建合并请求")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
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
