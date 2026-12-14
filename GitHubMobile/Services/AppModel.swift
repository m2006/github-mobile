import Foundation
import SwiftUI
import UIKit
import LanCore

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let mirrors: MirrorSettings
    let routes: RouteCenter
    let client: GitHubClient
    private let tokenBox: TokenBox
    @Published private(set) var tokenSaved = false
    @Published var user: GHUser?
    @Published var banner: String?
    @Published var bannerGood = true
    @Published var drafts: [FileDraft] = []
    @Published var appearance: AppearanceMode {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "lan.appearance")
        }
    }
    private var bannerTask: Task<Void, Never>?

    init() {
        let mirrors = MirrorSettings()
        let box = TokenBox()
        let gate = RouteGate()
        let client = GitHubClient(mirrors: mirrors, tokenBox: box, routeGate: gate)
        self.mirrors = mirrors
        self.tokenBox = box
        self.client = client
        self.routes = RouteCenter(gate: gate, client: client)
        self.appearance = AppearanceMode(rawValue: UserDefaults.standard.string(forKey: "lan.appearance") ?? "") ?? .system
        if let saved = KeychainStore.load() {
            box.token = saved
            tokenSaved = true
        }
        if let data = UserDefaults.standard.data(forKey: Self.draftsKey),
           let saved = try? JSONDecoder().decode([FileDraft].self, from: data) {
            drafts = saved
        }
    }

    func signIn(_ raw: String) async throws {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.lowercased().hasPrefix("bearer ") {
            token = String(token.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard token.count >= 20 else {
            throw GitHubClientError.unauthorized("这不像个人访问令牌。")
        }
        let previous = tokenBox.token
        tokenBox.token = token
        do {
            let user = try await client.currentUser()
            try KeychainStore.save(token)
            self.user = user
            tokenSaved = true
        } catch {
            tokenBox.token = previous
            throw error
        }
    }

    static let tokenNeeded = "这个操作需要令牌。公开仓库的代码和 README 不用登录也能看。如果已经有令牌，可以在设置里粘贴。"

    func signOut() {
        KeychainStore.delete()
        tokenBox.token = nil
        tokenSaved = false
        user = nil
    }

    func requireToken() -> Bool {
        guard tokenSaved else {
            flash(Self.tokenNeeded, good: false)
            return false
        }
        return true
    }

    func stage(_ draft: FileDraft) {
        if let index = drafts.firstIndex(where: { $0.id == draft.id }) {
            drafts[index] = draft
        } else {
            drafts.append(draft)
        }
        saveDrafts()
    }

    func unstage(_ id: String) {
        drafts.removeAll { $0.id == id }
        saveDrafts()
    }

    private static let draftsKey = "lan.drafts.v1"

    private func saveDrafts() {
        if let data = try? JSONEncoder().encode(drafts) {
            UserDefaults.standard.set(data, forKey: Self.draftsKey)
        }
    }

    func refreshUser() async {
        guard tokenSaved else { return }
        if let user = try? await client.currentUser() {
            self.user = user
        }
    }

    func flash(_ text: String, good: Bool = true) {
        banner = text
        bannerGood = good
        bannerTask?.cancel()
        bannerTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            banner = nil
        }
    }
}

struct FileDraft: Identifiable, Equatable, Codable {
    var owner: String
    var repo: String
    var branch: String
    var path: String
    var text: String
    var id: String { "\(owner)/\(repo)@\(branch):\(path)" }
}

enum BranchMemory {
    static func branch(for fullName: String, fallback: String) -> String {
        UserDefaults.standard.string(forKey: key(fullName)) ?? fallback
    }

    static func save(_ branch: String, fullName: String) {
        UserDefaults.standard.set(branch, forKey: key(fullName))
    }

    private static func key(_ fullName: String) -> String { "lan.branch.\(fullName)" }
}

func lanMessage(_ error: Error) -> String {
    if let local = error as? LocalizedError, let text = local.errorDescription, !text.isEmpty {
        return text
    }
    return "出错了"
}

func lanRelative(_ date: Date?) -> String {
    guard let date else { return "" }
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.unitsStyle = .short
    return formatter.localizedString(for: date, relativeTo: Date())
}

func lanCount(_ value: Int) -> String {
    if value >= 10_000 {
        return String(format: "%.1f万", Double(value) / 10_000)
    }
    return "\(value)"
}

func copyText(_ text: String) {
    UIPasteboard.general.string = text
}
