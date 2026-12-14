import Foundation

enum OAuthConfig {
    /// 在 GitHub 注册 OAuth App（勾选 Enable Device Flow）后，把 Client ID
    /// 填到 Info.plist 的 GitHubOAuthClientID。设备码流程不需要 Client Secret。
    static let clientID: String = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "GitHubOAuthClientID") as? String else { return "" }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }()

    static var isConfigured: Bool { !clientID.isEmpty }
}

struct OAuthDeviceCode: Decodable, Sendable {
    var deviceCode: String
    var userCode: String
    var verificationUri: String
    var verificationUriComplete: String?
    var expiresIn: Int
    var interval: Int

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationUri = "verification_uri"
        case verificationUriComplete = "verification_uri_complete"
        case expiresIn = "expires_in"
        case interval
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceCode = try container.decode(String.self, forKey: .deviceCode)
        userCode = try container.decode(String.self, forKey: .userCode)
        verificationUri = try container.decodeIfPresent(String.self, forKey: .verificationUri) ?? "https://github.com/login/device"
        verificationUriComplete = try container.decodeIfPresent(String.self, forKey: .verificationUriComplete)
        expiresIn = try container.decodeIfPresent(Int.self, forKey: .expiresIn) ?? 900
        interval = try container.decodeIfPresent(Int.self, forKey: .interval) ?? 5
    }
}

private struct OAuthTokenResponse: Decodable, Sendable {
    var accessToken: String?
    var tokenType: String?
    var scope: String?
    var error: String?
    var errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case scope
        case error
        case errorDescription = "error_description"
    }
}

enum OAuthDeviceFlowError: LocalizedError {
    case notConfigured
    case requestFailed
    case denied(String)
    case expired
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "还没有配置 GitHub OAuth App 的 Client ID。"
        case .requestFailed:
            return "没有拿到 GitHub 登录码，请稍后再试。"
        case .denied(let message):
            return message.isEmpty ? "登录被取消或拒绝了。" : message
        case .expired:
            return "登录码已经过期，请重新开始。"
        case .server(let message):
            return message
        }
    }
}

struct GitHubOAuthDeviceFlow {
    let clientID: String
    private let session: URLSession

    init(clientID: String = OAuthConfig.clientID) {
        self.clientID = clientID
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        self.session = URLSession(configuration: config)
    }

    var isConfigured: Bool {
        !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func requestCode(scope: String = "repo read:user notifications") async throws -> OAuthDeviceCode {
        guard isConfigured else { throw OAuthDeviceFlowError.notConfigured }
        let data = try await post(
            path: "/login/device/code",
            fields: ["client_id": clientID, "scope": scope, "accept": "json"]
        )
        if let code = try? JSONDecoder().decode(OAuthDeviceCode.self, from: data) {
            return code
        }
        if let failure = try? JSONDecoder().decode(OAuthTokenResponse.self, from: data) {
            throw OAuthDeviceFlowError.server(failure.errorDescription ?? failure.error ?? "GitHub 没有返回登录码。")
        }
        throw OAuthDeviceFlowError.requestFailed
    }

    func poll(code: OAuthDeviceCode) async throws -> String {
        let deadline = Date().addingTimeInterval(TimeInterval(max(60, code.expiresIn)))
        var interval = max(5, code.interval)
        while Date() < deadline {
            if Task.isCancelled { throw CancellationError() }
            try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
            let data = try await post(
                path: "/login/oauth/access_token",
                fields: [
                    "client_id": clientID,
                    "device_code": code.deviceCode,
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
                ]
            )
            let response = try JSONDecoder().decode(OAuthTokenResponse.self, from: data)
            if let token = response.accessToken, !token.isEmpty {
                return token
            }
            switch response.error {
            case "authorization_pending":
                break
            case "slow_down":
                interval += 5
            case "access_denied":
                throw OAuthDeviceFlowError.denied(response.errorDescription ?? "")
            case "expired_token":
                throw OAuthDeviceFlowError.expired
            case .some(let other):
                throw OAuthDeviceFlowError.server(response.errorDescription ?? other)
            case .none:
                throw OAuthDeviceFlowError.requestFailed
            }
        }
        throw OAuthDeviceFlowError.expired
    }

    private func post(path: String, fields: [String: String]) async throws -> Data {
        guard let url = URL(string: "https://github.com" + path) else {
            throw OAuthDeviceFlowError.requestFailed
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("LanGitHub/1.0", forHTTPHeaderField: "User-Agent")
        var components = URLComponents()
        components.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OAuthDeviceFlowError.requestFailed
        }
        return data
    }
}
