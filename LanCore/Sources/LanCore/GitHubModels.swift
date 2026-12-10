import Foundation

public enum GitHubDecoder {
    public static func make() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}

public struct GHOwner: Decodable, Sendable, Equatable, Identifiable {
    public var login: String
    public var id: Int
    public var avatarUrl: URL?

    public init(login: String, id: Int, avatarUrl: URL? = nil) {
        self.login = login
        self.id = id
        self.avatarUrl = avatarUrl
    }

    enum CodingKeys: String, CodingKey {
        case login, id, avatarUrl
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        login = try container.decode(String.self, forKey: .login)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        avatarUrl = container.decodeURL(.avatarUrl)
    }
}

public struct GHPermissions: Decodable, Sendable, Equatable {
    public var admin: Bool
    public var push: Bool
    public var pull: Bool

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        admin = try container.decodeIfPresent(Bool.self, forKey: .admin) ?? false
        push = try container.decodeIfPresent(Bool.self, forKey: .push) ?? false
        pull = try container.decodeIfPresent(Bool.self, forKey: .pull) ?? false
    }

    enum CodingKeys: String, CodingKey { case admin, push, pull }
}

public struct GHRepo: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var fullName: String
    public var owner: GHOwner
    public var description: String?
    public var isPrivate: Bool
    public var isFork: Bool
    public var htmlUrl: URL?
    public var cloneUrl: URL?
    public var defaultBranch: String
    public var stargazersCount: Int
    public var forksCount: Int
    public var openIssuesCount: Int
    public var language: String?
    public var updatedAt: Date?
    public var permissions: GHPermissions?

    enum CodingKeys: String, CodingKey {
        case id, name, fullName, owner, description, language, permissions
        case isPrivate = "private"
        case isFork = "fork"
        case htmlUrl, cloneUrl, defaultBranch, stargazersCount, forksCount, openIssuesCount, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        owner = try container.decode(GHOwner.self, forKey: .owner)
        fullName = try container.decodeIfPresent(String.self, forKey: .fullName) ?? "\(owner.login)/\(name)"
        description = try container.decodeIfPresent(String.self, forKey: .description)
        isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        isFork = try container.decodeIfPresent(Bool.self, forKey: .isFork) ?? false
        htmlUrl = container.decodeURL(.htmlUrl)
        cloneUrl = container.decodeURL(.cloneUrl)
        defaultBranch = try container.decodeIfPresent(String.self, forKey: .defaultBranch) ?? "main"
        stargazersCount = try container.decodeIfPresent(Int.self, forKey: .stargazersCount) ?? 0
        forksCount = try container.decodeIfPresent(Int.self, forKey: .forksCount) ?? 0
        openIssuesCount = try container.decodeIfPresent(Int.self, forKey: .openIssuesCount) ?? 0
        language = try container.decodeIfPresent(String.self, forKey: .language)
        updatedAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? "")
        permissions = try container.decodeIfPresent(GHPermissions.self, forKey: .permissions)
    }
}

public struct GHRepoSearch: Decodable, Sendable {
    public var totalCount: Int
    public var items: [GHRepo]

    enum CodingKeys: String, CodingKey { case totalCount, items }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        items = try container.decodeIfPresent([GHRepo].self, forKey: .items) ?? []
    }
}

public struct GHUser: Decodable, Sendable, Equatable, Identifiable {
    public var login: String
    public var id: Int
    public var avatarUrl: URL?
    public var name: String?
    public var bio: String?
    public var publicRepos: Int?
    public var followers: Int?
    public var following: Int?

    enum CodingKeys: String, CodingKey {
        case login, id, avatarUrl, name, bio, publicRepos, followers, following
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        login = try container.decode(String.self, forKey: .login)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        avatarUrl = container.decodeURL(.avatarUrl)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        bio = try container.decodeIfPresent(String.self, forKey: .bio)
        publicRepos = try container.decodeIfPresent(Int.self, forKey: .publicRepos)
        followers = try container.decodeIfPresent(Int.self, forKey: .followers)
        following = try container.decodeIfPresent(Int.self, forKey: .following)
    }
}

public struct GHLabel: Decodable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var color: String

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        color = try container.decodeIfPresent(String.self, forKey: .color) ?? "888888"
    }

    enum CodingKeys: String, CodingKey { case name, color }
}

public struct GHPullLink: Decodable, Sendable, Equatable {
    public var url: URL?

    enum CodingKeys: String, CodingKey { case url }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        url = container.decodeURL(.url)
    }
}

public struct GHIssue: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var number: Int
    public var title: String
    public var body: String?
    public var state: String
    public var user: GHUser?
    public var comments: Int
    public var labels: [GHLabel]
    public var createdAt: Date?
    public var updatedAt: Date?
    public var htmlUrl: URL?
    public var pullRequest: GHPullLink?

    public var isPullRequest: Bool { pullRequest != nil }

    enum CodingKeys: String, CodingKey {
        case id, number, title, body, state, user, comments, labels
        case createdAt, updatedAt, htmlUrl, pullRequest
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decodeIfPresent(Int.self, forKey: .id)
        number = try container.decode(Int.self, forKey: .number)
        id = decodedID ?? number
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body)
        state = try container.decodeIfPresent(String.self, forKey: .state) ?? "open"
        user = try container.decodeIfPresent(GHUser.self, forKey: .user)
        comments = try container.decodeIfPresent(Int.self, forKey: .comments) ?? 0
        labels = try container.decodeIfPresent([GHLabel].self, forKey: .labels) ?? []
        createdAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .createdAt) ?? "")
        updatedAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? "")
        htmlUrl = container.decodeURL(.htmlUrl)
        pullRequest = try container.decodeIfPresent(GHPullLink.self, forKey: .pullRequest)
    }
}

public struct GHComment: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var body: String
    public var user: GHUser?
    public var createdAt: Date?

    enum CodingKeys: String, CodingKey { case id, body, user, createdAt }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        user = try container.decodeIfPresent(GHUser.self, forKey: .user)
        createdAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .createdAt) ?? "")
    }
}

public struct GHBranchRef: Decodable, Sendable, Equatable {
    public var ref: String
    public var sha: String?
    public var label: String?

    enum CodingKeys: String, CodingKey { case ref, sha, label }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ref = try container.decodeIfPresent(String.self, forKey: .ref) ?? ""
        sha = try container.decodeIfPresent(String.self, forKey: .sha)
        label = try container.decodeIfPresent(String.self, forKey: .label)
    }
}

public struct GHPull: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var number: Int
    public var title: String
    public var body: String?
    public var state: String
    public var merged: Bool
    public var draft: Bool
    public var user: GHUser?
    public var createdAt: Date?
    public var htmlUrl: URL?
    public var base: GHBranchRef?
    public var head: GHBranchRef?
    public var commits: Int
    public var changedFiles: Int

    enum CodingKeys: String, CodingKey {
        case id, number, title, body, state, merged, draft, user
        case createdAt, htmlUrl, base, head, commits, changedFiles
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        number = try container.decode(Int.self, forKey: .number)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? number
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body)
        state = try container.decodeIfPresent(String.self, forKey: .state) ?? "open"
        merged = try container.decodeIfPresent(Bool.self, forKey: .merged) ?? false
        draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        user = try container.decodeIfPresent(GHUser.self, forKey: .user)
        createdAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .createdAt) ?? "")
        htmlUrl = container.decodeURL(.htmlUrl)
        base = try container.decodeIfPresent(GHBranchRef.self, forKey: .base)
        head = try container.decodeIfPresent(GHBranchRef.self, forKey: .head)
        commits = try container.decodeIfPresent(Int.self, forKey: .commits) ?? 0
        changedFiles = try container.decodeIfPresent(Int.self, forKey: .changedFiles) ?? 0
    }
}

public struct GHPullFile: Decodable, Sendable, Equatable, Identifiable {
    public var id: String { filename }
    public var filename: String
    public var status: String
    public var additions: Int
    public var deletions: Int
    public var patch: String?

    enum CodingKeys: String, CodingKey { case filename, status, additions, deletions, patch }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        filename = try container.decodeIfPresent(String.self, forKey: .filename) ?? ""
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? ""
        additions = try container.decodeIfPresent(Int.self, forKey: .additions) ?? 0
        deletions = try container.decodeIfPresent(Int.self, forKey: .deletions) ?? 0
        patch = try container.decodeIfPresent(String.self, forKey: .patch)
    }
}

public struct GHGitActor: Decodable, Sendable, Equatable {
    public var name: String?
    public var date: String?

    public var parsedDate: Date? { date.flatMap(GitHubDate.parse) }
}

public struct GHCommitInfo: Decodable, Sendable, Equatable {
    public var message: String
    public var author: GHGitActor?

    enum CodingKeys: String, CodingKey { case message, author }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        author = try container.decodeIfPresent(GHGitActor.self, forKey: .author)
    }
}

public struct GHCommitFile: Decodable, Sendable, Equatable, Identifiable {
    public var id: String { filename }
    public var filename: String
    public var status: String
    public var additions: Int
    public var deletions: Int

    enum CodingKeys: String, CodingKey { case filename, status, additions, deletions }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        filename = try container.decodeIfPresent(String.self, forKey: .filename) ?? ""
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? ""
        additions = try container.decodeIfPresent(Int.self, forKey: .additions) ?? 0
        deletions = try container.decodeIfPresent(Int.self, forKey: .deletions) ?? 0
    }
}

public struct GHCommit: Decodable, Sendable, Equatable, Identifiable {
    public var sha: String
    public var id: String { sha }
    public var htmlUrl: URL?
    public var commit: GHCommitInfo
    public var author: GHUser?
    public var files: [GHCommitFile]

    enum CodingKeys: String, CodingKey { case sha, htmlUrl, commit, author, files }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sha = try container.decode(String.self, forKey: .sha)
        htmlUrl = container.decodeURL(.htmlUrl)
        commit = try container.decode(GHCommitInfo.self, forKey: .commit)
        author = try container.decodeIfPresent(GHUser.self, forKey: .author)
        files = try container.decodeIfPresent([GHCommitFile].self, forKey: .files) ?? []
    }

    public var title: String { commit.message.split(whereSeparator: \.isNewline).first.map(String.init) ?? commit.message }
}

public struct GHShortCommit: Decodable, Sendable, Equatable {
    public var sha: String
}

public struct GHBranch: Decodable, Sendable, Equatable, Identifiable {
    public var name: String
    public var id: String { name }
    public var protected: Bool
    public var commit: GHShortCommit?

    enum CodingKeys: String, CodingKey { case name, protected, commit }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        protected = try container.decodeIfPresent(Bool.self, forKey: .protected) ?? false
        commit = try container.decodeIfPresent(GHShortCommit.self, forKey: .commit)
    }
}

public struct GHRefObject: Decodable, Sendable, Equatable {
    public var sha: String
    public var type: String?
}

public struct GHRef: Decodable, Sendable, Equatable {
    public var ref: String
    public var object: GHRefObject
}

public struct GHContent: Decodable, Sendable, Equatable, Identifiable {
    public var name: String
    public var path: String
    public var sha: String
    public var size: Int
    public var type: String
    public var encoding: String?
    public var content: String?
    public var downloadUrl: URL?
    public var htmlUrl: URL?
    public var id: String { path.isEmpty ? name : path }

    enum CodingKeys: String, CodingKey {
        case name, path, sha, size, type, encoding, content, downloadUrl, htmlUrl
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? name
        sha = try container.decodeIfPresent(String.self, forKey: .sha) ?? ""
        size = try container.decodeIfPresent(Int.self, forKey: .size) ?? 0
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "file"
        encoding = try container.decodeIfPresent(String.self, forKey: .encoding)
        content = try container.decodeIfPresent(String.self, forKey: .content)
        downloadUrl = container.decodeURL(.downloadUrl)
        htmlUrl = container.decodeURL(.htmlUrl)
    }

    public func textContent() -> String? {
        guard encoding != "none", let content else { return nil }
        return GitHubBase64.decodeUTF8(content)
    }

    public func decodedData() -> Data? {
        guard let content else { return nil }
        return GitHubBase64.decode(content)
    }
}

public enum ContentsPayload: Sendable, Equatable {
    case directory([GHContent])
    case file(GHContent)

    public static func decode(_ data: Data, decoder: JSONDecoder) throws -> ContentsPayload {
        if let list = try? decoder.decode([GHContent].self, from: data) {
            return .directory(list)
        }
        return .file(try decoder.decode(GHContent.self, from: data))
    }
}

public struct GHRate: Decodable, Sendable, Equatable {
    public var limit: Int
    public var remaining: Int
    public var reset: Date

    enum CodingKeys: String, CodingKey { case limit, remaining, reset }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        limit = try container.decodeIfPresent(Int.self, forKey: .limit) ?? 0
        remaining = try container.decodeIfPresent(Int.self, forKey: .remaining) ?? 0
        let unix = try container.decodeIfPresent(TimeInterval.self, forKey: .reset) ?? 0
        reset = Date(timeIntervalSince1970: unix)
    }
}

public struct GHRateLimit: Decodable, Sendable, Equatable {
    public var rate: GHRate
}

public struct GHErrorItem: Decodable, Sendable {
    public var message: String?
    public var field: String?
    public var code: String?
}

public struct GHErrorEnvelope: Decodable, Sendable {
    public var message: String?
    public var errors: [GHErrorItem]?

    public var best: String? {
        var parts: [String] = []
        if let message, !message.isEmpty { parts.append(message) }
        for item in errors ?? [] {
            if let message = item.message, !message.isEmpty {
                parts.append(message)
            } else if let field = item.field, let code = item.code {
                parts.append("\(field) \(code)")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
}

public struct GHUserSearch: Decodable, Sendable {
    public var totalCount: Int
    public var items: [GHUser]
    enum CodingKeys: String, CodingKey { case totalCount, items }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        items = try container.decodeIfPresent([GHUser].self, forKey: .items) ?? []
    }
}

public struct GHCodeItem: Decodable, Sendable, Equatable, Identifiable {
    public var name: String
    public var path: String
    public var sha: String
    public var htmlUrl: URL?
    public var repository: GHRepo
    public var id: String { repository.fullName + ":" + path }
    enum CodingKeys: String, CodingKey { case name, path, sha, htmlUrl, repository }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? name
        sha = try container.decodeIfPresent(String.self, forKey: .sha) ?? ""
        htmlUrl = container.decodeURL(.htmlUrl)
        repository = try container.decode(GHRepo.self, forKey: .repository)
    }
}

public struct GHCodeSearch: Decodable, Sendable {
    public var totalCount: Int
    public var items: [GHCodeItem]
    enum CodingKeys: String, CodingKey { case totalCount, items }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        items = try container.decodeIfPresent([GHCodeItem].self, forKey: .items) ?? []
    }
}

public struct GHTag: Decodable, Sendable, Equatable, Identifiable {
    public var name: String
    public var id: String { name }
    public var commit: GHShortCommit?
    enum CodingKeys: String, CodingKey { case name, commit }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        commit = try container.decodeIfPresent(GHShortCommit.self, forKey: .commit)
    }
}

public struct GHReleaseAsset: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var size: Int
    public var browserDownloadUrl: URL?
    enum CodingKeys: String, CodingKey { case id, name, size, browserDownloadUrl }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        size = try container.decodeIfPresent(Int.self, forKey: .size) ?? 0
        browserDownloadUrl = container.decodeURL(.browserDownloadUrl)
    }
}

public struct GHRelease: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String?
    public var tagName: String
    public var body: String?
    public var draft: Bool
    public var prerelease: Bool
    public var publishedAt: Date?
    public var htmlUrl: URL?
    public var assets: [GHReleaseAsset]
    enum CodingKeys: String, CodingKey { case id, name, tagName, body, draft, prerelease, publishedAt, htmlUrl, assets }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name)
        tagName = try container.decodeIfPresent(String.self, forKey: .tagName) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body)
        draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        publishedAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .publishedAt) ?? "")
        htmlUrl = container.decodeURL(.htmlUrl)
        assets = try container.decodeIfPresent([GHReleaseAsset].self, forKey: .assets) ?? []
    }
}

public struct GHWorkflowRun: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String?
    public var displayTitle: String?
    public var status: String?
    public var conclusion: String?
    public var headBranch: String?
    public var event: String?
    public var runNumber: Int
    public var htmlUrl: URL?
    public var createdAt: Date?
    enum CodingKeys: String, CodingKey {
        case id, name, displayTitle, status, conclusion, headBranch, event, runNumber, htmlUrl, createdAt
    }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name)
        displayTitle = try container.decodeIfPresent(String.self, forKey: .displayTitle)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        conclusion = try container.decodeIfPresent(String.self, forKey: .conclusion)
        headBranch = try container.decodeIfPresent(String.self, forKey: .headBranch)
        event = try container.decodeIfPresent(String.self, forKey: .event)
        runNumber = try container.decodeIfPresent(Int.self, forKey: .runNumber) ?? 0
        htmlUrl = container.decodeURL(.htmlUrl)
        createdAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .createdAt) ?? "")
    }
}

public struct GHWorkflowRuns: Decodable, Sendable {
    public var workflowRuns: [GHWorkflowRun]
    enum CodingKeys: String, CodingKey { case workflowRuns }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        workflowRuns = try container.decodeIfPresent([GHWorkflowRun].self, forKey: .workflowRuns) ?? []
    }
}

public struct GHWorkflowJob: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var status: String?
    public var conclusion: String?
    enum CodingKeys: String, CodingKey { case id, name, status, conclusion }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        status = try container.decodeIfPresent(String.self, forKey: .status)
        conclusion = try container.decodeIfPresent(String.self, forKey: .conclusion)
    }
}

public struct GHWorkflowJobs: Decodable, Sendable {
    public var jobs: [GHWorkflowJob]
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        jobs = try container.decodeIfPresent([GHWorkflowJob].self, forKey: .jobs) ?? []
    }
    enum CodingKeys: String, CodingKey { case jobs }
}

public struct GHNotificationSubject: Decodable, Sendable, Equatable {
    public var title: String
    public var type: String
    enum CodingKeys: String, CodingKey { case title, type }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? ""
    }
}

public struct GHNotification: Decodable, Sendable, Equatable, Identifiable {
    public var id: String
    public var unread: Bool
    public var reason: String
    public var updatedAt: Date?
    public var subject: GHNotificationSubject
    public var repository: GHRepo
    enum CodingKeys: String, CodingKey { case id, unread, reason, updatedAt, subject, repository }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        unread = try container.decodeIfPresent(Bool.self, forKey: .unread) ?? false
        reason = try container.decodeIfPresent(String.self, forKey: .reason) ?? ""
        updatedAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? "")
        subject = try container.decode(GHNotificationSubject.self, forKey: .subject)
        repository = try container.decode(GHRepo.self, forKey: .repository)
    }
}

public struct GHProject: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var body: String?
    public var state: String
    public var number: Int
    enum CodingKeys: String, CodingKey { case id, name, body, state, number }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body)
        state = try container.decodeIfPresent(String.self, forKey: .state) ?? ""
        number = try container.decodeIfPresent(Int.self, forKey: .number) ?? 0
    }
}

public struct GHReviewComment: Decodable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var body: String
    public var path: String
    public var line: Int?
    public var side: String?
    public var diffHunk: String?
    public var user: GHUser?
    public var createdAt: Date?
    enum CodingKeys: String, CodingKey { case id, body, path, line, side, diffHunk, user, createdAt }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? ""
        line = try container.decodeIfPresent(Int.self, forKey: .line)
        side = try container.decodeIfPresent(String.self, forKey: .side)
        diffHunk = try container.decodeIfPresent(String.self, forKey: .diffHunk)
        user = try container.decodeIfPresent(GHUser.self, forKey: .user)
        createdAt = GitHubDate.parse(try container.decodeIfPresent(String.self, forKey: .createdAt) ?? "")
    }
}

extension KeyedDecodingContainer {
    func decodeURL(_ key: Key) -> URL? {
        guard let value = try? decodeIfPresent(String.self, forKey: key), !value.isEmpty else { return nil }
        return URL(string: value)
    }
}
