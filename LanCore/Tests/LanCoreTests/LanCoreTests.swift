import XCTest
@testable import LanCore

final class MirrorRouteTests: XCTestCase {
    func testDefaultsDoNotSendTokensToMirrors() {
        let mirrors = DefaultMirrors.bundled()
        XCTAssertEqual(mirrors.first?.trust, .official)
        XCTAssertGreaterThanOrEqual(mirrors.count, 4)
        for mirror in mirrors where mirror.trust == .thirdParty {
            XCTAssertFalse(mirror.allowAuthorization, mirror.name)
            XCTAssertFalse(TokenPolicy.shouldAttachAuthorization(endpoint: mirror, authenticated: true))
        }
        XCTAssertTrue(TokenPolicy.shouldAttachAuthorization(endpoint: mirrors[0], authenticated: true))
        XCTAssertFalse(TokenPolicy.shouldAttachAuthorization(endpoint: mirrors[0], authenticated: false))
    }

    func testPrefixNormalizationRejectsSecretsAndOfficialHosts() {
        XCTAssertEqual(PrefixRule.normalize("https://ghfast.top/"), "https://ghfast.top")
        XCTAssertEqual(PrefixRule.normalize("ghfast.top"), "https://ghfast.top")
        XCTAssertNil(PrefixRule.normalize("http://ghfast.top"))
        XCTAssertNil(PrefixRule.normalize("https://user:ghp_secret@ghfast.top"))
        XCTAssertNil(PrefixRule.normalize("https://api.github.com"))
        XCTAssertNil(PrefixRule.normalize("https://ghfast.top/path?token=ghp_secret"))
    }

    func testRoutedURLJoinsPrefixAndNeverCarriesUserinfo() {
        let mirror = DefaultMirrors.bundled()[1]
        let official = URL(string: "https://raw.githubusercontent.com/github/gitignore/main/Swift.gitignore")!
        let routed = Router.routedURL(endpoint: mirror, officialURL: official)
        XCTAssertEqual(
            routed?.absoluteString,
            "https://gh-proxy.com/https://raw.githubusercontent.com/github/gitignore/main/Swift.gitignore"
        )
        XCTAssertNil(routed?.user)
        XCTAssertFalse(routed?.absoluteString.contains("ghp_") ?? true)

        let poisoned = URL(string: "https://user:ghp_secret@api.github.com/user")!
        XCTAssertNil(Router.routedURL(endpoint: DefaultMirrors.official(), officialURL: poisoned))
        XCTAssertEqual(
            Router.routedURL(endpoint: DefaultMirrors.official(), officialURL: URL(string: "https://api.github.com/user")!)?.absoluteString,
            "https://api.github.com/user"
        )
    }

    func testAuthenticatedCandidatesSkipMirrorsUntilOptIn() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var mirrors = DefaultMirrors.bundled()
        let snapshot = RouteSnapshot(endpoints: mirrors, preferOfficialFirst: true)
        let auth = Router.candidates(snapshot: snapshot, authenticated: true, now: now)
        XCTAssertEqual(auth.map(\.trust), [.official])

        mirrors[1].allowAuthorization = true
        let opted = RouteSnapshot(endpoints: mirrors, preferOfficialFirst: true)
        let both = Router.candidates(snapshot: opted, authenticated: true, now: now)
        XCTAssertEqual(both.map(\.id), [DefaultMirrors.officialID, DefaultMirrors.ghProxyID])

        let cooling = RouteSnapshot(
            endpoints: mirrors,
            apiCooldownUntil: now.addingTimeInterval(60),
            preferOfficialFirst: true
        )
        let cooled = Router.candidates(snapshot: cooling, authenticated: true, now: now)
        XCTAssertEqual(cooled.map(\.id), [DefaultMirrors.ghProxyID, DefaultMirrors.officialID])

        let rawCooling = RouteSnapshot(
            endpoints: DefaultMirrors.bundled(),
            publicCooldownUntil: now.addingTimeInterval(60),
            preferOfficialFirst: true
        )
        let authWhileRawIsDown = Router.candidates(snapshot: rawCooling, authenticated: true, now: now)
        XCTAssertEqual(authWhileRawIsDown.map(\.trust), [.official])
    }

    func testPublicCandidatesPreferOfficialThenRememberedMirror() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let mirrors = DefaultMirrors.bundled()
        let cooling = RouteSnapshot(
            endpoints: mirrors,
            activePublicID: DefaultMirrors.ghFastID,
            publicCooldownUntil: now.addingTimeInterval(30),
            preferOfficialFirst: true
        )
        let order = Router.candidates(snapshot: cooling, authenticated: false, now: now)
        XCTAssertEqual(order.first?.id, DefaultMirrors.ghFastID)
        XCTAssertEqual(order.last?.id, DefaultMirrors.officialID)
        XCTAssertFalse(order.dropFirst().dropLast().contains { $0.trust == .official })
    }

    func testTamperedOfficialPrefixIsCleared() {
        var official = DefaultMirrors.official()
        official.prefix = "https://evil.example"
        official.allowAuthorization = false
        let restored = Router.restoringOfficial([official])
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored[0].prefix, "")
        XCTAssertTrue(restored[0].allowAuthorization)
        let missing = Router.restoringOfficial([])
        XCTAssertEqual(missing.first?.trust, .official)
    }

    func testRedirectDropsTokenWhenLeavingTheIntendedHost() {
        let api = URL(string: "https://api.github.com/user")!
        let raw = URL(string: "https://raw.githubusercontent.com/a/b")!
        let proxy = URL(string: "https://ghfast.top/https://api.github.com/user")!
        let evil = URL(string: "https://evil.example/collect")!
        XCTAssertTrue(TokenPolicy.redirectKeepsAuthorization(from: api, to: api, intended: true))
        XCTAssertTrue(TokenPolicy.redirectKeepsAuthorization(from: api, to: raw, intended: true))
        XCTAssertFalse(TokenPolicy.redirectKeepsAuthorization(from: api, to: evil, intended: true))
        XCTAssertTrue(TokenPolicy.redirectKeepsAuthorization(from: proxy, to: proxy, intended: true))
        XCTAssertFalse(TokenPolicy.redirectKeepsAuthorization(from: proxy, to: api, intended: true))
        XCTAssertFalse(TokenPolicy.redirectKeepsAuthorization(from: api, to: api, intended: false))
        XCTAssertFalse(TokenPolicy.redirectKeepsAuthorization(from: URL(string: "http://api.github.com")!, to: api, intended: true))
    }

    func testFailoverDoesNotHideGitHubErrors() {
        let html = Data("<!DOCTYPE html><html>nope</html>".utf8)
        let github = Data("{\"message\":\"Not Found\"}".utf8)
        let zen = Data("Speak like a human.".utf8)
        XCTAssertTrue(Failover.shouldTryNext(trust: .thirdParty, status: 200, body: html))
        XCTAssertTrue(Failover.shouldTryNext(trust: .official, status: 200, body: html))
        XCTAssertFalse(Failover.shouldTryNext(trust: .thirdParty, status: 200, body: zen))
        XCTAssertFalse(Failover.shouldTryNext(trust: .official, status: 404, body: github))
        XCTAssertFalse(Failover.shouldTryNext(trust: .thirdParty, status: 401, body: github))
        XCTAssertTrue(Failover.shouldTryNext(trust: .thirdParty, status: 401, body: html))
        XCTAssertTrue(Failover.shouldTryNext(trust: .official, status: 502, body: Data()))
        XCTAssertFalse(Failover.shouldTryNext(trust: .official, status: 429, body: github))
        XCTAssertTrue(Failover.shouldTryNext(trust: .thirdParty, status: 429, body: Data("slow".utf8)))
    }
}

final class CodecTests: XCTestCase {
    func testRepoAndContentDecoding() throws {
        let json = """
        {"id":1,"name":"hello","full_name":"octo/hello","private":true,"fork":false,
         "owner":{"login":"octo","id":2,"avatar_url":"https://avatars.githubusercontent.com/u/2"},
         "description":null,"html_url":"https://github.com/octo/hello",
         "clone_url":"https://github.com/octo/hello.git","default_branch":"main",
         "stargazers_count":3,"forks_count":1,"open_issues_count":0,"language":"Swift",
         "updated_at":"2020-01-02T03:04:05Z"}
        """.data(using: .utf8)!
        let repo = try GitHubDecoder.make().decode(GHRepo.self, from: json)
        XCTAssertEqual(repo.fullName, "octo/hello")
        XCTAssertTrue(repo.isPrivate)
        XCTAssertEqual(repo.stargazersCount, 3)
        XCTAssertEqual(repo.language, "Swift")
        XCTAssertNotNil(repo.updatedAt)
        XCTAssertEqual(repo.owner.login, "octo")

        let file = """
        {"name":"README.md","path":"README.md","sha":"abc","size":11,"type":"file",
         "encoding":"base64","content":"aGVsbG8gd29ybGQ=\\n"}
        """.data(using: .utf8)!
        let content = try GitHubDecoder.make().decode(GHContent.self, from: file)
        XCTAssertEqual(content.textContent(), "hello world")

        let issue = """
        {"id":9,"number":4,"title":"Bug","state":"open","body":"hi",
         "user":{"login":"octo","id":2},"comments":1,
         "pull_request":{"url":"https://api.github.com/repos/octo/hello/pulls/4"},
         "labels":[{"name":"bug","color":"d73a4a"}],
         "created_at":"2020-01-02T03:04:05Z"}
        """.data(using: .utf8)!
        let decodedIssue = try GitHubDecoder.make().decode(GHIssue.self, from: issue)
        XCTAssertTrue(decodedIssue.isPullRequest)
        XCTAssertEqual(decodedIssue.labels.first?.name, "bug")
    }

    func testLinkHeaderAndBase64RoundTrip() {
        let header = #"<https://api.github.com/user/repos?page=2>; rel="next", <https://api.github.com/user/repos?page=5>; rel="last""#
        XCTAssertEqual(LinkHeader.nextPage(from: header), 2)
        XCTAssertNil(LinkHeader.nextPage(from: nil))
        let text = "澜\nGitHub"
        XCTAssertEqual(GitHubBase64.decodeUTF8(GitHubBase64.encode(text)), text)
        XCTAssertEqual(GitHubDate.parse("2020-01-02T03:04:05Z")?.timeIntervalSince1970, 1_577_934_245)
    }

    func testReleaseAndRunDecoding() throws {
        let release = """
        {"id":3,"tag_name":"v1.1.0","name":"澜","draft":false,"prerelease":false,
         "published_at":"2020-01-02T03:04:05Z","assets":[{"id":9,"name":"app.ipa","size":10,
         "browser_download_url":"https://github.com/octo/hello/releases/download/v1.1.0/app.ipa"}]}
        """.data(using: .utf8)!
        let decoded = try GitHubDecoder.make().decode(GHRelease.self, from: release)
        XCTAssertEqual(decoded.tagName, "v1.1.0")
        XCTAssertEqual(decoded.assets.first?.name, "app.ipa")

        let runs = """
        {"workflow_runs":[{"id":4,"name":"IPA","display_title":"build","status":"completed",
         "conclusion":"success","head_branch":"main","run_number":3}]}
        """.data(using: .utf8)!
        let list = try GitHubDecoder.make().decode(GHWorkflowRuns.self, from: runs)
        XCTAssertEqual(list.workflowRuns.first?.conclusion, "success")
    }
}

final class SyntaxHighlightTests: XCTestCase {
    func testSwiftKeywordsStringsAndRoundTrip() {
        let line = "func load() { let s = \"澜\" }"
        let result = SyntaxHighlighter.highlight(line: line, language: "swift", state: .init())
        XCTAssertEqual(result.text, line)
        XCTAssertTrue(result.tokens.contains { $0.text == "func" && $0.kind == .keyword })
        XCTAssertTrue(result.tokens.contains { $0.kind == .string && $0.text.contains("澜") })
    }

    func testBlockCommentCarriesState() {
        var state = SyntaxHighlighter.State()
        let first = SyntaxHighlighter.highlight(line: "before /* hello", language: "swift", state: state)
        state = first.state
        XCTAssertTrue(state.blockComment)
        XCTAssertEqual(first.text, "before /* hello")
        let middle = SyntaxHighlighter.highlight(line: "still", language: "swift", state: state)
        state = middle.state
        XCTAssertEqual(middle.tokens.first?.kind, .comment)
        let last = SyntaxHighlighter.highlight(line: "end */ let x = 1", language: "swift", state: state)
        XCTAssertFalse(last.state.blockComment)
        XCTAssertEqual(last.text, "end */ let x = 1")
        XCTAssertTrue(last.tokens.contains { $0.text == "let" && $0.kind == .keyword })
    }

    func testPythonCommentAndLanguageDetection() {
        let line = "x = 1 # 注释"
        let result = SyntaxHighlighter.highlight(line: line, language: "python", state: .init())
        XCTAssertEqual(result.text, line)
        XCTAssertTrue(result.tokens.contains { $0.kind == .number && $0.text == "1" })
        XCTAssertTrue(result.tokens.contains { $0.kind == .comment && $0.text.contains("注释") })
        XCTAssertEqual(SyntaxHighlighter.language(forFile: "Sources/App.swift"), "swift")
        XCTAssertEqual(SyntaxHighlighter.language(forFile: "README"), "plain")
    }
}


final class MarkdownBlockTests: XCTestCase {
    func testParsesHeadingsParagraphsQuotesAndDivider() {
        let blocks = MarkdownBlocks.parse("""
        # 标题

        一段说明
        换行继续

        > 引用内容

        ---
        """)
        XCTAssertEqual(blocks, [
            .heading(level: 1, text: "标题"),
            .paragraph("一段说明\n换行继续"),
            .quote("引用内容"),
            .divider
        ])
    }

    func testParsesListsAndTaskItems() {
        let blocks = MarkdownBlocks.parse("""
        - 苹果
        - 香蕉

        1. 第一
        2. 第二

        - [x] 已完成
        - [ ] 未完成
        """)
        XCTAssertEqual(blocks, [
            .bulletList(["苹果", "香蕉"]),
            .orderedList(["第一", "第二"]),
            .taskList([
                MarkdownTaskItem(checked: true, text: "已完成"),
                MarkdownTaskItem(checked: false, text: "未完成")
            ])
        ])
    }

    func testParsesFencedCodeBlockAndKeepsLanguage() {
        let blocks = MarkdownBlocks.parse("""
        示例：

        ```swift
        let x = 1
        print(x)
        ```

        完成
        """)
        XCTAssertEqual(blocks, [
            .paragraph("示例："),
            .codeBlock(language: "swift", code: "let x = 1\nprint(x)"),
            .paragraph("完成")
        ])
    }
}
