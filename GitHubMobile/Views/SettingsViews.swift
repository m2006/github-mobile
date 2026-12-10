import SwiftUI
import LanCore

struct RouteSettingsCard: View {
    @EnvironmentObject private var routes: RouteCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("怎么连 GitHub").font(.headline).foregroundStyle(LanTheme.text)
            Picker("线路", selection: $routes.mode) {
                ForEach(RouteMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text(routes.mode.detail)
                .font(.footnote)
                .foregroundStyle(LanTheme.secondary)
            if routes.mode == .ssh {
                sshFields
            }
        }
        .lanCard()
    }

    private var sshFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("服务器地址", text: $routes.host)
            TextField("端口", text: $routes.portText).keyboardType(.numberPad)
            TextField("用户名", text: $routes.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("密码", text: $routes.password)
            TextField("或粘贴未加密私钥", text: $routes.privateKey, axis: .vertical)
                .lineLimit(3...6)
                .font(.system(.caption, design: .monospaced))
            Text("密码和私钥只存在这台手机的钥匙串。主机指纹暂不校验，只填你自己的服务器。")
                .font(.caption2)
                .foregroundStyle(LanTheme.tertiary)
            Text(routes.status).font(.caption).foregroundStyle(LanTheme.secondary)
            Button(routes.isConnecting ? "连接中…" : "连接") {
                Task { await routes.connect() }
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(routes.isConnecting)
            Button("断开") { routes.disconnect() }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(LanTheme.danger)
                .disabled(routes.isConnecting)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var mirrors: MirrorSettings
    @State private var checking = false
    @State private var checkNote = ""
    @State private var confirmSignOut = false
    @State private var token = ""
    @State private var revealToken = false
    @State private var savingToken = false
    @State private var tokenError = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                account
                if !app.tokenSaved { tokenCard }
                NavigationLink { GitHubWebScreen(kind: .emailLogin) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("邮箱登录").font(.headline).foregroundStyle(LanTheme.text)
                            Text("打开 GitHub 自己的登录页。网页登录不等于原生令牌；我的仓库、新建、提交仍要粘贴令牌。")
                                .font(.subheadline)
                                .foregroundStyle(LanTheme.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(LanTheme.tertiary)
                    }
                    .lanCard()
                }
                .buttonStyle(.plain)
                RouteSettingsCard()
                NavigationLink { GitHubWebScreen() } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("网页端").font(.headline).foregroundStyle(LanTheme.text)
                            Text("在应用里打开 GitHub 网页。选了 SSH 时，网页也走那条代理。")
                                .font(.subheadline)
                                .foregroundStyle(LanTheme.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(LanTheme.tertiary)
                    }
                    .lanCard()
                }
                .buttonStyle(.plain)
                connection
                NavigationLink { MirrorSettingsView() } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("镜像与线路").font(.headline).foregroundStyle(LanTheme.text)
                            Text("\(mirrors.endpoints.filter(\.enabled).count) 条启用 · 可排序、测试、增删")
                                .font(.subheadline)
                                .foregroundStyle(LanTheme.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(LanTheme.tertiary)
                    }
                    .lanCard()
                }
                .buttonStyle(.plain)
                about
                if app.tokenSaved {
                    Button("退出登录") { confirmSignOut = true }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(LanTheme.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
            }
            .padding(16)
        }
        .lanScreen()
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
        .confirmationDialog("令牌会从这台手机的钥匙串里删除。", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("退出", role: .destructive) { app.signOut() }
            Button("取消", role: .cancel) {}
        }
    }

    private var account: some View {
        HStack(spacing: 12) {
            AvatarView(url: app.user?.avatarUrl, name: app.user?.login ?? "客", size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.tokenSaved ? (app.user?.name?.isEmpty == false ? app.user?.name ?? "" : (app.user?.login ?? "已登录")) : "未登录")
                    .font(.title3.weight(.bold))
                Text(app.tokenSaved ? "@\(app.user?.login ?? "")" : "可以搜索和查看公开仓库")
                    .font(.subheadline)
                    .foregroundStyle(LanTheme.secondary)
                if let bio = app.user?.bio, !bio.isEmpty, app.tokenSaved {
                    Text(bio).font(.footnote).foregroundStyle(LanTheme.tertiary).lineLimit(2)
                }
            }
            Spacer()
        }
        .lanCard(padding: 16, radius: 22)
    }

    private var tokenCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("已有令牌")
                .font(.headline)
            Text("只有改自己的仓库、看私有仓库时才需要。把已经拿到的个人访问令牌粘贴在这里，它只进这台手机的钥匙串。这里不填邮箱和密码，也不会打开 GitHub 网页。")
                .font(.footnote)
                .foregroundStyle(LanTheme.secondary)
            HStack {
                Group {
                    if revealToken {
                        TextField("个人访问令牌", text: $token)
                    } else {
                        SecureField("个人访问令牌", text: $token)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.body, design: .monospaced))
                Button { revealToken.toggle() } label: {
                    Image(systemName: revealToken ? "eye.slash" : "eye")
                        .foregroundStyle(LanTheme.secondary)
                }
                .buttonStyle(.plain)
            }
            if !tokenError.isEmpty {
                Text(tokenError).font(.footnote).foregroundStyle(LanTheme.danger)
            }
            Button {
                Task { await saveToken() }
            } label: {
                if savingToken { ProgressView().tint(LanTheme.accentInk) } else { Text("保存令牌") }
            }
            .buttonStyle(PrimaryButtonStyle(enabled: !savingToken && token.count >= 20))
            .disabled(savingToken || token.count < 20)
        }
        .lanCard()
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "当前线路")
            statusRow(
                title: "登录接口",
                value: mirrors.authEndpoint?.name ?? "官方 GitHub",
                detail: authDetail,
                danger: mirrors.authEndpoint?.trust == .thirdParty
            )
            statusRow(
                title: "公开文件",
                value: mirrors.publicEndpoint?.name ?? "官方 GitHub",
                detail: publicDetail,
                danger: false
            )
            if let remaining = mirrors.rateRemaining, let limit = mirrors.rateLimit {
                statusRow(title: "速率剩余", value: "\(remaining) / \(limit)", detail: rateDetail, danger: false)
            }
            Toggle("连得上时总是先试官方", isOn: $mirrors.preferOfficialFirst)
                .tint(LanTheme.accent)
            HStack {
                Text("超时 \(Int(mirrors.timeoutSeconds)) 秒")
                    .font(.subheadline)
                    .foregroundStyle(LanTheme.secondary)
                Slider(value: $mirrors.timeoutSeconds, in: 5...25, step: 1)
                    .tint(LanTheme.accent)
            }
            Button(checking ? "检测中" : "重新检测") { Task { await refresh() } }
                .buttonStyle(QuietButtonStyle())
                .disabled(checking)
            Button("清除冷却，下次先试官方") { mirrors.clearCooldowns(); app.flash("已清除冷却") }
                .font(.footnote.weight(.semibold))
            if !checkNote.isEmpty {
                Text(checkNote).font(.footnote).foregroundStyle(LanTheme.secondary)
            }
        }
        .lanCard()
    }

    private var authDetail: String {
        if mirrors.authEndpoint?.trust == .thirdParty {
            return "令牌会经过这条镜像。上次成功 \(lanRelative(mirrors.lastAuthSuccess))"
        }
        if let error = mirrors.lastAuthError, mirrors.lastAuthSuccess == nil {
            return error
        }
        return "令牌只发给 GitHub。上次成功 \(lanRelative(mirrors.lastAuthSuccess))"
    }

    private var publicDetail: String {
        if let error = mirrors.lastPublicError, mirrors.lastPublicSuccess == nil { return error }
        return "上次成功 \(lanRelative(mirrors.lastPublicSuccess))"
    }

    private var rateDetail: String {
        guard let reset = mirrors.rateReset else { return "官方 API 的剩余额度" }
        return "大约 \(lanRelative(reset)) 重置"
    }

    private func statusRow(title: String, value: String, detail: String, danger: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(LanTheme.tertiary)
            Text(value).font(.body.weight(.semibold)).foregroundStyle(danger ? LanTheme.danger : LanTheme.text)
            Text(detail).font(.caption).foregroundStyle(danger ? LanTheme.danger : LanTheme.secondary)
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("澜GitHub").font(.headline)
            Text("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")（\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1")）")
                .font(.subheadline)
                .foregroundStyle(LanTheme.secondary)
            Text("不登录可以搜索公开仓库、看代码和 README。令牌只用于私有仓库和写入。只使用 GitHub 官方 REST API。语法颜色是手机上的轻量着色。一次提交一个文件。")
                .font(.footnote)
                .foregroundStyle(LanTheme.tertiary)
        }
        .lanCard()
    }

    private func saveToken() async {
        savingToken = true
        tokenError = ""
        defer { savingToken = false }
        do {
            try await app.signIn(token)
            token = ""
            app.flash("令牌已放进钥匙串")
        } catch {
            tokenError = lanMessage(error)
        }
    }

    private func refresh() async {
        checking = true
        defer { checking = false }
        checkNote = await app.client.refreshRoutes()
    }
}

struct MirrorSettingsView: View {
    @EnvironmentObject private var mirrors: MirrorSettings
    @State private var editing: MirrorEndpoint?
    @State private var creating = false

    var body: some View {
        List {
            Section {
                Text("按顺序尝试。一条超时或返回代理错误页，就换下一条，并记住刚才成功的那条。官方 API 失败和公开文件失败分开记，所以 raw 被墙时，登录仍然先试官方。第三方默认不接收令牌。")
                    .font(.footnote)
                    .foregroundStyle(LanTheme.secondary)
                    .listRowBackground(Color.clear)
            }
            Section {
                ForEach(mirrors.endpoints) { endpoint in
                    Button { editing = endpoint } label: { MirrorRow(endpoint: endpoint) }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .onMove { mirrors.move(from: $0, to: $1) }
                .onDelete { mirrors.delete(at: $0) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .lanScreen()
        .navigationTitle("镜像")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(item: $editing) { endpoint in
            NavigationStack { MirrorEditSheet(endpoint: endpoint) }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                MirrorEditSheet(endpoint: MirrorEndpoint(
                    id: UUID(),
                    name: "",
                    prefix: "https://",
                    enabled: true,
                    allowAuthorization: false,
                    trust: .thirdParty,
                    note: ""
                ))
            }
        }
    }
}

struct MirrorRow: View {
    var endpoint: MirrorEndpoint
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(endpoint.name.isEmpty ? "未命名" : endpoint.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(LanTheme.text)
                    if !endpoint.enabled { Pill(text: "停用", color: LanTheme.tertiary) }
                    if endpoint.trust == .thirdParty && endpoint.allowAuthorization {
                        Pill(text: "可收令牌", color: LanTheme.danger)
                    }
                }
                Text(endpoint.trust == .official ? "api.github.com · github.com" : endpoint.prefix)
                    .font(.caption.monospaced())
                    .foregroundStyle(LanTheme.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Image(systemName: "line.3.horizontal").foregroundStyle(LanTheme.tertiary)
        }
        .padding(.vertical, 6)
    }
}

struct MirrorEditSheet: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var mirrors: MirrorSettings
    @Environment(\.dismiss) private var dismiss
    @State var endpoint: MirrorEndpoint
    @State private var report: ProbeReport?
    @State private var testing = false
    @State private var error = ""
    @State private var confirmToken = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                labeled("名称") {
                    TextField("例如 我的反代", text: $endpoint.name)
                }
                if endpoint.trust == .official {
                    Text(endpoint.note).font(.footnote).foregroundStyle(LanTheme.secondary)
                    Toggle("启用官方线路", isOn: $endpoint.enabled).tint(LanTheme.accent)
                } else {
                    labeled("前缀") {
                        TextField("https://example.com", text: $endpoint.prefix)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced))
                    }
                    Text("用法是 前缀 + / + 完整的 https://github.com/... 地址。不要在前缀里写令牌。")
                        .font(.footnote)
                        .foregroundStyle(LanTheme.tertiary)
                    Toggle("启用", isOn: $endpoint.enabled).tint(LanTheme.accent)
                    Toggle("允许把令牌发给这个镜像", isOn: Binding(
                        get: { endpoint.allowAuthorization },
                        set: { newValue in
                            if newValue { confirmToken = true }
                            else { endpoint.allowAuthorization = false }
                        }
                    ))
                    .tint(LanTheme.danger)
                    Text("关闭时，这条镜像只参与公开文件、头像和克隆地址。登录、私有仓库、提交代码都不会带上 Authorization。")
                        .font(.footnote)
                        .foregroundStyle(LanTheme.secondary)
                    if !endpoint.note.isEmpty {
                        Text(endpoint.note).font(.footnote).foregroundStyle(LanTheme.tertiary)
                    }
                }
                Button(testing ? "测试中" : "测试这条线路") { Task { await test() } }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(testing)
                Text("测试只拉一个公开文件和 api.github.com/zen，不发送令牌。")
                    .font(.caption)
                    .foregroundStyle(LanTheme.tertiary)
                if let report {
                    Text("公开文件：\(report.file.ok ? "通过" : "未通过") · \(report.file.detail)")
                        .font(.footnote)
                        .foregroundStyle(report.file.ok ? LanTheme.accent : LanTheme.danger)
                    Text("公开 API：\(report.api.ok ? "通过" : "未通过") · \(report.api.detail)")
                        .font(.footnote)
                        .foregroundStyle(report.api.ok ? LanTheme.accent : LanTheme.danger)
                }
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(LanTheme.danger) }
                Button("保存") { save() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(20)
        }
        .lanScreen()
        .navigationTitle(endpoint.trust == .official ? "官方线路" : "编辑镜像")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        .confirmationDialog("这个镜像将能看到你的令牌", isPresented: $confirmToken, titleVisibility: .visible) {
            Button("我信任它，允许发送", role: .destructive) { endpoint.allowAuthorization = true }
            Button("取消", role: .cancel) { endpoint.allowAuthorization = false }
        } message: {
            Text("对方可以读取令牌，并用它操作你的 GitHub 账号。只在你亲自运营或完全信任时打开。公开加速不需要这一项。")
        }
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(LanTheme.tertiary)
            content()
                .padding(12)
                .lanGlassField(radius: 14)
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        var candidate = endpoint
        if candidate.trust == .thirdParty {
            guard let prefix = PrefixRule.normalize(candidate.prefix) else {
                error = "前缀需要是不带账号密码的 https 地址，而且不能是 GitHub 自己的域名。"
                return
            }
            candidate.prefix = prefix
            endpoint.prefix = prefix
        }
        error = ""
        report = await app.client.probe(endpoint: candidate)
    }

    private func save() {
        var next = endpoint
        next.name = next.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if next.name.isEmpty { next.name = next.trust == .official ? "官方 GitHub" : "镜像" }
        if next.trust == .thirdParty {
            guard let prefix = PrefixRule.normalize(next.prefix) else {
                error = "前缀需要是不带账号密码的 https 地址，而且不能是 GitHub 自己的域名。"
                return
            }
            next.prefix = prefix
        } else {
            next.prefix = ""
            next.allowAuthorization = true
        }
        mirrors.upsert(next)
        dismiss()
    }
}
