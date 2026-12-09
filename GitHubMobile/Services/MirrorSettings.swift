import Foundation
import LanCore

@MainActor
final class MirrorSettings: ObservableObject {
    @Published private(set) var endpoints: [MirrorEndpoint]
    @Published private(set) var activePublicID: UUID?
    @Published private(set) var activeAuthID: UUID?
    @Published private(set) var apiCooldownUntil: Date?
    @Published private(set) var publicCooldownUntil: Date?
    @Published var preferOfficialFirst: Bool {
        didSet { save() }
    }
    @Published var timeoutSeconds: Double {
        didSet { save() }
    }
    @Published private(set) var lastAuthSuccess: Date?
    @Published private(set) var lastPublicSuccess: Date?
    @Published private(set) var lastAuthError: String?
    @Published private(set) var lastPublicError: String?
    @Published private(set) var rateRemaining: Int?
    @Published private(set) var rateLimit: Int?
    @Published private(set) var rateReset: Date?

    private let defaults: UserDefaults
    private let storageKey = "lan.mirrors.v1"
    private var ready = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loaded = Self.load(defaults: defaults, key: storageKey)
        endpoints = loaded.endpoints
        activePublicID = loaded.activePublicID
        activeAuthID = loaded.activeAuthID
        apiCooldownUntil = loaded.apiCooldownUntil
        publicCooldownUntil = loaded.publicCooldownUntil
        preferOfficialFirst = loaded.preferOfficialFirst
        timeoutSeconds = loaded.timeoutSeconds
        lastAuthSuccess = loaded.lastAuthSuccess
        lastPublicSuccess = loaded.lastPublicSuccess
        ready = true
    }

    func snapshot() -> RouteSnapshot {
        RouteSnapshot(
            endpoints: endpoints,
            activePublicID: activePublicID,
            activeAuthID: activeAuthID,
            apiCooldownUntil: apiCooldownUntil,
            publicCooldownUntil: publicCooldownUntil,
            preferOfficialFirst: preferOfficialFirst,
            timeoutSeconds: min(25, max(5, timeoutSeconds))
        )
    }

    func endpoint(id: UUID?) -> MirrorEndpoint? {
        guard let id else { return nil }
        return endpoints.first { $0.id == id }
    }

    var authEndpoint: MirrorEndpoint? { endpoint(id: activeAuthID) ?? endpoints.first { $0.trust == .official } }
    var publicEndpoint: MirrorEndpoint? { endpoint(id: activePublicID) ?? endpoints.first { $0.trust == .official } }

    func move(from offsets: IndexSet, to offset: Int) {
        var list = endpoints
        list.move(fromOffsets: offsets, toOffset: offset)
        endpoints = Router.restoringOfficial(list)
        save()
    }

    func delete(at offsets: IndexSet) {
        var list = endpoints
        for index in offsets.sorted(by: >) where list.indices.contains(index) && list[index].trust != .official {
            list.remove(at: index)
        }
        endpoints = Router.restoringOfficial(list)
        save()
    }

    func upsert(_ endpoint: MirrorEndpoint) {
        var list = endpoints
        if let index = list.firstIndex(where: { $0.id == endpoint.id }) {
            list[index] = endpoint
        } else {
            list.append(endpoint)
        }
        endpoints = Router.restoringOfficial(list)
        save()
    }

    func clearCooldowns() {
        apiCooldownUntil = nil
        publicCooldownUntil = nil
        save()
    }

    func recordSuccess(endpoint: MirrorEndpoint, authenticated: Bool) {
        let now = Date()
        if authenticated {
            activeAuthID = endpoint.id
            lastAuthSuccess = now
            lastAuthError = nil
            if endpoint.trust == .official { apiCooldownUntil = nil }
        } else {
            activePublicID = endpoint.id
            lastPublicSuccess = now
            lastPublicError = nil
            if endpoint.trust == .official { publicCooldownUntil = nil }
        }
        save()
    }

    func recordFailure(endpoint: MirrorEndpoint, authenticated: Bool, host: String, reason: String) {
        if endpoint.trust == .official {
            let until = Date().addingTimeInterval(90)
            if authenticated || host == "api.github.com" {
                apiCooldownUntil = until
            } else {
                publicCooldownUntil = until
            }
        }
        let text = "\(endpoint.name)：\(reason)"
        if authenticated {
            lastAuthError = text
        } else {
            lastPublicError = text
        }
        save()
    }

    func updateRate(remaining: Int, limit: Int, reset: Date?) {
        rateRemaining = remaining
        rateLimit = limit
        rateReset = reset
    }

    private func save() {
        guard ready else { return }
        let payload = Persisted(
            endpoints: endpoints,
            activePublicID: activePublicID,
            activeAuthID: activeAuthID,
            apiCooldownUntil: apiCooldownUntil,
            publicCooldownUntil: publicCooldownUntil,
            preferOfficialFirst: preferOfficialFirst,
            timeoutSeconds: min(25, max(5, timeoutSeconds)),
            lastAuthSuccess: lastAuthSuccess,
            lastPublicSuccess: lastPublicSuccess
        )
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: storageKey)
        }
    }

    private static func load(defaults: UserDefaults, key: String) -> Persisted {
        guard let data = defaults.data(forKey: key),
              var payload = try? JSONDecoder().decode(Persisted.self, from: data)
        else {
            return Persisted.fresh()
        }
        payload.endpoints = Router.restoringOfficial(payload.endpoints)
        payload.timeoutSeconds = min(25, max(5, payload.timeoutSeconds))
        return payload
    }
}

private struct Persisted: Codable {
    var endpoints: [MirrorEndpoint]
    var activePublicID: UUID?
    var activeAuthID: UUID?
    var apiCooldownUntil: Date?
    var publicCooldownUntil: Date?
    var preferOfficialFirst: Bool
    var timeoutSeconds: Double
    var lastAuthSuccess: Date?
    var lastPublicSuccess: Date?

    static func fresh() -> Persisted {
        Persisted(
            endpoints: DefaultMirrors.bundled(),
            activePublicID: nil,
            activeAuthID: nil,
            apiCooldownUntil: nil,
            publicCooldownUntil: nil,
            preferOfficialFirst: true,
            timeoutSeconds: 8,
            lastAuthSuccess: nil,
            lastPublicSuccess: nil
        )
    }
}
