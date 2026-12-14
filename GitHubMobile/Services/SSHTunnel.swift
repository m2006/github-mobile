import Citadel
import Crypto
import Foundation
import Network
import NIO
import NIOSSH

enum RouteMode: String, Codable, CaseIterable, Identifiable {
    case official
    case mirrors
    case ssh
    var id: String { rawValue }
    var title: String {
        switch self {
        case .official: return "官方直连"
        case .mirrors: return "国内镜像"
        case .ssh: return "我的 SSH"
        }
    }
    var detail: String {
        switch self {
        case .official: return "只连 GitHub 自己的服务器，令牌不经过镜像。"
        case .mirrors: return "公开内容按镜像顺序切换，令牌默认只发给官方。"
        case .ssh: return "请求先到你自己的服务器，再由它连接 GitHub。这不是系统 VPN。"
        }
    }
}

final class RouteGate: @unchecked Sendable {
    private let lock = NSLock()
    private var mode: RouteMode = .mirrors
    private var port: UInt16?

    func snapshot() -> (RouteMode, UInt16?) {
        lock.lock()
        defer { lock.unlock() }
        return (mode, port)
    }

    func update(mode: RouteMode, port: UInt16?) {
        lock.lock()
        self.mode = mode
        self.port = port
        lock.unlock()
    }
}

/// 保存 SSH 主机密钥指纹（首次信任 TOFU，之后必须一致）。
final class SSHHostKeyStore: @unchecked Sendable {
    static let shared = SSHHostKeyStore()

    enum VerifyResult {
        case matched
        case firstSeen
        case mismatch(String)
    }

    private let lock = NSLock()
    private let storageKey = "lan.ssh.hostKeys.v1"
    private var fingerprints: [String: String]
    private var mismatched: Set<String> = []

    private init() {
        let raw = UserDefaults.standard.dictionary(forKey: storageKey) ?? [:]
        fingerprints = raw.compactMapValues { $0 as? String }
    }

    private func key(host: String, port: Int) -> String {
        "\(host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()):\(port)"
    }

    func fingerprint(host: String, port: Int) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return fingerprints[key(host: host, port: port)]
    }

    func verify(host: String, port: Int, fingerprint: String) -> VerifyResult {
        let id = key(host: host, port: port)
        lock.lock()
        defer { lock.unlock() }
        if let known = fingerprints[id] {
            if known == fingerprint {
                mismatched.remove(id)
                return .matched
            }
            mismatched.insert(id)
            return .mismatch(known)
        }
        fingerprints[id] = fingerprint
        mismatched.remove(id)
        UserDefaults.standard.set(fingerprints, forKey: storageKey)
        return .firstSeen
    }

    func consumeMismatch(host: String, port: Int) -> Bool {
        let id = key(host: host, port: port)
        lock.lock()
        defer { lock.unlock() }
        return mismatched.remove(id) != nil
    }

    func forget(host: String, port: Int) {
        let id = key(host: host, port: port)
        lock.lock()
        defer { lock.unlock() }
        fingerprints.removeValue(forKey: id)
        mismatched.remove(id)
        UserDefaults.standard.set(fingerprints, forKey: storageKey)
    }

    static func fingerprint(of key: NIOSSHPublicKey) -> String {
        var buffer = ByteBufferAllocator().buffer(capacity: 0)
        key.write(to: &buffer)
        let data = Data(buffer.readableBytesView)
        let digest = SHA256.hash(data: data)
        let encoded = Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return "SHA256:\(encoded)"
    }
}

private struct SSHHostKeyMismatchError: Error {}

final class SSHHostKeyPinValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    let host: String
    let port: Int

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let fingerprint = SSHHostKeyStore.fingerprint(of: hostKey)
        switch SSHHostKeyStore.shared.verify(host: host, port: port, fingerprint: fingerprint) {
        case .matched, .firstSeen:
            validationCompletePromise.succeed(())
        case .mismatch:
            validationCompletePromise.fail(SSHHostKeyMismatchError())
        }
    }
}

@MainActor
final class RouteCenter: ObservableObject {
    @Published var mode: RouteMode {
        didSet {
            if mode != .ssh {
                suppressAutoConnect = false
            }
            persist()
            apply()
        }
    }
    @Published var host = ""
    @Published var portText = "22"
    @Published var username = ""
    @Published var password = ""
    @Published var privateKey = ""
    @Published var status = "未连接"
    @Published private(set) var socksPort: UInt16?
    @Published private(set) var isConnecting = false

    let gate: RouteGate
    private let client: GitHubClient
    private let tunnel = SSHTunnel()
    private let defaults = UserDefaults.standard
    /// 用户点过「断开」后，这一次前台期间不再自动连；冷启动会重新允许。
    private var suppressAutoConnect = false

    init(gate: RouteGate, client: GitHubClient) {
        self.gate = gate
        self.client = client
        mode = RouteMode(rawValue: UserDefaults.standard.string(forKey: "lan.route.mode") ?? "") ?? .mirrors
        host = UserDefaults.standard.string(forKey: "lan.ssh.host") ?? ""
        portText = UserDefaults.standard.string(forKey: "lan.ssh.port") ?? "22"
        username = UserDefaults.standard.string(forKey: "lan.ssh.user") ?? ""
        password = KeychainStore.load(account: "ssh-password") ?? ""
        privateKey = KeychainStore.load(account: "ssh-key") ?? ""
        apply()
    }

    private var normalizedHost: String {
        host.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedPort: Int {
        Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 22
    }

    var hostFingerprint: String? {
        SSHHostKeyStore.shared.fingerprint(host: normalizedHost, port: normalizedPort)
    }

    func forgetHostKey() {
        SSHHostKeyStore.shared.forget(host: normalizedHost, port: normalizedPort)
        status = "已清除保存的主机指纹，请重新连接"
    }

    var canAutoConnect: Bool {
        guard mode == .ssh else { return false }
        guard !suppressAutoConnect else { return false }
        guard socksPort == nil, !isConnecting else { return false }
        let hostOK = !normalizedHost.isEmpty
        let userOK = !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let secretOK = !password.isEmpty || !privateKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hostOK && userOK && secretOK
    }

    /// 启动或回到前台时调用：有保存的 SSH 时自动连，避免并发重复连接。
    func autoConnectIfNeeded() async {
        guard canAutoConnect else { return }
        status = "正在自动连接…"
        await connect(automatic: true)
    }

    func connect(automatic: Bool = false) async {
        guard !isConnecting else { return }
        if !automatic {
            suppressAutoConnect = false
        }
        isConnecting = true
        defer { isConnecting = false }
        let port = normalizedPort
        let host = normalizedHost
        if !automatic {
            status = "正在连接 \(host)…"
        } else if status != "正在自动连接…" {
            status = "正在自动连接…"
        }
        do {
            let local = try await tunnel.connect(
                host: host,
                port: port,
                username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password,
                privateKey: privateKey
            )
            socksPort = local
            try? KeychainStore.save(password, account: "ssh-password")
            try? KeychainStore.save(privateKey, account: "ssh-key")
            persist()
            status = automatic ? "已自动连上，本地 SOCKS \(local)" : "已连上，本地 SOCKS \(local)"
            apply()
        } catch {
            socksPort = nil
            if SSHHostKeyStore.shared.consumeMismatch(host: host, port: port) {
                status = "主机指纹与上次不一致，已拒绝连接。如果你确认服务器更换了密钥，可先清除保存的指纹再重试。"
            } else {
                status = automatic
                    ? "自动连接失败：\(error.localizedDescription)"
                    : "连接失败：\(error.localizedDescription)"
            }
            apply()
        }
    }

    func disconnect() {
        suppressAutoConnect = true
        tunnel.stop()
        socksPort = nil
        status = "已断开"
        apply()
    }

    private func persist() {
        defaults.set(mode.rawValue, forKey: "lan.route.mode")
        defaults.set(host, forKey: "lan.ssh.host")
        defaults.set(portText, forKey: "lan.ssh.port")
        defaults.set(username, forKey: "lan.ssh.user")
    }

    private func apply() {
        gate.update(mode: mode, port: mode == .ssh ? socksPort : nil)
        client.rebuildSession()
    }
}

final class SSHTunnel: @unchecked Sendable {
    private let lock = NSLock()
    private var client: SSHClient?
    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]

    func connect(host: String, port: Int, username: String, password: String, privateKey: String) async throws -> UInt16 {
        stop()
        guard !host.isEmpty, !username.isEmpty else {
            throw SSHTunnelError.message("填写服务器地址和用户名。")
        }
        let auth = try SSHCredentials.method(username: username, password: password, privateKey: privateKey)
        let settings = SSHClientSettings(
            host: host,
            port: port,
            authenticationMethod: { auth },
            hostKeyValidator: SSHHostKeyValidator.custom(SSHHostKeyPinValidator(host: host, port: port))
        )
        let ssh = try await SSHClient.connect(to: settings)
        let local: UInt16
        do {
            local = try await startListener(ssh: ssh)
        } catch {
            try? await ssh.close()
            throw error
        }
        lock.lock()
        client = ssh
        lock.unlock()
        return local
    }

    func stop() {
        lock.lock()
        listener?.cancel()
        listener = nil
        let open = connections.values
        connections.removeAll()
        let ssh = client
        client = nil
        lock.unlock()
        open.forEach { $0.cancel() }
        Task { try? await ssh?.close() }
    }

    private func startListener(ssh: SSHClient) async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        let queue = DispatchQueue(label: "app.lan.githubmobile.socks", qos: .userInitiated)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: queue)
            self?.accept(connection, ssh: ssh)
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            listener.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    guard let raw = listener.port?.rawValue else {
                        resumed = true
                        continuation.resume(throwing: SSHTunnelError.message("本地端口没有打开。"))
                        return
                    }
                    resumed = true
                    continuation.resume(returning: raw)
                case .failed(let error):
                    resumed = true
                    continuation.resume(throwing: error)
                case .cancelled:
                    resumed = true
                    continuation.resume(throwing: SSHTunnelError.message("本地代理已取消。"))
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        lock.lock()
        self.listener = listener
        lock.unlock()
        return port
    }

    private func accept(_ connection: NWConnection, ssh: SSHClient) {
        let id = UUID()
        lock.lock()
        connections[id] = connection
        lock.unlock()
        Task {
            do {
                let target = try await SOCKS5.handshake(connection)
                try await openTunnel(target: target, connection: connection, ssh: ssh)
            } catch {
                connection.cancel()
            }
            lock.lock()
            connections[id] = nil
            lock.unlock()
        }
    }

    private func openTunnel(target: (String, Int), connection: NWConnection, ssh: SSHClient) async throws {
        let pipe = TunnelBridge(connection: connection)
        let origin = try SocketAddress(ipAddress: "127.0.0.1", port: 0)
        let channel = try await ssh.createDirectTCPIPChannel(
            using: .init(targetHost: target.0, targetPort: target.1, originatorAddress: origin)
        ) { channel in
            channel.pipeline.addHandler(pipe)
        }
        pipe.startReading(channel: channel)
    }
}

private final class TunnelBridge: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    private let connection: NWConnection
    private var channel: Channel?

    init(connection: NWConnection) {
        self.connection = connection
    }

    func startReading(channel: Channel) {
        self.channel = channel
        receive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer = unwrapInboundIn(data)
        guard let bytes = buffer.readBytes(length: buffer.readableBytes) else { return }
        connection.send(content: Data(bytes), completion: .contentProcessed { _ in })
    }

    func channelInactive(context: ChannelHandlerContext) {
        connection.cancel()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, let channel = self.channel else { return }
            if let data, !data.isEmpty {
                var buffer = channel.allocator.buffer(capacity: data.count)
                buffer.writeBytes(data)
                channel.writeAndFlush(buffer, promise: nil)
            }
            if isComplete || error != nil {
                channel.close(promise: nil)
                return
            }
            self.receive()
        }
    }
}

private enum SOCKS5 {
    static func handshake(_ connection: NWConnection) async throws -> (String, Int) {
        let hello = try await read(connection, 2)
        guard hello[0] == 5 else { throw SSHTunnelError.message("不是 SOCKS5。") }
        let methods = Int(hello[1])
        if methods > 0 { _ = try await read(connection, methods) }
        try await send(connection, Data([5, 0]))
        let head = try await read(connection, 4)
        guard head[0] == 5, head[1] == 1 else { throw SSHTunnelError.message("只支持 CONNECT。") }
        let host: String
        switch head[3] {
        case 1:
            host = try await read(connection, 4).map(String.init).joined(separator: ".")
        case 3:
            let length = Int(try await read(connection, 1)[0])
            host = String(decoding: try await read(connection, length), as: UTF8.self)
        case 4:
            let raw = try await read(connection, 16)
            var parts: [String] = []
            var index = raw.startIndex
            while index < raw.endIndex {
                let next = raw.index(index, offsetBy: 2)
                let value = (UInt16(raw[index]) << 8) | UInt16(raw[raw.index(after: index)])
                parts.append(String(format: "%x", value))
                index = next
            }
            host = parts.joined(separator: ":")
        default:
            throw SSHTunnelError.message("不认识的地址类型。")
        }
        let portBytes = try await read(connection, 2)
        let port = Int(portBytes[0]) << 8 | Int(portBytes[1])
        try await send(connection, Data([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]))
        return (host, port)
    }

    private static func read(_ connection: NWConnection, _ count: Int) async throws -> Data {
        var collected = Data()
        while collected.count < count {
            let chunk: Data = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: count - collected.count) { data, _, isComplete, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else if isComplete {
                        continuation.resume(throwing: SSHTunnelError.message("连接中断。"))
                    } else {
                        continuation.resume(returning: Data())
                    }
                }
            }
            if chunk.isEmpty { throw SSHTunnelError.message("连接中断。") }
            collected.append(chunk)
        }
        return collected
    }

    private static func send(_ connection: NWConnection, _ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }
}

private enum SSHCredentials {
    static func method(username: String, password: String, privateKey: String) throws -> SSHAuthenticationMethod {
        let key = privateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            if let ed = try? OpenSSHPrivateKey.ed25519(key) {
                return .ed25519(username: username, privateKey: ed)
            }
            if let rsa = try? Insecure.RSA.PrivateKey(sshRsa: key) {
                return .rsa(username: username, privateKey: rsa)
            }
            throw SSHTunnelError.message("私钥需要是未加密的 OpenSSH Ed25519 或 RSA。加密私钥请改用密码。")
        }
        guard !password.isEmpty else { throw SSHTunnelError.message("填写密码或私钥。") }
        return .passwordBased(username: username, password: password)
    }
}

private enum OpenSSHPrivateKey {
    static func ed25519(_ pem: String) throws -> Curve25519.Signing.PrivateKey {
        let body = pem
            .split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("-----") }
            .joined()
        guard let data = Data(base64Encoded: body) else { throw SSHTunnelError.message("私钥无法解析。") }
        var bytes = [UInt8](data)
        let magic = Array("openssh-key-v1".utf8) + [0]
        guard bytes.starts(with: magic) else { throw SSHTunnelError.message("不是 OpenSSH 私钥。") }
        bytes.removeFirst(magic.count)
        let cipher = try takeString(&bytes)
        let kdf = try takeString(&bytes)
        _ = try takeString(&bytes)
        guard cipher == Array("none".utf8), kdf == Array("none".utf8) else { throw SSHTunnelError.message("私钥有口令，当前只接受未加密私钥。") }
        guard takeU32(&bytes) == 1 else { throw SSHTunnelError.message("私钥格式不对。") }
        _ = try takeString(&bytes)
        var secret = [UInt8](try takeString(&bytes))
        _ = takeU32(&secret)
        _ = takeU32(&secret)
        let kind = try takeString(&secret)
        guard kind == Array("ssh-ed25519".utf8) else { throw SSHTunnelError.message("不是 Ed25519。") }
        _ = try takeString(&secret)
        let priv = try takeString(&secret)
        guard priv.count >= 32 else { throw SSHTunnelError.message("Ed25519 私钥太短。") }
        return try Curve25519.Signing.PrivateKey(rawRepresentation: priv.prefix(32))
    }

    private static func takeU32(_ bytes: inout [UInt8]) -> UInt32 {
        guard bytes.count >= 4 else { return 0 }
        let value = bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        bytes.removeFirst(4)
        return value
    }

    private static func takeString(_ bytes: inout [UInt8]) throws -> [UInt8] {
        let length = Int(takeU32(&bytes))
        guard bytes.count >= length else { throw SSHTunnelError.message("私钥被截断。") }
        let slice = Array(bytes.prefix(length))
        bytes.removeFirst(length)
        return slice
    }
}

struct SSHTunnelError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
    static func message(_ text: String) -> SSHTunnelError { SSHTunnelError(message: text) }
}
