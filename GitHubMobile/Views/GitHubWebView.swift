import Network
import SwiftUI
import WebKit

enum WebScreenKind {
    case browse
    case emailLogin
}

struct GitHubWebScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var routes: RouteCenter
    var kind: WebScreenKind = .browse
    @State private var page: String
    @State private var phase: WebPhase = .loading
    @State private var reloadToken = 0
    @StateObject private var translator = WebPageTranslator()

    init(kind: WebScreenKind = .browse) {
        self.kind = kind
        _page = State(initialValue: kind == .emailLogin ? "https://github.com/login" : "https://github.com")
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(banner)
                .font(.footnote)
                .foregroundStyle(LanTheme.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            translationBar
            ZStack {
                GitHubWebView(
                    url: URL(string: page) ?? URL(string: "https://github.com")!,
                    socksPort: proxyPort,
                    proxyExpected: routes.mode == .ssh,
                    reloadToken: reloadToken,
                    phase: $phase,
                    translator: translator
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if routes.mode == .ssh && routes.socksPort == nil {
                    statusCard(
                        title: "SSH 代理还没有连上",
                        message: "回到设置，填写你自己的服务器并点连接。连上后这里会重新打开网页。"
                    )
                } else if case .failed(let message) = phase {
                    statusCard(title: "网页没有打开", message: message, retry: true)
                } else if phase == .loading {
                    ProgressView()
                        .tint(LanTheme.accent)
                        .padding(18)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .lanScreen()
        .modifier(LocalTranslationHost(translator: translator))
        .navigationTitle(kind == .emailLogin ? "邮箱登录" : "网页端")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var proxyPort: UInt16? {
        routes.mode == .ssh ? routes.socksPort : nil
    }

    private var translationBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                translator.toggle()
            } label: {
                Label(translator.buttonTitle, systemImage: "translate")
            }
            .buttonStyle(PrimaryButtonStyle())
            if let status = translator.status {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(LanTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if translator.enabled && translator.working {
                Text("正在用手机本地的 Apple 翻译把网页译成中文…")
                    .font(.caption)
                    .foregroundStyle(LanTheme.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var banner: String {
        if kind == .emailLogin {
            if routes.mode == .ssh && routes.socksPort == nil {
                return "这是 GitHub 自己的登录页。先连上 SSH，网页才会走你的代理打开。"
            }
            return "这是 GitHub 自己的登录页。在这里用邮箱登录只让网页端登录；原生的我的仓库、新建仓库、提交仍然需要令牌。"
        }
        if routes.mode == .ssh && routes.socksPort == nil {
            return "网页端会走你的 SSH 代理。先在设置里连上服务器。"
        }
        if routes.mode == .ssh {
            return "这条网页走你自己的 SSH 代理。网页登录不会变成原生令牌。"
        }
        return "这是应用内网页。网页登录不会写入原生令牌。"
    }

    private func statusCard(title: String, message: String, retry: Bool = false) -> some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(LanTheme.text)
            Text(message)
                .font(.footnote)
                .foregroundStyle(LanTheme.secondary)
                .multilineTextAlignment(.center)
            if retry {
                Button("重新打开") {
                    phase = .loading
                    reloadToken += 1
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(18)
        .frame(maxWidth: 320)
        .lanCard()
    }
}

enum WebPhase: Equatable {
    case loading
    case ready
    case failed(String)
}

struct GitHubWebView: UIViewRepresentable {
    var url: URL
    var socksPort: UInt16?
    var proxyExpected: Bool
    var reloadToken: Int
    @Binding var phase: WebPhase
    var translator: WebPageTranslator

    func makeCoordinator() -> Coordinator {
        Coordinator(phase: $phase)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // 持久数据存储：网页端 / 邮箱登录后下次仍保持 GitHub 网页登录状态。不读 cookie 当令牌。
        let store = WKWebsiteDataStore.default()
        applyProxy(to: store, port: socksPort)
        configuration.websiteDataStore = store
        // 网页翻译脚本：每个页面加载后注入，只收集文字交给本机 Apple 翻译，不联网翻译。
        let translationScript = WKUserScript(
            source: WebPageTranslationScript.source,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(translationScript)
        configuration.userContentController.add(
            WeakScriptMessageHandler(translator),
            name: "lanTranslate"
        )
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.navigationDelegate = context.coordinator
        context.coordinator.translator = translator
        translator.webView = web
        context.coordinator.appliedPort = socksPort
        context.coordinator.appliedReload = reloadToken
        context.coordinator.proxyExpected = proxyExpected
        if proxyExpected && socksPort == nil {
            context.coordinator.setPhase(.failed("SSH 代理还没有连上。"))
        } else {
            context.coordinator.setPhase(.loading)
            web.load(URLRequest(url: url))
        }
        return web
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.phase = $phase
        context.coordinator.proxyExpected = proxyExpected
        context.coordinator.translator = translator
        if translator.webView !== webView {
            translator.webView = webView
        }
        let portChanged = context.coordinator.appliedPort != socksPort
        let reloadRequested = context.coordinator.appliedReload != reloadToken
        guard portChanged || reloadRequested else { return }
        context.coordinator.appliedPort = socksPort
        context.coordinator.appliedReload = reloadToken
        applyProxy(to: webView.configuration.websiteDataStore, port: socksPort)
        if proxyExpected && socksPort == nil {
            webView.stopLoading()
            context.coordinator.setPhase(.failed("SSH 代理还没有连上。"))
            return
        }
        context.coordinator.setPhase(.loading)
        webView.load(URLRequest(url: url))
    }

    private func applyProxy(to store: WKWebsiteDataStore, port: UInt16?) {
        if let port, let endpointPort = NWEndpoint.Port(rawValue: port) {
            let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: endpointPort)
            store.proxyConfigurations = [ProxyConfiguration(socksv5Proxy: endpoint)]
        } else {
            store.proxyConfigurations = []
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var phase: Binding<WebPhase>
        var appliedPort: UInt16?
        var appliedReload = 0
        var proxyExpected = false
        weak var translator: WebPageTranslator?

        init(phase: Binding<WebPhase>) {
            self.phase = phase
        }

        func setPhase(_ next: WebPhase) {
            DispatchQueue.main.async {
                self.phase.wrappedValue = next
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            setPhase(.loading)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            setPhase(.ready)
            translator?.pageDidFinishLoading()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            setPhase(.failed(webFailure(error, proxyExpected: proxyExpected)))
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            setPhase(.failed(webFailure(error, proxyExpected: proxyExpected)))
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            setPhase(.failed("网页进程停了。点重新打开再试一次。"))
        }
    }
}

private func webFailure(_ error: Error, proxyExpected: Bool) -> String {
    let ns = error as NSError
    if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
        return "这次打开被取消了。"
    }
    if proxyExpected {
        return "网页没有通过你的 SSH 代理打开。确认设置里的 SSH 仍显示已连上，再点重新打开。"
    }
    if let url = error as? URLError {
        switch url.code {
        case .timedOut:
            return "打开超时。可以在设置里改成「我的 SSH」，连上你自己的服务器后再打开。"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "连不上 GitHub 网页。可以在设置里改成「我的 SSH」，连上你自己的服务器后再打开。"
        case .notConnectedToInternet:
            return "手机当前没有网络。"
        default:
            break
        }
    }
    return "网页没有打开。可以在设置里改成「我的 SSH」，连上你自己的服务器后再试。"
}

/// 避免 WKUserContentController 强引用翻译器造成循环引用。
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
