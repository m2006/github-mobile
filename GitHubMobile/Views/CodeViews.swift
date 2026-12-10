import SwiftUI
import UIKit
import LanCore

struct CodeBrowser: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    var branch: String
    var path: String
    @State private var items: [GHContent] = []
    @State private var error = ""
    @State private var loading = false
    @State private var filter = ""
    @State private var reloadToken = 0

    private var shown: [GHContent] {
        let trimmed = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = trimmed.isEmpty ? items : items.filter { $0.name.lowercased().contains(trimmed) }
        return base.sorted { lhs, rhs in
            if lhs.type == rhs.type { return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending }
            return lhs.type == "dir" && rhs.type != "dir"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(path.isEmpty ? branch : "\(branch) / \(path)")
                    .font(.caption.monospaced())
                    .foregroundStyle(LanTheme.tertiary)
                HStack {
                    Image(systemName: "line.3.horizontal.decrease").foregroundStyle(LanTheme.tertiary)
                    TextField("过滤当前目录", text: $filter)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(10)
                .background(LanTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                if loading && items.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                } else if !error.isEmpty {
                    StatusBlock(title: "目录没有打开", message: error) { Task { await load() } }
                } else if shown.isEmpty {
                    Text("这个目录是空的").foregroundStyle(LanTheme.secondary).padding(.top, 12)
                } else {
                    ForEach(shown) { item in
                        row(item)
                    }
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle(path.isEmpty ? "代码" : (path.split(separator: "/").last.map(String.init) ?? "代码"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if app.tokenSaved {
                    NavigationLink {
                        FileCommitView(repo: repo, branch: branch, directory: path, existingPath: nil, existingSHA: nil, initialText: "", reloadToken: $reloadToken)
                    } label: { Image(systemName: "plus") }
                } else {
                    Button { _ = app.requireToken() } label: { Image(systemName: "plus") }
                }
            }
        }
        .task(id: reloadToken) { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func row(_ item: GHContent) -> some View {
        if item.type == "dir" {
            NavigationLink {
                CodeBrowser(repo: repo, branch: branch, path: item.path)
            } label: { rowLabel(item) }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                FileScreen(repo: repo, branch: branch, path: item.path, name: item.name, reloadToken: $reloadToken)
            } label: { rowLabel(item) }
            .buttonStyle(.plain)
        }
    }

    private func rowLabel(_ item: GHContent) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(item))
                .frame(width: 22)
                .foregroundStyle(item.type == "dir" ? LanTheme.accent : LanTheme.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).foregroundStyle(LanTheme.text).lineLimit(1)
                if item.type == "file" {
                    Text(byteLabel(item.size)).font(.caption2).foregroundStyle(LanTheme.tertiary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(LanTheme.tertiary)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(LanTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func symbol(_ item: GHContent) -> String {
        switch item.type {
        case "dir": return "folder.fill"
        case "symlink": return "link"
        case "submodule": return "square.stack.3d.up"
        default: return "doc.text"
        }
    }

    private func byteLabel(_ size: Int) -> String {
        if size < 1024 { return "\(size) B" }
        if size < 1024 * 1024 { return String(format: "%.1f KB", Double(size) / 1024) }
        return String(format: "%.1f MB", Double(size) / 1024 / 1024)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let payload = try await app.client.contents(owner: repo.owner.login, name: repo.name, path: path, ref: branch)
            if case .directory(let entries) = payload {
                items = entries
                error = ""
            } else {
                error = "这不是目录"
            }
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct FileScreen: View {
    @EnvironmentObject private var app: AppModel
    var repo: GHRepo
    var branch: String
    var path: String
    var name: String
    var reloadToken: Binding<Int> = .constant(0)
    @State private var file: GHContent?
    @State private var text: String?
    @State private var image: UIImage?
    @State private var note = ""
    @State private var error = ""
    @State private var viewOnly = false
    @State private var loading = true
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !error.isEmpty {
                StatusBlock(title: "文件没有打开", message: error)
            } else if let image {
                ScrollView {
                    Image(uiImage: image).resizable().scaledToFit().padding()
                }
            } else if let text {
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(LanTheme.secondary).padding(.horizontal, 16).padding(.top, 8)
                }
                CodeCanvas(text: text, path: path)
            }
        }
        .lanScreen()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let text {
                    Button { copyText(text); app.flash("已复制") } label: { Image(systemName: "doc.on.doc") }
                    if let file, file.type == "file", !viewOnly, app.tokenSaved {
                        NavigationLink {
                            FileCommitView(repo: repo, branch: branch, directory: "", existingPath: path, existingSHA: file.sha, initialText: text, reloadToken: reloadToken)
                        } label: { Image(systemName: "square.and.pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    } else if !app.tokenSaved {
                        Button { _ = app.requireToken() } label: { Image(systemName: "square.and.pencil") }
                    }
                }
            }
        }
        .confirmationDialog("删除这个文件？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) { Task { await remove() } }
            Button("取消", role: .cancel) {}
        }
        .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let payload = try await app.client.contents(owner: repo.owner.login, name: repo.name, path: path, ref: branch)
            guard case .file(let content) = payload else {
                error = "这不是文件"
                return
            }
            file = content
            apply(content.decodedData(), text: content.textContent(), viaMirror: false)
            if text == nil && image == nil && error.isEmpty && !repo.isPrivate {
                try await loadMirror()
            } else if text == nil && image == nil && error.isEmpty {
                error = "没有读到文件内容"
            }
        } catch {
            if repo.isPrivate {
                self.error = lanMessage(error) + (app.tokenSaved ? "" : "\n私有仓库需要令牌。")
            } else if (try? await loadMirror()) == nil {
                self.error = lanMessage(error)
            }
        }
    }

    @discardableResult
    private func loadMirror() async throws -> Bool {
        let data = try await app.client.publicRaw(owner: repo.owner.login, name: repo.name, ref: branch, path: path)
        viewOnly = true
        note = "官方接口没拿到这个文件，下面是公开镜像读到的内容，没有发送令牌。没有版本号，所以不能从这里提交。"
        error = ""
        apply(data, text: String(data: data, encoding: .utf8), viaMirror: true)
        if text == nil && image == nil && error.isEmpty {
            error = "镜像返回的内容无法显示"
        }
        return true
    }

    private func apply(_ data: Data?, text decoded: String?, viaMirror: Bool) {
        if isImage(path), let data, let picture = UIImage(data: data) {
            image = picture
            text = nil
            return
        }
        if let decoded {
            text = decoded
            if !viaMirror { note = "" }
            return
        }
        if data != nil {
            error = "这是二进制文件，手机上不打开。"
        }
    }

    private func isImage(_ path: String) -> Bool {
        let ext = path.split(separator: ".").last?.lowercased() ?? ""
        return ["png", "jpg", "jpeg", "gif", "webp", "heic"].contains(ext)
    }

    private func remove() async {
        guard app.requireToken() else { return }
        guard let file else { return }
        do {
            try await app.client.deleteFile(
                owner: repo.owner.login,
                name: repo.name,
                path: path,
                message: "删除 \(name)",
                sha: file.sha,
                branch: branch
            )
            app.flash("已删除")
        } catch {
            app.flash(lanMessage(error), good: false)
        }
    }
}

struct CodeCanvas: View {
    var text: String
    var path: String
    @State private var lines: [CodeLine] = []
    @State private var clipped = false

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if clipped {
                    Text("文件较长，只高亮前 2500 行。")
                        .font(.caption)
                        .foregroundStyle(LanTheme.secondary)
                        .padding(.bottom, 8)
                }
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(line.id)")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(LanTheme.tertiary)
                            .frame(width: 36, alignment: .trailing)
                        Text(line.attributed)
                            .font(.system(size: 12.5, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(LanTheme.codeBG)
        .task { highlight() }
    }

    private func highlight() {
        let language = SyntaxHighlighter.language(forFile: path)
        var state = SyntaxHighlighter.State()
        let raw = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let limit = min(raw.count, 2500)
        clipped = raw.count > limit
        var built: [CodeLine] = []
        built.reserveCapacity(limit)
        for index in 0..<limit {
            let result = SyntaxHighlighter.highlight(line: String(raw[index]), language: language, state: state)
            state = result.state
            built.append(CodeLine(id: index + 1, tokens: result.tokens))
        }
        lines = built
    }
}

struct CodeLine: Identifiable {
    var id: Int
    var tokens: [HighlightToken]
    var attributed: AttributedString {
        if tokens.isEmpty { return AttributedString(" ") }
        var output = AttributedString()
        for token in tokens {
            var part = AttributedString(token.text)
            part.foregroundColor = LanTheme.syntax(token.kind)
            output += part
        }
        return output
    }
}

struct FileCommitView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var repo: GHRepo
    var branch: String
    var directory: String
    var existingPath: String?
    var existingSHA: String?
    var initialText: String
    @Binding var reloadToken: Int
    @State private var relativeName = ""
    @State private var text = ""
    @State private var message = ""
    @State private var createBranch = false
    @State private var newBranch = ""
    @State private var busy = false
    @State private var error = ""
    @State private var insertTick = 0

    private var isNew: Bool { existingSHA == nil }

    var body: some View {
        VStack(spacing: 0) {
            if isNew {
                TextField("相对路径，例如 notes/today.md", text: $relativeName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.subheadline, design: .monospaced))
                    .padding(12)
                    .background(LanTheme.card)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            } else {
                Text(existingPath ?? "")
                    .font(.caption.monospaced())
                    .foregroundStyle(LanTheme.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            CodeTextView(text: $text, insertTick: insertTick)
            if !error.isEmpty {
                Text(error).font(.footnote).foregroundStyle(LanTheme.danger).padding(.horizontal, 16)
            }
            commitBar
        }
        .lanScreen()
        .navigationTitle(isNew ? "新建文件" : "编辑")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Button("缩进") { insertTick += 1 }
                Spacer()
            }
        }
        .onAppear {
            text = initialText
            let leaf = (existingPath ?? "文件").split(separator: "/").last.map(String.init) ?? "文件"
            message = isNew ? "创建 \(leaf)" : "更新 \(leaf)"
        }
    }

    private var commitBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("提交说明", text: $message)
                .padding(10)
                .background(LanTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Toggle("提交到新分支", isOn: $createBranch).tint(LanTheme.accent)
            if createBranch {
                TextField("新分支名", text: $newBranch)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(10)
                    .background(LanTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            Text(createBranch ? "会先从 \(branch) 拉出分支，再提交这一个文件。" : "「提交这个文件」只提交当前文件。「加入本次提交」可把多个文件合成一次提交。")
                .font(.caption)
                .foregroundStyle(LanTheme.tertiary)
            Button("加入本次提交") { stageCurrent() }
                .buttonStyle(QuietButtonStyle())
            Button { Task { await commit() } } label: {
                if busy { ProgressView().tint(LanTheme.accentInk) } else { Text("提交这个文件") }
            }
            .buttonStyle(PrimaryButtonStyle(enabled: !busy))
            .disabled(busy)
            if !app.drafts.isEmpty {
                NavigationLink { ChangesView() } label: { Text("查看 \(app.drafts.count) 个待提交文件") }
                    .font(.footnote.weight(.semibold))
            }
        }
        .padding(12)
        .background(LanTheme.bgRaised)
    }

    private func stageCurrent() {
        guard let path = resolvedPath() else {
            error = "路径不能为空，也不能包含 .."
            return
        }
        app.stage(FileDraft(owner: repo.owner.login, repo: repo.name, branch: branch, path: path, text: text))
        error = ""
        app.flash(app.tokenSaved ? "已加入本次提交" : "已加入本次提交。真正提交时需要令牌，现在还没有。")
    }

    private func commit() async {
        guard app.requireToken() else { return }
        let path = resolvedPath()
        guard let path else {
            error = "路径不能为空，也不能包含 .."
            return
        }
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "写一句提交说明"
            return
        }
        if !isNew && text == initialText && !createBranch {
            error = "内容没有变化"
            return
        }
        busy = true
        error = ""
        defer { busy = false }
        do {
            var target = branch
            if createBranch {
                let name = newBranch.trimmingCharacters(in: .whitespacesAndNewlines)
                guard validBranch(name) else {
                    error = "分支名不能有空格、.. 或首尾斜杠"
                    return
                }
                let sha = try await app.client.branchSHA(owner: repo.owner.login, name: repo.name, branch: branch)
                try await app.client.createBranch(owner: repo.owner.login, name: repo.name, branch: name, fromSHA: sha)
                target = name
                BranchMemory.save(name, fullName: repo.fullName)
            }
            try await app.client.saveFile(
                owner: repo.owner.login,
                name: repo.name,
                path: path,
                message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                text: text,
                sha: existingSHA,
                branch: target
            )
            reloadToken += 1
            app.flash("已提交到 \(target)")
            dismiss()
        } catch {
            self.error = lanMessage(error)
        }
    }

    private func resolvedPath() -> String? {
        if let existingPath { return existingPath }
        let relative = relativeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !relative.isEmpty, !relative.hasPrefix("/"), !relative.contains("..") else { return nil }
        if directory.isEmpty { return relative }
        return directory + "/" + relative
    }

    private func validBranch(_ name: String) -> Bool {
        !name.isEmpty && !name.contains(" ") && !name.contains("..") && !name.hasPrefix("/") && !name.hasSuffix("/")
    }
}

struct CodeTextView: UIViewRepresentable {
    @Binding var text: String
    var insertTick: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = UIColor(red: 0.047, green: 0.059, blue: 0.090, alpha: 1)
        view.textColor = UIColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1)
        view.tintColor = UIColor(red: 0.275, green: 0.878, blue: 0.769, alpha: 1)
        view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.spellCheckingType = .no
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 20, right: 8)
        view.text = text
        context.coordinator.lastTick = insertTick
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if context.coordinator.lastTick != insertTick {
            context.coordinator.lastTick = insertTick
            uiView.insertText("    ")
        }
        if uiView.text != text && !uiView.isFirstResponder {
            uiView.text = text
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeTextView
        var lastTick = 0
        init(_ parent: CodeTextView) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }
    }
}
