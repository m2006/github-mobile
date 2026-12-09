import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var app: AppModel
    @State private var token = ""
    @State private var reveal = false
    @State private var busy = false
    @State private var error = ""
    @State private var showMirrors = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    RippleMark()
                        .frame(width: 88, height: 88)
                        .padding(.top, 12)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("澜GitHub")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Text("在手机上管仓库、看代码、改文件再提交回去。令牌只进这台手机的钥匙串，默认不发给任何镜像。")
                            .font(.body)
                            .foregroundStyle(LanTheme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("个人访问令牌")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(LanTheme.tertiary)
                        HStack(spacing: 8) {
                            Group {
                                if reveal {
                                    TextField("ghp_ 或 github_pat_", text: $token)
                                } else {
                                    SecureField("ghp_ 或 github_pat_", text: $token)
                                }
                            }
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced))
                            Button {
                                reveal.toggle()
                            } label: {
                                Image(systemName: reveal ? "eye.slash" : "eye")
                                    .foregroundStyle(LanTheme.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(14)
                        .background(LanTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(LanTheme.stroke, lineWidth: 1))
                    }
                    if !error.isEmpty {
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(LanTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        Task { await connect() }
                    } label: {
                        if busy { ProgressView().tint(LanTheme.accentInk) } else { Text("连接 GitHub") }
                    }
                    .buttonStyle(PrimaryButtonStyle(enabled: !busy && token.count >= 20))
                    .disabled(busy || token.count < 20)
                    Button("镜像与线路") { showMirrors = true }
                        .buttonStyle(QuietButtonStyle())
                    VStack(alignment: .leading, spacing: 8) {
                        Text("令牌权限")
                            .font(.headline)
                        Text("Classic：勾选 repo、read:user。细粒度：Contents、Issues、Pull requests、Metadata 读写；要新建仓库再加 Administration。星标用 Classic 更稳。")
                            .font(.subheadline)
                            .foregroundStyle(LanTheme.secondary)
                        Link("打开 GitHub 创建令牌", destination: URL(string: "https://github.com/settings/tokens")!)
                            .font(.subheadline.weight(.semibold))
                    }
                    .lanCard()
                    Text("登录请求先走官方 api.github.com。官方连不上时，不会自动把令牌转给镜像。")
                        .font(.footnote)
                        .foregroundStyle(LanTheme.tertiary)
                }
                .padding(20)
            }
            .lanScreen()
            .navigationBarHidden(true)
            .sheet(isPresented: $showMirrors) {
                NavigationStack { MirrorSettingsView() }
            }
        }
    }

    private func connect() async {
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await app.signIn(token)
            token = ""
        } catch {
            self.error = lanMessage(error)
        }
    }
}
