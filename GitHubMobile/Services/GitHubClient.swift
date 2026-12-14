import Foundation
import LanCore
import Network
import os

struct ListPage<T> {
    var items: [T]
    var nextPage: Int?
}

struct RepoSearchPage {
    var items: [GHRepo]
    var total: Int
    var nextPage: Int?
}

struct ProbeLine: Equatable {
    var ok: Bool
    var detail: String
}

struct ProbeReport {
    var file: ProbeLine
    var api: ProbeLine
}

enum GitHubClientError: LocalizedError {
    case badURL
    case notSignedIn
    case noRoute
    case unauthorized(String?)
    case forbidden(String?)
    case notFound(String?)
    case conflict(String?)
    case validation(String?)
    case http(Int, String?)
    case exhausted(String)
    case rateLimited(String?)
    case tooLarge

    var errorDescription: String? { chinese }

    var chinese: String {
        switch self {
        case .badURL:
            return "地址无法使用"
        case .notSignedIn:
            return "这个操作需要令牌。公开仓库的代码和 README 不用登录也能看。"
        case .noRoute:
            return "没有可用线路。登录和改仓库默认只走 GitHub 官方。若官方 API 完全连不上，只能在你明确允许之后，才把令牌发给某个镜像。"
        case .unauthorized(let detail):
            return join("令牌无效、过期，或权限不够。Classic 令牌需要 repo 和 read:user。", detail)
        case .forbidden(let detail):
            return join("GitHub 拒绝了这次请求。", detail)
        case .notFound(let detail):
            return join("没有找到。", detail)
        case .conflict(let detail):
            return join("文件版本冲突，请重新打开后再提交。", detail)
        case .validation(let detail):
            return join("GitHub 没有接受这些内容。", detail)
        case .http(let code, let detail):
            return join("HTTP \(code)", detail)
        case .exhausted(let detail):
            return detail.isEmpty ? "所有线路都失败了" : detail
        case .rateLimited(let detail):
            return join("GitHub 请求太频繁，请稍后再试。", detail)
        case .tooLarge:
            return "文件超过约 700KB，Contents API 一次提交不了这么大。"
        }
    }

    private func join(_ base: String, _ detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return base }
        return base + "\n" + detail
    }
}

final class GitHubClient: @unchecked Sendable {
    private let mirrors: MirrorSettings
    private let tokenBox: TokenBox
    let routeGate: RouteGate
    private let sessionLock = NSLock()
    private var currentSession: URLSession
    private var session: URLSession {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return currentSession
    }
    private let redirector = RedirectGuard()
    private var decoder: JSONDecoder { GitHubDecoder.make() }
    private var encoder: JSONEncoder { JSONEncoder() }
    private let log = Logger(subsystem: "app.lan.githubmobile", category: "api")

    init(mirrors: MirrorSettings, tokenBox: TokenBox, routeGate: RouteGate) {
        self.mirrors = mirrors
        self.tokenBox = tokenBox
        self.routeGate = routeGate
        self.currentSession = URLSession(configuration: .ephemeral)
        rebuildSession()
    }

    func rebuildSession() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let (mode, port) = routeGate.snapshot()
        if mode == .ssh, let port, let endpointPort = NWEndpoint.Port(rawValue: port) {
            let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: endpointPort)
            config.proxyConfigurations = [ProxyConfiguration(socksv5Proxy: endpoint)]
        }
        let fresh = URLSession(configuration: config, delegate: nil, delegateQueue: nil)
        sessionLock.lock()
        let old = currentSession
        currentSession = fresh
        sessionLock.unlock()
        old.finishTasksAndInvalidate()
    }

    func currentUser() async throws -> GHUser { try await get("/user") }

    private var hasToken: Bool { tokenBox.token?.isEmpty == false }

    func listRepos(page: Int) async throws -> ListPage<GHRepo> {
        let (items, next): ([GHRepo], Int?) = try await fetchPage("/user/repos", query: [
            URLQueryItem(name: "per_page", value: "100"),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "visibility", value: "all"),
            URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member")
        ])
        return ListPage(items: items, nextPage: next)
    }

    func listStarred(page: Int) async throws -> ListPage<GHRepo> {
        let (items, next): ([GHRepo], Int?) = try await fetchPage("/user/starred", query: [
            URLQueryItem(name: "per_page", value: "50"),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "sort", value: "updated")
        ])
        return ListPage(items: items, nextPage: next)
    }

    func searchRepos(query: String, page: Int) async throws -> RepoSearchPage {
        let (payload, next): (GHRepoSearch, Int?) = try await fetchPagePublic("/search/repositories", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "page", value: String(page))
        ])
        return RepoSearchPage(items: payload.items, total: payload.totalCount, nextPage: next)
    }

    func repo(owner: String, name: String) async throws -> GHRepo {
        try await getPublic(repoPath(owner, name))
    }

    func updateDescription(owner: String, name: String, description: String) async throws -> GHRepo {
        try await sendJSON(repoPath(owner, name), method: "PATCH", body: ["description": description])
    }

    func createRepo(name: String, description: String, isPrivate: Bool, autoInit: Bool) async throws -> GHRepo {
        let body = CreateRepoBody(name: name, description: description, isPrivate: isPrivate, autoInit: autoInit)
        return try await sendEncoded("/user/repos", method: "POST", body: body)
    }

    func isStarred(owner: String, name: String) async throws -> Bool {
        let result = try await request("/user/starred/\(owner)/\(name)", method: "GET")
        if result.status == 204 { return true }
        if result.status == 404 { return false }
        try throwIfBad(result)
        return false
    }

    func setStar(owner: String, name: String, starred: Bool) async throws {
        let result = try await request("/user/starred/\(owner)/\(name)", method: starred ? "PUT" : "DELETE")
        if result.status == 204 || result.status == 304 { return }
        try throwIfBad(result)
    }

    func branches(owner: String, name: String) async throws -> [GHBranch] {
        try await getPublic(repoPath(owner, name, extra: "/branches"), query: [URLQueryItem(name: "per_page", value: "100")])
    }

    func commits(owner: String, name: String, sha: String, page: Int) async throws -> ListPage<GHCommit> {
        let (items, next): ([GHCommit], Int?) = try await fetchPagePublic(repoPath(owner, name, extra: "/commits"), query: [
            URLQueryItem(name: "sha", value: sha),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "page", value: String(page))
        ])
        return ListPage(items: items, nextPage: next)
    }

    func commit(owner: String, name: String, sha: String) async throws -> GHCommit {
        try await getPublic(repoPath(owner, name, extra: "/commits/\(sha)"))
    }

    func branchSHA(owner: String, name: String, branch: String) async throws -> String {
        let ref: GHRef = try await get(repoPath(owner, name, extra: "/git/ref/heads/\(branch)"))
        return ref.object.sha
    }

    func createBranch(owner: String, name: String, branch: String, fromSHA: String) async throws {
        let result = try await request(repoPath(owner, name, extra: "/git/refs"), method: "POST", json: ["ref": "refs/heads/\(branch)", "sha": fromSHA])
        try throwIfBad(result)
    }

    func readme(owner: String, name: String, ref: String) async throws -> GHContent {
        try await getPublic(repoPath(owner, name, extra: "/readme"), query: [URLQueryItem(name: "ref", value: ref)])
    }

    func issues(owner: String, name: String, state: String, page: Int) async throws -> ListPage<GHIssue> {
        let (items, next): ([GHIssue], Int?) = try await fetchPagePublic(repoPath(owner, name, extra: "/issues"), query: [
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "page", value: String(page))
        ])
        return ListPage(items: items, nextPage: next)
    }

    func issue(owner: String, name: String, number: Int) async throws -> GHIssue {
        try await getPublic(repoPath(owner, name, extra: "/issues/\(number)"))
    }

    func createIssue(owner: String, name: String, title: String, body: String) async throws -> GHIssue {
        try await sendJSON(repoPath(owner, name, extra: "/issues"), method: "POST", body: ["title": title, "body": body])
    }

    func setIssueState(owner: String, name: String, number: Int, state: String) async throws -> GHIssue {
        try await sendJSON(repoPath(owner, name, extra: "/issues/\(number)"), method: "PATCH", body: ["state": state])
    }

    func comments(owner: String, name: String, number: Int) async throws -> [GHComment] {
        try await getPublic(repoPath(owner, name, extra: "/issues/\(number)/comments"), query: [URLQueryItem(name: "per_page", value: "100")])
    }

    func addComment(owner: String, name: String, number: Int, body: String) async throws -> GHComment {
        try await sendJSON(repoPath(owner, name, extra: "/issues/\(number)/comments"), method: "POST", body: ["body": body])
    }

    func pulls(owner: String, name: String, state: String, page: Int) async throws -> ListPage<GHPull> {
        let (items, next): ([GHPull], Int?) = try await fetchPagePublic(repoPath(owner, name, extra: "/pulls"), query: [
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "page", value: String(page))
        ])
        return ListPage(items: items, nextPage: next)
    }

    func pull(owner: String, name: String, number: Int) async throws -> GHPull {
        try await getPublic(repoPath(owner, name, extra: "/pulls/\(number)"))
    }

    func pullFiles(owner: String, name: String, number: Int) async throws -> [GHPullFile] {
        try await getPublic(repoPath(owner, name, extra: "/pulls/\(number)/files"), query: [URLQueryItem(name: "per_page", value: "100")])
    }

    func createPull(owner: String, name: String, title: String, head: String, base: String, body: String) async throws -> GHPull {
        try await sendJSON(repoPath(owner, name, extra: "/pulls"), method: "POST", body: ["title": title, "head": head, "base": base, "body": body])
    }

    func mergePull(owner: String, name: String, number: Int, method: String = "merge") async throws {
        let result = try await request(repoPath(owner, name, extra: "/pulls/\(number)/merge"), method: "PUT", json: ["merge_method": method])
        try throwIfBad(result)
    }

    func submitReview(owner: String, name: String, number: Int, event: String, body: String) async throws {
        guard hasToken else { throw GitHubClientError.notSignedIn }
        let result = try await request(
            repoPath(owner, name, extra: "/pulls/\(number)/reviews"),
            method: "POST",
            json: ["event": event, "body": body]
        )
        try throwIfBad(result)
    }

    func fork(owner: String, name: String) async throws -> String {
        let result = try await request(repoPath(owner, name, extra: "/forks"), method: "POST")
        if result.status == 202 { return "GitHub 已开始派生，过一会儿会出现在你的仓库列表里。" }
        try throwIfBad(result)
        let repo = try decoder.decode(GHRepo.self, from: result.data)
        return "已派生到 \(repo.fullName)"
    }

    func contents(owner: String, name: String, path: String, ref: String) async throws -> ContentsPayload {
        let extra = path.isEmpty ? "/contents" : "/contents/\(path)"
        let result = try await requestPublic(repoPath(owner, name, extra: extra), query: [URLQueryItem(name: "ref", value: ref)])
        try throwIfBad(result)
        return try ContentsPayload.decode(result.data, decoder: decoder)
    }

    func saveFile(owner: String, name: String, path: String, message: String, text: String, sha: String?, branch: String) async throws {
        guard Data(text.utf8).count <= 700_000 else { throw GitHubClientError.tooLarge }
        let body = FileWriteBody(message: message, content: GitHubBase64.encode(text), sha: sha, branch: branch)
        let result = try await request(repoPath(owner, name, extra: "/contents/\(path)"), method: "PUT", encoded: body)
        try throwIfBad(result)
    }

    func deleteFile(owner: String, name: String, path: String, message: String, sha: String, branch: String) async throws {
        let result = try await request(
            repoPath(owner, name, extra: "/contents/\(path)"),
            method: "DELETE",
            json: ["message": message, "sha": sha, "branch": branch]
        )
        try throwIfBad(result)
    }

    func searchUsers(query: String, page: Int) async throws -> (items: [GHUser], total: Int, nextPage: Int?) {
        let (payload, next): (GHUserSearch, Int?) = try await fetchPagePublic("/search/users", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "page", value: String(page))
        ])
        return (payload.items, payload.totalCount, next)
    }

    func user(login: String) async throws -> GHUser {
        try await getPublic("/users/\(login)")
    }

    func userRepos(login: String, page: Int) async throws -> ListPage<GHRepo> {
        let (items, next): ([GHRepo], Int?) = try await fetchPagePublic("/users/\(login)/repos", query: [
            URLQueryItem(name: "per_page", value: "50"),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "sort", value: "updated")
        ])
        return ListPage(items: items, nextPage: next)
    }

    func searchCode(query: String, page: Int) async throws -> (items: [GHCodeItem], total: Int, nextPage: Int?) {
        guard hasToken else {
            throw GitHubClientError.validation("GitHub 的代码搜索接口规定必须带令牌，公开仓库也一样。令牌只发给 api.github.com。")
        }
        let (payload, next): (GHCodeSearch, Int?) = try await fetchPage("/search/code", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "page", value: String(page))
        ])
        return (payload.items, payload.totalCount, next)
    }

    func tags(owner: String, name: String) async throws -> [GHTag] {
        try await getPublic(repoPath(owner, name, extra: "/tags"), query: [URLQueryItem(name: "per_page", value: "100")])
    }

    func releases(owner: String, name: String) async throws -> [GHRelease] {
        try await getPublic(repoPath(owner, name, extra: "/releases"), query: [URLQueryItem(name: "per_page", value: "30")])
    }

    func workflowRuns(owner: String, name: String) async throws -> [GHWorkflowRun] {
        let payload: GHWorkflowRuns = try await getPublic(repoPath(owner, name, extra: "/actions/runs"), query: [URLQueryItem(name: "per_page", value: "30")])
        return payload.workflowRuns
    }

    func workflowJobs(owner: String, name: String, runID: Int) async throws -> [GHWorkflowJob] {
        let payload: GHWorkflowJobs = try await getPublic(repoPath(owner, name, extra: "/actions/runs/\(runID)/jobs"))
        return payload.jobs
    }

    func notifications() async throws -> [GHNotification] {
        guard hasToken else { throw GitHubClientError.notSignedIn }
        return try await get("/notifications", query: [
            URLQueryItem(name: "all", value: "true"),
            URLQueryItem(name: "per_page", value: "50")
        ])
    }

    func markNotificationRead(id: String) async throws {
        guard hasToken else { throw GitHubClientError.notSignedIn }
        let result = try await request("/notifications/threads/\(id)", method: "PATCH")
        try throwIfBad(result)
    }

    func markAllNotificationsRead() async throws {
        guard hasToken else { throw GitHubClientError.notSignedIn }
        let result = try await request("/notifications", method: "PUT")
        try throwIfBad(result)
    }

    func projects(owner: String, name: String) async throws -> [GHProject] {
        let result = try await request(
            repoPath(owner, name, extra: "/projects"),
            method: "GET",
            query: [URLQueryItem(name: "per_page", value: "30")],
            authenticated: hasToken,
            accept: "application/vnd.github.inertia-preview+json"
        )
        if result.status == 410 {
            throw GitHubClientError.http(410, "GitHub 已关闭经典 Projects 的 REST 接口。Projects v2 没有对等的 REST 列表，这里不编造项目。")
        }
        try throwIfBad(result)
        return try decoder.decode([GHProject].self, from: result.data)
    }

    func wikiPages(owner: String, name: String) async throws -> [GHContent] {
        let result = try await requestPublic("/repos/\(owner)/\(name).wiki/contents")
        try throwIfBad(result)
        if let pages = try? decoder.decode([GHContent].self, from: result.data) {
            return pages
        }
        return []
    }

    func reviewComments(owner: String, name: String, number: Int) async throws -> [GHReviewComment] {
        try await getPublic(repoPath(owner, name, extra: "/pulls/\(number)/comments"), query: [URLQueryItem(name: "per_page", value: "100")])
    }

    func addReviewComment(owner: String, name: String, number: Int, body: String, commitID: String, path: String, line: Int) async throws -> GHReviewComment {
        guard hasToken else { throw GitHubClientError.notSignedIn }
        let payload: [String: Any] = [
            "body": body,
            "commit_id": commitID,
            "path": path,
            "line": line,
            "side": "RIGHT"
        ]
        let result = try await requestObject(repoPath(owner, name, extra: "/pulls/\(number)/comments"), method: "POST", object: payload)
        try throwIfBad(result)
        return try decoder.decode(GHReviewComment.self, from: result.data)
    }

    func commitFiles(owner: String, name: String, branch: String, message: String, files: [(path: String, text: String)]) async throws -> String {
        guard hasToken else { throw GitHubClientError.notSignedIn }
        guard !files.isEmpty else { throw GitHubClientError.validation("没有要提交的文件。") }
        let head = try await branchSHA(owner: owner, name: name, branch: branch)
        let parent: GitCommitNode = try await get(repoPath(owner, name, extra: "/git/commits/\(head)"))
        var entries: [[String: String]] = []
        for file in files {
            guard Data(file.text.utf8).count <= 700_000 else { throw GitHubClientError.tooLarge }
            let blob = try await requestObject(repoPath(owner, name, extra: "/git/blobs"), method: "POST", object: [
                "content": file.text,
                "encoding": "utf-8"
            ])
            try throwIfBad(blob)
            let sha = try decoder.decode(GitSHA.self, from: blob.data).sha
            entries.append(["path": file.path, "mode": "100644", "type": "blob", "sha": sha])
        }
        let tree = try await requestObject(repoPath(owner, name, extra: "/git/trees"), method: "POST", object: [
            "base_tree": parent.tree.sha,
            "tree": entries
        ])
        try throwIfBad(tree)
        let treeSHA = try decoder.decode(GitSHA.self, from: tree.data).sha
        let commit = try await requestObject(repoPath(owner, name, extra: "/git/commits"), method: "POST", object: [
            "message": message,
            "tree": treeSHA,
            "parents": [head]
        ])
        try throwIfBad(commit)
        let commitSHA = try decoder.decode(GitSHA.self, from: commit.data).sha
        let updated = try await requestObject(repoPath(owner, name, extra: "/git/refs/heads/\(branch)"), method: "PATCH", object: ["sha": commitSHA])
        try throwIfBad(updated)
        return commitSHA
    }

    func downloadReleaseAsset(from officialURL: URL, fileName: String) async throws -> URL {
        guard OfficialHosts.isOfficial(officialURL) else { throw GitHubClientError.badURL }
        let (mode, socksPort) = routeGate.snapshot()
        if mode == .ssh, socksPort == nil {
            throw GitHubClientError.validation("SSH 代理还没有连上。到设置里连接你的服务器后再下载。")
        }
        let temporary: URL
        if mode == .mirrors {
            temporary = try await downloadAssetThroughMirrors(officialURL)
        } else {
            temporary = try await downloadAssetDirect(officialURL, allowToken: hasToken)
        }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let cleaned = fileName.split(separator: "/").last.map(String.init) ?? "download"
        let destination = folder.appendingPathComponent(cleaned.isEmpty ? "download" : cleaned)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }

    private func downloadAssetDirect(_ url: URL, allowToken: Bool) async throws -> URL {
        var request = URLRequest(url: url)
        request.setValue("LanGitHub/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        if allowToken, let token = tokenBox.token, !token.isEmpty, OfficialHosts.isOfficial(url) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (location, response) = try await session.download(for: request, delegate: redirector)
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.moveItem(at: location, to: kept)
        guard let http = response as? HTTPURLResponse else { throw GitHubClientError.badURL }
        if !(200..<300).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: kept)
            if http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 404, !allowToken || tokenBox.token == nil {
                throw GitHubClientError.validation("这个附件需要令牌。请先在设置里保存令牌，并把线路选成官方直连或我的 SSH。")
            }
            throw GitHubClientError.http(http.statusCode, "附件没有下载下来。")
        }
        return kept
    }

    private func downloadAssetThroughMirrors(_ officialURL: URL) async throws -> URL {
        let snapshot = await mirrors.snapshot()
        let candidates = Router.candidates(snapshot: snapshot, authenticated: false, now: Date())
        guard !candidates.isEmpty else { throw GitHubClientError.noRoute }
        var sawAuthRefusal = false
        for endpoint in candidates {
            guard let routed = Router.routedURL(endpoint: endpoint, officialURL: officialURL) else { continue }
            var request = URLRequest(url: routed)
            request.timeoutInterval = snapshot.timeoutSeconds
            request.setValue("LanGitHub/1.0", forHTTPHeaderField: "User-Agent")
            request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
            do {
                let (location, response) = try await session.download(for: request, delegate: redirector)
                let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try? FileManager.default.moveItem(at: location, to: kept)
                guard let http = response as? HTTPURLResponse else {
                    try? FileManager.default.removeItem(at: kept)
                    continue
                }
                let sample: Data = {
                    guard let handle = try? FileHandle(forReadingFrom: kept) else { return Data() }
                    let data = try? handle.read(upToCount: 120)
                    try? handle.close()
                    return data ?? Data()
                }()
                if Failover.shouldTryNext(trust: endpoint.trust, status: http.statusCode, body: sample) {
                    try? FileManager.default.removeItem(at: kept)
                    await mirrors.recordFailure(endpoint: endpoint, authenticated: false, host: officialURL.host ?? "", reason: "HTTP \(http.statusCode)")
                    continue
                }
                if !(200..<300).contains(http.statusCode) {
                    try? FileManager.default.removeItem(at: kept)
                    if http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 404 {
                        sawAuthRefusal = true
                    }
                    continue
                }
                await mirrors.recordSuccess(endpoint: endpoint, authenticated: false)
                return kept
            } catch {
                await mirrors.recordFailure(endpoint: endpoint, authenticated: false, host: officialURL.host ?? "", reason: "下载失败")
            }
        }
        if sawAuthRefusal {
            if hasToken {
                throw GitHubClientError.validation("镜像不能携带令牌。请把线路改成「官方直连」或「我的 SSH」后再下载这个附件。")
            }
            throw GitHubClientError.validation("这个附件需要令牌。请先在设置里保存令牌，并把线路选成官方直连或我的 SSH。")
        }
        throw GitHubClientError.exhausted("附件没有从当前线路下载下来。")
    }

    func publicRaw(owner: String, name: String, ref: String, path: String) async throws -> Data {
        let urlString = "https://raw.githubusercontent.com/\(pathPiece(owner))/\(pathPiece(name))/\(encodeSlashes(ref))/\(encodeSlashes(path))"
        guard let url = URL(string: urlString) else { throw GitHubClientError.badURL }
        let result = try await request(url: url, method: "GET", authenticated: false, jsonAPI: false, body: nil)
        try throwIfBad(result)
        return result.data
    }

    func publicBytes(officialURL: URL) async throws -> Data {
        let result = try await request(url: officialURL, method: "GET", authenticated: false, jsonAPI: false, body: nil)
        try throwIfBad(result)
        return result.data
    }

    func refreshRoutes() async -> String {
        var notes: [String] = []
        if let raw = URL(string: "https://raw.githubusercontent.com/github/gitignore/main/Swift.gitignore") {
            do {
                let data = try await publicBytes(officialURL: raw)
                notes.append(String(data: data, encoding: .utf8)?.contains("Xcode") == true ? "公开文件可用" : "公开文件返回了异常内容")
            } catch {
                notes.append("公开文件失败")
            }
        }
        if tokenBox.token != nil {
            do {
                _ = try await currentUser()
                notes.append("登录接口可用")
            } catch {
                notes.append("登录接口失败")
            }
        }
        return notes.joined(separator: "，")
    }

    func probe(endpoint: MirrorEndpoint) async -> ProbeReport {
        let raw = URL(string: "https://raw.githubusercontent.com/github/gitignore/main/Swift.gitignore")!
        let zen = URL(string: "https://api.github.com/zen")!
        let file = await probeOnce(endpoint: endpoint, url: raw) { $0.contains("Xcode") || $0.contains("xcuserdata") }
        let api = await probeOnce(endpoint: endpoint, url: zen) { !$0.isEmpty && !$0.lowercased().contains("<html") }
        return ProbeReport(file: file, api: api)
    }

    private func probeOnce(endpoint: MirrorEndpoint, url: URL, accept: (String) -> Bool) async -> ProbeLine {
        let started = Date()
        do {
            let result = try await perform(
                endpoint: endpoint,
                url: url,
                method: "GET",
                body: nil,
                jsonAPI: false,
                attach: false,
                timeout: 10,
                accept: nil
            )
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let text = String(data: result.data.prefix(500), encoding: .utf8) ?? ""
            if (200...299).contains(result.status), accept(text) {
                return ProbeLine(ok: true, detail: "HTTP \(result.status) · \(ms) ms")
            }
            if endpoint.trust == .official, url.host == "api.github.com", result.status == 403 {
                return ProbeLine(ok: false, detail: "HTTP 403 · \(ms) ms。没带令牌时 API 可能被限流，这不能说明登录会失败。")
            }
            return ProbeLine(ok: false, detail: "HTTP \(result.status) · \(ms) ms，内容不像预期")
        } catch {
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            return ProbeLine(ok: false, detail: "\(short(error)) · \(ms) ms")
        }
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], authenticated: Bool = true) async throws -> T {
        let result = try await request(path, method: "GET", query: query, authenticated: authenticated)
        try throwIfBad(result)
        do { return try decoder.decode(T.self, from: result.data) }
        catch { throw GitHubClientError.http(result.status, "响应无法解析") }
    }

    private func fetchPage<T: Decodable>(_ path: String, authenticated: Bool = true, query: [URLQueryItem]) async throws -> (T, Int?) {
        let result = try await request(path, method: "GET", query: query, authenticated: authenticated)
        try throwIfBad(result)
        let next = LinkHeader.nextPage(from: result.response.value(forHTTPHeaderField: "Link"))
        do { return (try decoder.decode(T.self, from: result.data), next) }
        catch { throw GitHubClientError.http(result.status, "响应无法解析") }
    }

    private func getPublic<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let result = try await requestPublic(path, query: query)
        try throwIfBad(result)
        do { return try decoder.decode(T.self, from: result.data) }
        catch { throw GitHubClientError.http(result.status, "响应无法解析") }
    }

    private func fetchPagePublic<T: Decodable>(_ path: String, query: [URLQueryItem]) async throws -> (T, Int?) {
        let result = try await requestPublic(path, query: query)
        try throwIfBad(result)
        let next = LinkHeader.nextPage(from: result.response.value(forHTTPHeaderField: "Link"))
        do { return (try decoder.decode(T.self, from: result.data), next) }
        catch { throw GitHubClientError.http(result.status, "响应无法解析") }
    }

    /// Public reads try the official API first. If that fails, the same request is
    /// repeated with no token so mirrors can serve public data.
    private func requestPublic(_ path: String, query: [URLQueryItem] = []) async throws -> Performed {
        let url = try apiURL(path, query: query)
        if hasToken {
            do {
                let result = try await request(url: url, method: "GET", authenticated: true, jsonAPI: true, body: nil, accept: nil)
                if (200...299).contains(result.status) || result.status == 404 || result.status == 409 || result.status == 422 {
                    return result
                }
            } catch {
                // Official authenticated attempt failed. Public mirrors are next, still without the token.
            }
        }
        return try await request(url: url, method: "GET", authenticated: false, jsonAPI: true, body: nil, accept: nil)
    }

    private func requestObject(_ path: String, method: String, object: [String: Any]) async throws -> Performed {
        let data = try JSONSerialization.data(withJSONObject: object)
        return try await request(url: try apiURL(path, query: []), method: method, authenticated: true, jsonAPI: true, body: data, accept: nil)
    }

    private func sendJSON<T: Decodable>(_ path: String, method: String, body: [String: String]) async throws -> T {
        let result = try await request(path, method: method, json: body)
        try throwIfBad(result)
        do { return try decoder.decode(T.self, from: result.data) }
        catch { throw GitHubClientError.http(result.status, "响应无法解析") }
    }

    private func sendEncoded<Body: Encodable, T: Decodable>(_ path: String, method: String, body: Body) async throws -> T {
        let result = try await request(path, method: method, encoded: body)
        try throwIfBad(result)
        do { return try decoder.decode(T.self, from: result.data) }
        catch { throw GitHubClientError.http(result.status, "响应无法解析") }
    }

    private func request(
        _ path: String,
        method: String,
        query: [URLQueryItem] = [],
        authenticated: Bool = true,
        json: [String: String]? = nil,
        encoded: (any Encodable)? = nil,
        accept: String? = nil
    ) async throws -> Performed {
        let body: Data?
        if let json {
            body = try JSONSerialization.data(withJSONObject: json)
        } else if let encoded {
            body = try encoder.encode(AnyEncodable(encoded))
        } else {
            body = nil
        }
        return try await request(url: try apiURL(path, query: query), method: method, authenticated: authenticated, jsonAPI: true, body: body, accept: accept)
    }

    private func request(url: URL, method: String, authenticated: Bool, jsonAPI: Bool, body: Data?, accept: String? = nil) async throws -> Performed {
        let (mode, socksPort) = routeGate.snapshot()
        if mode == .ssh && socksPort == nil {
            throw GitHubClientError.validation("SSH 代理还没有连上。到设置里填写你自己的服务器并连接。")
        }
        if authenticated, tokenBox.token == nil { throw GitHubClientError.notSignedIn }
        let authed = authenticated && tokenBox.token != nil
        let snapshot = await mirrors.snapshot()
        var candidates = Router.candidates(snapshot: snapshot, authenticated: authed, now: Date())
        if mode != .mirrors {
            candidates = candidates.filter { $0.trust == .official }
        }
        guard !candidates.isEmpty else { throw GitHubClientError.noRoute }
        var notes: [String] = []
        for endpoint in candidates {
            let attach = TokenPolicy.shouldAttachAuthorization(endpoint: endpoint, authenticated: authed)
            do {
                let performed = try await perform(
                    endpoint: endpoint,
                    url: url,
                    method: method,
                    body: body,
                    jsonAPI: jsonAPI,
                    attach: attach,
                    timeout: snapshot.timeoutSeconds,
                    accept: accept
                )
                if Failover.shouldTryNext(trust: endpoint.trust, status: performed.status, body: performed.data) {
                    let reason = "HTTP \(performed.status)"
                    notes.append("\(endpoint.name)：\(reason)")
                    await mirrors.recordFailure(endpoint: endpoint, authenticated: authed, host: url.host ?? "", reason: reason)
                    continue
                }
                await mirrors.recordSuccess(endpoint: endpoint, authenticated: authed)
                await captureRate(performed.response)
                log.debug("\(endpoint.name, privacy: .public) \(performed.status, privacy: .public)")
                return performed
            } catch {
                let reason = short(error)
                notes.append("\(endpoint.name)：\(reason)")
                await mirrors.recordFailure(endpoint: endpoint, authenticated: authed, host: url.host ?? "", reason: reason)
            }
        }
        throw GitHubClientError.exhausted(notes.joined(separator: "\n"))
    }

    private func perform(
        endpoint: MirrorEndpoint,
        url: URL,
        method: String,
        body: Data?,
        jsonAPI: Bool,
        attach: Bool,
        timeout: TimeInterval,
        accept: String?
    ) async throws -> Performed {
        guard let routed = Router.routedURL(endpoint: endpoint, officialURL: url) else {
            throw GitHubClientError.badURL
        }
        var request = URLRequest(url: routed)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.httpBody = body
        request.setValue("LanGitHub/1.0", forHTTPHeaderField: "User-Agent")
        if let accept {
            request.setValue(accept, forHTTPHeaderField: "Accept")
        } else if jsonAPI {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        } else {
            request.setValue("*/*", forHTTPHeaderField: "Accept")
        }
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if attach, let token = tokenBox.token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request, delegate: redirector)
        guard let http = response as? HTTPURLResponse else { throw GitHubClientError.badURL }
        return Performed(data: data, response: http)
    }

    private func throwIfBad(_ result: Performed) throws {
        if (200..<300).contains(result.status) { return }
        let message = safeServer((try? decoder.decode(GHErrorEnvelope.self, from: result.data))?.best)
        let lower = message?.lowercased() ?? ""
        let looksRateLimited = result.status == 429
            || (result.status == 403 && (lower.contains("rate limit") || lower.contains("abuse detection")))
        if looksRateLimited {
            var parts: [String] = []
            if let message, !message.isEmpty { parts.append(message) }
            if let retry = result.response.value(forHTTPHeaderField: "Retry-After") {
                parts.append("请在约 \(retry) 秒后重试。")
            } else if let reset = result.response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init) {
                let seconds = max(0, Int(Date(timeIntervalSince1970: reset).timeIntervalSinceNow.rounded(.up)))
                parts.append("请在约 \(seconds) 秒后重试。")
            }
            throw GitHubClientError.rateLimited(parts.joined(separator: " "))
        }
        switch result.status {
        case 401: throw GitHubClientError.unauthorized(message)
        case 403: throw GitHubClientError.forbidden(message)
        case 404: throw GitHubClientError.notFound(message)
        case 409: throw GitHubClientError.conflict(message)
        case 422: throw GitHubClientError.validation(message)
        default: throw GitHubClientError.http(result.status, message)
        }
    }

    private func captureRate(_ response: HTTPURLResponse) async {
        guard let remaining = response.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init),
              let limit = response.value(forHTTPHeaderField: "X-RateLimit-Limit").flatMap(Int.init)
        else { return }
        let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
        await mirrors.updateRate(remaining: remaining, limit: limit, reset: reset)
    }

    private func safeServer(_ message: String?) -> String? {
        guard var message else { return nil }
        let lower = message.lowercased()
        if lower.contains("ghp_") || lower.contains("github_pat_") || lower.contains("bearer ") { return nil }
        if message.count > 280 { message = String(message.prefix(280)) }
        return message
    }

    private func short(_ error: Error) -> String {
        if let url = error as? URLError {
            switch url.code {
            case .timedOut: return "超时"
            case .notConnectedToInternet, .networkConnectionLost: return "没有网络"
            case .cannotFindHost, .dnsLookupFailed: return "域名解析失败"
            case .cannotConnectToHost, .secureConnectionFailed: return "连不上"
            default: return "网络失败"
            }
        }
        if let client = error as? GitHubClientError { return client.chinese }
        return "失败"
    }

    private func apiURL(_ path: String, query: [URLQueryItem]) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        let encoded = path.split(separator: "/", omittingEmptySubsequences: false).map { segment -> String in
            let text = String(segment)
            guard !text.isEmpty else { return "" }
            return text.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? text
        }.joined(separator: "/")
        components.percentEncodedPath = encoded.hasPrefix("/") ? encoded : "/" + encoded
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw GitHubClientError.badURL }
        return url
    }

    private func repoPath(_ owner: String, _ name: String, extra: String = "") -> String {
        "/repos/\(owner)/\(name)\(extra)"
    }

    private func pathPiece(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private func encodeSlashes(_ path: String) -> String {
        path.split(separator: "/").map { pathPiece(String($0)) }.joined(separator: "/")
    }
}

private struct GitSHA: Decodable { var sha: String }
private struct GitCommitNode: Decodable {
    struct Tree: Decodable { var sha: String }
    var tree: Tree
}

private struct Performed {
    var data: Data
    var response: HTTPURLResponse
    var status: Int { response.statusCode }
}

private struct AnyEncodable: Encodable {
    private let encodeClosure: (Encoder) throws -> Void
    init(_ value: any Encodable) {
        encodeClosure = value.encode
    }
    func encode(to encoder: Encoder) throws { try encodeClosure(encoder) }
}

private struct CreateRepoBody: Encodable {
    var name: String
    var description: String
    var isPrivate: Bool
    var autoInit: Bool
    enum CodingKeys: String, CodingKey {
        case name, description
        case isPrivate = "private"
        case autoInit = "auto_init"
    }
}

private struct FileWriteBody: Encodable {
    var message: String
    var content: String
    var sha: String?
    var branch: String
    enum CodingKeys: String, CodingKey { case message, content, sha, branch }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(message, forKey: .message)
        try container.encode(content, forKey: .content)
        try container.encode(branch, forKey: .branch)
        try container.encodeIfPresent(sha, forKey: .sha)
    }
}

private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var next = request
        let intended = task.originalRequest?.value(forHTTPHeaderField: "Authorization") != nil
        if TokenPolicy.redirectKeepsAuthorization(from: task.originalRequest?.url, to: request.url, intended: intended) == false {
            next.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(next)
    }
}
