import Network
import SwiftUI
import WebKit

struct GitHubWebScreen: View {
    @EnvironmentObject private var app: AppModel
    @State private var page = "https://github.com"

    var body: some View {
        VStack(spacing: 0) {
            if app.routes.mode == .ssh && app.routes.socksPort == nil {
                Text("网页端会走你的 SSH 代理。先在设置里连上服务器。")
                    .font(.footnote)
                    .foregroundStyle(LanTheme.secondary)
                    .padding(12)
            } else {
                Text(app.routes.mode == .ssh ? "这条网页走你自己的 SSH 代理，不是登录。" : "这是应用内网页，不代替登录，也不会写入令牌。")
                    .font(.footnote)
                    .foregroundStyle(LanTheme.tertiary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            GitHubWebView(url: URL(string: page) ?? URL(string: "https://github.com")!, socksPort: app.routes.mode == .ssh ? app.routes.socksPort : nil)
        }
        .lanScreen()
        .navigationTitle("网页端")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GitHubWebView: UIViewRepresentable {
    var url: URL
    var socksPort: UInt16?

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let store = WKWebsiteDataStore.nonPersistent()
        if let socksPort {
            let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(integerLiteral: socksPort))
            store.proxyConfigurations = [ProxyConfiguration(socksv5Proxy: endpoint)]
        }
        configuration.websiteDataStore = store
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
