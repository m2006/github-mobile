import Foundation

public enum EndpointTrust: String, Codable, Sendable, Equatable {
    case official
    case thirdParty
}

public struct MirrorEndpoint: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var prefix: String
    public var enabled: Bool
    public var allowAuthorization: Bool
    public var trust: EndpointTrust
    public var note: String

    public init(
        id: UUID,
        name: String,
        prefix: String,
        enabled: Bool,
        allowAuthorization: Bool,
        trust: EndpointTrust,
        note: String
    ) {
        self.id = id
        self.name = name
        self.prefix = prefix
        self.enabled = enabled
        self.allowAuthorization = allowAuthorization
        self.trust = trust
        self.note = note
    }
}

public struct RouteSnapshot: Sendable, Equatable {
    public var endpoints: [MirrorEndpoint]
    public var activePublicID: UUID?
    public var activeAuthID: UUID?
    /// Set when api.github.com itself failed. Does not move public file traffic.
    public var apiCooldownUntil: Date?
    /// Set when a public GitHub host such as raw.githubusercontent.com failed.
    public var publicCooldownUntil: Date?
    public var preferOfficialFirst: Bool
    public var timeoutSeconds: TimeInterval

    public init(
        endpoints: [MirrorEndpoint],
        activePublicID: UUID? = nil,
        activeAuthID: UUID? = nil,
        apiCooldownUntil: Date? = nil,
        publicCooldownUntil: Date? = nil,
        preferOfficialFirst: Bool = true,
        timeoutSeconds: TimeInterval = 8
    ) {
        self.endpoints = endpoints
        self.activePublicID = activePublicID
        self.activeAuthID = activeAuthID
        self.apiCooldownUntil = apiCooldownUntil
        self.publicCooldownUntil = publicCooldownUntil
        self.preferOfficialFirst = preferOfficialFirst
        self.timeoutSeconds = timeoutSeconds
    }
}

public enum OfficialHosts {
    public static let all: Set<String> = [
        "api.github.com",
        "github.com",
        "www.github.com",
        "raw.githubusercontent.com",
        "codeload.github.com",
        "objects.githubusercontent.com",
        "avatars.githubusercontent.com",
        "gist.githubusercontent.com",
        "gist.github.com",
        "uploads.github.com",
        "release-assets.githubusercontent.com"
    ]

    public static func isOfficial(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else { return false }
        guard url.user == nil, url.password == nil else { return false }
        guard let host = url.host?.lowercased() else { return false }
        return all.contains(host)
    }
}

public enum PrefixRule {
    /// HTTPS prefix only. Rejects userinfo so a token cannot hide in the URL,
    /// and rejects official GitHub hosts so they are not wrapped twice.
    public static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if !text.contains("://") {
            text = "https://" + text
        }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        guard let url = URL(string: text),
              url.scheme?.lowercased() == "https",
              url.host != nil,
              url.user == nil,
              url.password == nil,
              url.query == nil,
              url.fragment == nil
        else { return nil }
        if let host = url.host?.lowercased(), OfficialHosts.all.contains(host) {
            return nil
        }
        return text
    }
}

public enum TokenPolicy {
    public static func shouldAttachAuthorization(endpoint: MirrorEndpoint, authenticated: Bool) -> Bool {
        guard authenticated else { return false }
        switch endpoint.trust {
        case .official:
            return true
        case .thirdParty:
            return endpoint.allowAuthorization
        }
    }

    /// Keeps Authorization only when both ends are official GitHub hosts, or when
    /// an opted-in proxy redirects to itself. A proxy that redirects elsewhere
    /// loses the header, so it cannot bounce the token to a third site.
    public static func redirectKeepsAuthorization(from: URL?, to: URL?, intended: Bool) -> Bool {
        guard intended, let from, let to else { return false }
        guard from.scheme?.lowercased() == "https", to.scheme?.lowercased() == "https" else { return false }
        guard let fromHost = from.host?.lowercased(), let toHost = to.host?.lowercased() else { return false }
        let fromOfficial = OfficialHosts.all.contains(fromHost)
        let toOfficial = OfficialHosts.all.contains(toHost)
        if fromOfficial && toOfficial { return true }
        return fromHost == toHost && !fromOfficial
    }
}

public enum Failover {
    public static func looksLikeHTML(_ body: Data) -> Bool {
        guard let prefix = String(data: body.prefix(80), encoding: .utf8) else { return false }
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.hasPrefix("<!doctype") || trimmed.hasPrefix("<html")
    }

    public static func isGitHubAPIError(status: Int, body: Data) -> Bool {
        guard [400, 401, 403, 404, 409, 422].contains(status) else { return false }
        guard let text = String(data: body.prefix(240), encoding: .utf8) else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("{") && trimmed.contains("\"message\"")
    }

    public static func shouldTryNext(trust: EndpointTrust, status: Int, body: Data) -> Bool {
        if looksLikeHTML(body) { return true }
        if status == 408 || (500...599).contains(status) { return true }
        if status == 429 { return trust != .official }
        if trust == .thirdParty, !(200...299).contains(status) {
            if isGitHubAPIError(status: status, body: body) { return false }
            return true
        }
        return false
    }
}

public enum Router {
    public static func routedURL(endpoint: MirrorEndpoint, officialURL: URL) -> URL? {
        guard OfficialHosts.isOfficial(officialURL) else { return nil }
        if endpoint.trust == .official {
            return officialURL
        }
        guard let prefix = PrefixRule.normalize(endpoint.prefix) else { return nil }
        let joined = prefix + "/" + officialURL.absoluteString
        guard let url = URL(string: joined), url.user == nil, url.password == nil else { return nil }
        return url
    }

    public static func candidates(snapshot: RouteSnapshot, authenticated: Bool, now: Date) -> [MirrorEndpoint] {
        let cooldown = authenticated ? snapshot.apiCooldownUntil : snapshot.publicCooldownUntil
        let cooling = cooldown.map { $0 > now } ?? false
        let official = snapshot.endpoints.first { $0.trust == .official && $0.enabled }
        let activeID = authenticated ? snapshot.activeAuthID : snapshot.activePublicID
        let active = snapshot.endpoints.first { $0.id == activeID }

        var result: [MirrorEndpoint] = []
        func push(_ endpoint: MirrorEndpoint?) {
            guard let endpoint, endpoint.enabled else { return }
            if authenticated, !TokenPolicy.shouldAttachAuthorization(endpoint: endpoint, authenticated: true) {
                return
            }
            if result.contains(where: { $0.id == endpoint.id }) { return }
            result.append(endpoint)
        }

        if snapshot.preferOfficialFirst, cooling == false {
            push(official)
        }
        if let active, !(active.trust == .official && cooling) {
            push(active)
        }
        for endpoint in snapshot.endpoints where !(endpoint.trust == .official && cooling) {
            push(endpoint)
        }
        if cooling {
            push(official)
        }
        return result
    }

    public static func restoringOfficial(_ endpoints: [MirrorEndpoint]) -> [MirrorEndpoint] {
        var list = endpoints
        if let index = list.firstIndex(where: { $0.trust == .official }) {
            list[index].allowAuthorization = true
            list[index].prefix = ""
            if list[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                list[index].name = DefaultMirrors.official().name
            }
            return list
        }
        return [DefaultMirrors.official()] + list
    }
}

public enum DefaultMirrors {
    public static let officialID = UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!
    public static let ghProxyID = UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!
    public static let ghFastID = UUID(uuidString: "A1000000-0000-4000-8000-000000000003")!
    public static let nxnowID = UUID(uuidString: "A1000000-0000-4000-8000-000000000004")!
    public static let qninqID = UUID(uuidString: "A1000000-0000-4000-8000-000000000005")!

    public static let verifiedOn = "2026-12-09"

    public static func official() -> MirrorEndpoint {
        MirrorEndpoint(
            id: officialID,
            name: "官方 GitHub",
            prefix: "",
            enabled: true,
            allowAuthorization: true,
            trust: .official,
            note: "令牌只发给 GitHub 自己的服务器。登录、改文件、议题和合并请求都走这里。"
        )
    }

    public static func bundled() -> [MirrorEndpoint] {
        [
            official(),
            MirrorEndpoint(
                id: ghProxyID,
                name: "gh-proxy.com",
                prefix: "https://gh-proxy.com",
                enabled: true,
                allowAuthorization: false,
                trust: .thirdParty,
                note: "\(verifiedOn) 在构建环境验证：公开 raw 文件内容正确，api.github.com/zen 也返回了原文。默认不发送令牌。不是从中国大陆网络测的。"
            ),
            MirrorEndpoint(
                id: ghFastID,
                name: "ghfast.top",
                prefix: "https://ghfast.top",
                enabled: true,
                allowAuthorization: false,
                trust: .thirdParty,
                note: "\(verifiedOn) 在构建环境验证：公开 raw 文件内容正确。同一环境请求 API 得到 403。默认不发送令牌。"
            ),
            MirrorEndpoint(
                id: nxnowID,
                name: "gh.nxnow.top",
                prefix: "https://gh.nxnow.top",
                enabled: true,
                allowAuthorization: false,
                trust: .thirdParty,
                note: "\(verifiedOn) 在构建环境验证：公开 raw 文件内容正确。同一环境请求 API 得到 403。默认不发送令牌。"
            ),
            MirrorEndpoint(
                id: qninqID,
                name: "gh.qninq.cn",
                prefix: "https://gh.qninq.cn",
                enabled: true,
                allowAuthorization: false,
                trust: .thirdParty,
                note: "\(verifiedOn) 在构建环境验证：公开 raw 文件内容正确，耗时比前几个长。同日一份上海检测页把它写进可用示例。本机构建时没有在大陆网络复测。默认不发送令牌。"
            )
        ]
    }
}

public enum LinkHeader {
    public static func nextPage(from header: String?) -> Int? {
        guard let header else { return nil }
        for part in header.split(separator: ",") {
            let piece = part.trimmingCharacters(in: .whitespaces)
            guard piece.contains("rel=\"next\"") else { continue }
            guard let start = piece.firstIndex(of: "<"), let end = piece.firstIndex(of: ">") else { continue }
            let urlString = String(piece[piece.index(after: start)..<end])
            guard let components = URLComponents(string: urlString) else { continue }
            guard let page = components.queryItems?.first(where: { $0.name == "page" })?.value else { continue }
            return Int(page)
        }
        return nil
    }
}

public enum GitHubBase64 {
    public static func decode(_ raw: String) -> Data? {
        let filtered = raw.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
        let text = String(String.UnicodeScalarView(filtered))
        return Data(base64Encoded: text)
    }

    public static func encode(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    public static func decodeUTF8(_ raw: String) -> String? {
        guard let data = decode(raw), !data.contains(0) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

public enum GitHubDate {
    public static func parse(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: value)
    }
}
