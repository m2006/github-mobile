import SwiftUI
import LanCore

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var mirrors: MirrorSettings
    @EnvironmentObject private var routes: RouteCenter
    @State private var confirmSignOut = false

    var body: some View {
        List {
            Section {
                accountRow
                if !app.tokenSaved && OAuthConfig.isConfigured {
                    NavigationLink {
                        OAuthDeviceLoginView()
                    } label: {
                        Label("使用 GitHub 账号登录", systemImage: "person.crop.circle.badge.checkmark")
                    }
                }
                if app.tokenSaved {
                    NavigationLink {
                        TokenSignInView(updating: true)
                    } label: {
                        Label("更新个人访问令牌", systemImage: "key")
                    }
                } else {
                    NavigationLink {
                        TokenSignInView(updating: false)
                    } label: {
                        Label("使用个人访问令牌登录", systemImage: "key")
                    }
                }
                NavigationLink {
                    GitHubWebScreen(kind: .emailLogin)
                } label: {
                    Label("网页端与邮箱登录", systemImage: "globe")
                }
            } header: {
                Text("账号")
            } footer: {
                Text("令牌只保存在这台手机的钥匙串，只发送给 GitHub。网页登录只作用于网页端，不会变成原生令牌。")
            }

            Section("外观") {
                Picker("外观", selection: $app.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            Section {
                Picker("线路", selection: $routes.mode) {
                    ForEach(RouteMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                Text(routes.mode.detail)
                    .font(.footnote)
                    .foregroundStyle(LanTheme.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
                NavigationLink {
                    SSHSettingsView()
                } label: {
                    HStack {
                        Label("SSH 服务器", systemImage: "server.rack")
                        Spacer()
                        Text(sshSummary)
                            .font(.footnote)
                            .foregroundStyle(LanTheme.secondary)
                    }
                }
                NavigationLink {
                    MirrorSettingsView()
                } label: {
                    HStack {
                        Label("线路与镜像", systemImage: "arrow.triangle.swap")
                        Spacer()
                        Text("\(mirrors.endpoints.filter(\.enabled).count) 条启用")
                            .font(.footnote)
                            .foregroundStyle(LanTheme.secondary)
                    }
                }
                NavigationLink {
                    NetworkDiagnosticsView()
                } label: {
                    Label("网络诊断", systemImage: "waveform.path.ecg")
                }
            } header: {
                Text("网络")
            } footer: {
                Text("官方线路优先；公开内容可按顺序切换到镜像。令牌默认只发给 GitHub 官方服务器。")
            }

            Section("关于") {
                LabeledContent("版本") {
                    Text(versionText)
                        .foregroundStyle(LanTheme.secondary)
                }
                LabeledContent("隐私") {
                    Text("仅连接 GitHub 与所选线路")
                        .foregroundStyle(LanTheme.secondary)
                }
                Text("不登录也可以搜索公开仓库、查看代码和 README。语法颜色是手机本地轻量着色，网页翻译在手机本地完成。")
                    .font(.footnote)
                    .foregroundStyle(LanTheme.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
            }

            if app.tokenSaved {
                Section {
                    Button(role: .destructive) {
                        confirmSignOut = true
                    } label: {
                        Text("退出登录")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
        .confirmationDialog("令牌会从这台手机的钥匙串里删除。", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("退出", role: .destructive) { app.signOut() }
            Button("取消", role: .cancel) {}
        }
    }

    private var accountRow: some View {
        HStack(spacing: 12) {
            AvatarView(url: app.user?.avatarUrl, name: app.user?.login ?? "客", size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.tokenSaved ? (app.user?.name?.isEmpty == false ? app.user?.name ?? "" : (app.user?.login ?? "已登录")) : "未登录")
                    .font(.headline)
                    .foregroundStyle(LanTheme.text)
                Text(app.tokenSaved ? "@\(app.user?.login ?? "")" : "可以浏览公开仓库和搜索")
                    .font(.subheadline)
                    .foregroundStyle(LanTheme.secondary)
                if let bio = app.user?.bio, !bio.isEmpty, app.tokenSaved {
                    Text(bio)
                        .font(.footnote)
                        .foregroundStyle(LanTheme.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private var sshSummary: String {
        if routes.mode != .ssh { return "未启用" }
        if routes.socksPort != nil { return "已连接" }
        if routes.isConnecting { return "连接中" }
        return "未连接"
    }

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version)（\(build)）"
    }
}


struct OAuthDeviceLoginView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    private let flow = GitHubOAuthDeviceFlow()
    @State private var code: OAuthDeviceCode?
    @State private var status = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        List {
            Section {
                Text("点击开始后，把下面的一次性代码输入 GitHub 授权页，确认后会自动完成登录。")
                    .font(.footnote)
                    .foregroundStyle(LanTheme.secondary)
            } header: {
                Text("GitHub 账号登录")
            } footer: {
                Text("设备码登录使用 GitHub 官方 OAuth，不需要在应用里输入密码，也不会把令牌发给第三方。")
            }

            if let code {
                Section("一次性代码") {
                    HStack {
                        Text(code.userCode)
                            .font(.system(.title2, design: .monospaced).weight(.semibold))
                            .foregroundStyle(LanTheme.text)
                            .textSelection(.enabled)
                        Spacer()
                        Button("复制") {
                            copyText(code.userCode)
                            app.flash("已复制登录码")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(LanTheme.accent)
                    }
                    if let link = URL(string: code.verificationUriComplete ?? code.verificationUri) {
                        Link(destination: link) {
                            Label("打开 GitHub 验证页", systemImage: "safari")
                        }
                    }
                }
            }

            if busy && !status.isEmpty {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(LanTheme.secondary)
                    }
                }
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
                    Task { await start() }
                } label: {
                    HStack {
                        Spacer()
                        if busy {
                            ProgressView()
                        } else {
                            Text(code == nil ? "开始登录" : "重新开始")
                                .font(.headline)
                        }
                        Spacer()
                    }
                }
                .disabled(busy)
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("GitHub 登录")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func start() async {
        guard !busy else { return }
        busy = true
        error = ""
        code = nil
        status = "正在向 GitHub 请求登录码…"
        defer {
            busy = false
            status = ""
        }
        do {
            let device = try await flow.requestCode()
            code = device
            status = "等待你在 GitHub 上确认授权…"
            let token = try await flow.poll(code: device)
            try await app.signIn(token)
            app.flash("GitHub 登录成功")
            dismiss()
        } catch is CancellationError {
            status = ""
        } catch {
            self.error = lanMessage(error)
            status = ""
        }
    }
}

struct TokenSignInView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var updating: Bool
    @State private var token = ""
    @State private var reveal = false
    @State private var saving = false
    @State private var error = ""

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    Group {
                        if reveal {
                            TextField("粘贴个人访问令牌", text: $token)
                        } else {
                            SecureField("粘贴个人访问令牌", text: $token)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                    Button {
                        reveal.toggle()
                    } label: {
                        Image(systemName: reveal ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(LanTheme.secondary)
                    .accessibilityLabel(reveal ? "隐藏令牌" : "显示令牌")
                }
            } header: {
                Text("个人访问令牌")
            } footer: {
                Text("经典令牌需要勾选 repo 和 read:user。令牌会先验证，再保存进这台手机的钥匙串，只发送给 api.github.com。")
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
                    Task { await save() }
                } label: {
                    HStack {
                        Spacer()
                        if saving {
                            ProgressView()
                        } else {
                            Text(updating ? "更新令牌" : "登录")
                                .font(.headline)
                        }
                        Spacer()
                    }
                }
                .disabled(saving || token.trimmingCharacters(in: .whitespacesAndNewlines).count < 20)
            } footer: {
                Text("还没有令牌？在 GitHub 网页的 Settings → Developer settings → Personal access tokens 里创建。")
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle(updating ? "更新令牌" : "令牌登录")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save() async {
        saving = true
        error = ""
        defer { saving = false }
        do {
            try await app.signIn(token)
            token = ""
            app.flash(updating ? "令牌已更新" : "已登录")
            dismiss()
        } catch {
            self.error = lanMessage(error)
        }
    }
}

struct SSHSettingsView: View {
    @EnvironmentObject private var routes: RouteCenter

    var body: some View {
        List {
            Section {
                TextField("服务器地址", text: $routes.host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("端口", text: $routes.portText)
                    .keyboardType(.numberPad)
                TextField("用户名", text: $routes.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("服务器")
            } footer: {
                Text("请求先到你自己的服务器，再由它连接 GitHub。这不是系统 VPN。")
            }

            Section {
                SecureField("密码", text: $routes.password)
                TextField("或粘贴未加密私钥", text: $routes.privateKey, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.system(.footnote, design: .monospaced))
            } header: {
                Text("认证")
            } footer: {
                Text("密码和私钥只保存在这台手机的钥匙串。私钥支持未加密的 Ed25519 / RSA。")
            }

            Section {
                HStack {
                    Text("状态")
                    Spacer()
                    Text(routes.status)
                        .foregroundStyle(routes.socksPort == nil ? LanTheme.secondary : LanTheme.success)
                        .multilineTextAlignment(.trailing)
                }
                if let fingerprint = routes.hostFingerprint, !fingerprint.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("已保存的主机指纹")
                            .font(.footnote)
                            .foregroundStyle(LanTheme.secondary)
                        Text(fingerprint)
                            .font(.caption.monospaced())
                            .foregroundStyle(LanTheme.text)
                            .textSelection(.enabled)
                    }
                    Button("清除已保存的主机指纹", role: .destructive) {
                        routes.forgetHostKey()
                    }
                }
                Button(routes.isConnecting ? "连接中…" : "连接") {
                    Task { await routes.connect() }
                }
                .disabled(routes.isConnecting)
                Button("断开") {
                    routes.disconnect()
                }
                .foregroundStyle(LanTheme.danger)
                .disabled(routes.isConnecting || routes.socksPort == nil)
            } header: {
                Text("连接")
            } footer: {
                Text("首次连接会记住服务器指纹，之后指纹变化时会拒绝连接，避免中间人攻击。如果你确认服务器更换了密钥，可以清除指纹后重新连接。")
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("SSH 服务器")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NetworkDiagnosticsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var mirrors: MirrorSettings
    @State private var checking = false
    @State private var checkNote = ""

    var body: some View {
        List {
            Section("当前线路") {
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
            }

            Section {
                Button(checking ? "检测中…" : "重新检测") {
                    Task { await refresh() }
                }
                .disabled(checking)
                if !checkNote.isEmpty {
                    Text(checkNote)
                        .font(.footnote)
                        .foregroundStyle(LanTheme.secondary)
                }
            } header: {
                Text("连通性")
            } footer: {
                Text("检测只读取一个公开文件和登录接口，不会把令牌发给第三方镜像。")
            }

            Section("选项") {
                Toggle("连得上时总是先试官方", isOn: $mirrors.preferOfficialFirst)
                    .tint(LanTheme.accent)
                VStack(alignment: .leading, spacing: 6) {
                    Text("超时 \(Int(mirrors.timeoutSeconds)) 秒")
                        .font(.subheadline)
                        .foregroundStyle(LanTheme.secondary)
                    Slider(value: $mirrors.timeoutSeconds, in: 5...25, step: 1)
                        .tint(LanTheme.accent)
                }
                Button("清除冷却，下次先试官方") {
                    mirrors.clearCooldowns()
                    app.flash("已清除冷却")
                }
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("网络诊断")
        .navigationBarTitleDisplayMode(.inline)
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
            Text(title)
                .font(.caption)
                .foregroundStyle(LanTheme.secondary)
            Text(value)
                .font(.body.weight(.semibold))
                .foregroundStyle(danger ? LanTheme.danger : LanTheme.text)
            Text(detail)
                .font(.caption)
                .foregroundStyle(danger ? LanTheme.danger : LanTheme.secondary)
        }
        .padding(.vertical, 2)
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
                ForEach(mirrors.endpoints) { endpoint in
                    Button {
                        editing = endpoint
                    } label: {
                        MirrorRow(endpoint: endpoint)
                    }
                    .buttonStyle(.plain)
                }
                .onMove { mirrors.move(from: $0, to: $1) }
                .onDelete { mirrors.delete(at: $0) }
            } header: {
                Text("线路顺序")
            } footer: {
                Text("按顺序尝试，一条失败就换下一条并记住成功的那条。第三方默认不接收令牌，每条镜像都可以单独开关。")
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle("线路与镜像")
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
                    if !endpoint.enabled { Pill(text: "停用", color: LanTheme.secondary) }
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
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(LanTheme.tertiary)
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
        List {
            if endpoint.trust == .official {
                Section {
                    Text(endpoint.note)
                        .font(.footnote)
                        .foregroundStyle(LanTheme.secondary)
                    Toggle("启用官方线路", isOn: $endpoint.enabled)
                        .tint(LanTheme.accent)
                }
            } else {
                Section {
                    TextField("名称，例如 我的反代", text: $endpoint.name)
                    TextField("https://example.com", text: $endpoint.prefix)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                } header: {
                    Text("镜像")
                } footer: {
                    Text("用法是 前缀 + / + 完整的 https://github.com/... 地址。不要在前缀里写令牌。")
                }

                Section {
                    Toggle("启用", isOn: $endpoint.enabled)
                        .tint(LanTheme.accent)
                    Toggle("允许把令牌发给这个镜像", isOn: Binding(
                        get: { endpoint.allowAuthorization },
                        set: { newValue in
                            if newValue { confirmToken = true }
                            else { endpoint.allowAuthorization = false }
                        }
                    ))
                    .tint(LanTheme.danger)
                } header: {
                    Text("权限")
                } footer: {
                    Text("关闭时，这条镜像只参与公开文件、头像和克隆地址，不会收到 Authorization。")
                }
            }

            Section {
                Button(testing ? "测试中…" : "测试这条线路") {
                    Task { await test() }
                }
                .disabled(testing)
                if let report {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("公开文件：\(report.file.ok ? "通过" : "未通过") · \(report.file.detail)")
                            .font(.footnote)
                            .foregroundStyle(report.file.ok ? LanTheme.success : LanTheme.danger)
                        Text("公开 API：\(report.api.ok ? "通过" : "未通过") · \(report.api.detail)")
                            .font(.footnote)
                            .foregroundStyle(report.api.ok ? LanTheme.success : LanTheme.danger)
                    }
                }
            } header: {
                Text("检测")
            } footer: {
                Text("测试只拉一个公开文件和 api.github.com/zen，不发送令牌。")
            }

            if !error.isEmpty {
                Section {
                    InlineNotice(text: error, tone: .error)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }

            Section {
                Button("保存") { save() }
                    .frame(maxWidth: .infinity)
                    .font(.headline)
            }
        }
        .listStyle(.insetGrouped)
        .lanListBackground()
        .navigationTitle(endpoint.trust == .official ? "官方线路" : "编辑镜像")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { dismiss() }
            }
        }
        .confirmationDialog("这个镜像将能看到你的令牌", isPresented: $confirmToken, titleVisibility: .visible) {
            Button("我信任它，允许发送", role: .destructive) { endpoint.allowAuthorization = true }
            Button("取消", role: .cancel) { endpoint.allowAuthorization = false }
        } message: {
            Text("对方可以读取令牌，并用它操作你的 GitHub 账号。只在你亲自运营或完全信任时打开。公开加速不需要这一项。")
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
