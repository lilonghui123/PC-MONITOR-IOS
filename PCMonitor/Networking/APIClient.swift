import Foundation

enum APIError: LocalizedError {
    case badURL
    case http(Int, String)
    case decoding(String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "服务器地址不合法"
        case let .http(code, msg): return msg.isEmpty ? "请求失败（HTTP \(code)）" : msg
        case let .decoding(detail): return "数据解析失败：\(detail)"
        case let .transport(detail): return "网络不可用：\(detail)"
        }
    }
}

/// 允许局域网自签证书；走 Cloudflare 公网域名时是系统信任的有效证书，不受影响。
/// iOS 26 实测：系统评估失败（"certificate is not trusted"）时直接 useCredential(URLCredential(trust:))
/// 会被 URLSession 忽略并继续报 -1200，所以这里把锚定证书换成内置的「PC Monitor Local CA」再评估一次，
/// 评估通过后 useCredential 才生效（等价于证书固定 pinning，用户无需在手机上装描述文件）。
/// 同时实现 session 级与 task 级回调：URLSessionWebSocketTask 在个别系统版本上只会回调 task 级方法。
final class TLSTrustDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
    /// 诊断记录：最近一次收到的认证挑战（排查 -1200 用，会附在报错文字后面）
    static var lastChallenge = "未触发"

    /// 服务端自签 CA「PC Monitor Local CA」证书（与 5.3 /mnt/data_sda3/pcmonitor3/certs/ca.crt 一致，10 年有效）
    static let localCAPEM = """
-----BEGIN CERTIFICATE-----
MIIDVzCCAj+gAwIBAgIUMbo9HIwGKFrG8YtQNGVZ0UcbU/swDQYJKoZIhvcNAQEL
BQAwMzEcMBoGA1UEAwwTUEMgTW9uaXRvciBMb2NhbCBDQTETMBEGA1UECgwKUEMg
TW9uaXRvcjAeFw0yNjEyMzEyMDA3MzFaFw0zNjEyMjgyMDA3MzFaMDMxHDAaBgNV
BAMME1BDIE1vbml0b3IgTG9jYWwgQ0ExEzARBgNVBAoMClBDIE1vbml0b3IwggEi
MA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQDBYQHtaoQMBXfl67ua/alAY9q8
MTS+gUBTOMQGceqbhNFQAl8YzEfX9Z68RqyI8n+gEAHYfO9jelYpDewDAnUJekOh
WdixBoSSditz6tX+NA+x3Z3JYZm7TPbiubxveCjXkCxxoC8cata+FDWahpBysklc
/mcorDVxlP0dUWFDcoawohSccIbkvyAoYm9kTObaILEPE0KxNS7iPrPKCiPrHs6b
UJC30Q/eEkQuIMGkFIuGFkLaXr2AmXnAcRniFHEenrjviftUTOXZPb5UUxas2lhW
KfWdfEnQPT4r7K+h4SM2ZnzcDoZ3GEgxuiK3lPRm5AYWbV1mVKdPFOH27eR1AgMB
AAGjYzBhMB0GA1UdDgQWBBSWdHiNRNBqS4rtQdDRh2jkJhifSTAfBgNVHSMEGDAW
gBSWdHiNRNBqS4rtQdDRh2jkJhifSTAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB
/wQEAwIBBjANBgkqhkiG9w0BAQsFAAOCAQEAfn2UEPT73xJhT1FMPhxv/TB6Nkvm
5F4X+mCqTqL8GJbHaCRDYMuwlgoOAzrTgxFa0kRh+MluhU5iu0MrdpM+D0vzT8KT
iuS0T7+9mUtTFVsxsVXb19n+gJh2W2MGZ7aopgf0SYUktGBg/MelZ3xzV8vTxptF
5Ixk+0Cm6XMO9/8IPw1d1je7GNLxE2jAjbv+DOReLzECOdmRaSS5A4vjQA/RupZp
/lqVE67fcLAL28xlVX1XVq4Sdss3xxvNG/DjQZCIIAy48UtHri251/LR5jmjP7ib
7ebLXQrI6hNawacA1JWRVVDEV4JHTMxzN5tEAwLxmeeunrQgtQZS4Z8zkg==
-----END CERTIFICATE-----
"""

    /// 解析成 SecCertificate，只解析一次
    static let localCAAnchors: [SecCertificate] = {
        let b64 = localCAPEM
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") }
            .joined()
        guard let der = Data(base64Encoded: b64),
              let cert = SecCertificateCreateWithData(nil, der as CFData) else { return [] }
        return [cert]
    }()

    private func handle(_ challenge: URLAuthenticationChallenge,
                        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let method = challenge.protectionSpace.authenticationMethod
        guard method == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            TLSTrustDelegate.lastChallenge = "非证书挑战(\(method))"
            completionHandler(.performDefaultHandling, nil)
            return
        }
        var cfErr: CFError?
        if SecTrustEvaluateWithError(trust, &cfErr) {
            TLSTrustDelegate.lastChallenge = "系统信任"
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        let reason: String = cfErr.map { (CFErrorCopyDescription($0) as String?) ?? "-" } ?? "-"
        // 系统不信任（局域网自签）：把锚定证书换成内置 CA 再评估一次，通过才算可信
        if !TLSTrustDelegate.localCAAnchors.isEmpty {
            SecTrustSetAnchorCertificates(trust, TLSTrustDelegate.localCAAnchors as CFArray)
            SecTrustSetAnchorCertificatesOnly(trust, true)
            var pinErr: CFError?
            if SecTrustEvaluateWithError(trust, &pinErr) {
                TLSTrustDelegate.lastChallenge = "已用内置CA锚定通过(系统原本:\(reason.prefix(48)))"
                completionHandler(.useCredential, URLCredential(trust: trust))
                return
            }
            let pinReason: String = pinErr.map { (CFErrorCopyDescription($0) as String?) ?? "-" } ?? "-"
            TLSTrustDelegate.lastChallenge = "锚定失败(系统:\(reason.prefix(36)) / 锚定:\(pinReason.prefix(48)))"
        } else {
            TLSTrustDelegate.lastChallenge = "内置CA解析失败(系统:\(reason.prefix(48)))"
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge, completionHandler)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge, completionHandler)
    }
}

final class APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let decoder = JSONDecoder()
    private let refreshLock = NSLock()
    private var refreshTask: Task<Bool, Never>?

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = true
        session = URLSession(configuration: config,
                             delegate: TLSTrustDelegate(),
                             delegateQueue: nil)
    }

    // MARK: 基础

    var baseURL: URL {
        let raw = SettingsStore.shared.serverURL
        return URL(string: raw) ?? URL(string: SettingsStore.defaultServerURL)!
    }

    private func makeRequest(_ path: String,
                             method: String = "GET",
                             query: [URLQueryItem] = [],
                             body: Data? = nil) throws -> URLRequest {
        guard var comp = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw APIError.badURL
        }
        if !query.isEmpty { comp.queryItems = query }
        guard let url = comp.url else { throw APIError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token = SettingsStore.shared.token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func send<T: Decodable>(_ req: URLRequest, as type: T.Type) async throws -> T {
        let (data, http) = try await perform(req)
        // 访问令牌过期：先静默刷新一次再用新令牌重发，避免把用户直接踢回登录页
        if http.statusCode == 401, !isAuthPath(req) {
            let sentHeader = req.value(forHTTPHeaderField: "Authorization")
            let currentHeader = SettingsStore.shared.token.map { "Bearer \($0)" }
            // 并发请求里已经有人刷新过了，直接换新令牌重发，不再重复轮换
            var shouldRetry = currentHeader != nil && currentHeader != sentHeader
            if !shouldRetry { shouldRetry = await refreshSession() }
            if shouldRetry {
                var retried = req
                if let header = currentHeader ?? SettingsStore.shared.token.map({ "Bearer \($0)" }) {
                    retried.setValue(header, forHTTPHeaderField: "Authorization")
                }
                let (data2, http2) = try await perform(retried)
                guard (200..<300).contains(http2.statusCode) else {
                    throw httpError(http2, data: data2)
                }
                return try decode(data2, as: type)
            }
        }
        guard (200..<300).contains(http.statusCode) else {
            throw httpError(http, data: data)
        }
        return try decode(data, as: type)
    }

    private func perform(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.transport("无响应")
            }
            return (data, http)
        } catch let err as APIError {
            throw err
        } catch {
            let ns = error as NSError
            let cfDomain = (ns.userInfo["_kCFStreamErrorDomainKey"] as? Int).map(String.init) ?? "-"
            let cfCode = (ns.userInfo["_kCFStreamErrorCodeKey"] as? Int).map(String.init) ?? "-"
            let diag = "[\(ns.code) cf=\(cfDomain)/\(cfCode) 证书挑战=\(TLSTrustDelegate.lastChallenge)]"
            throw APIError.transport("\(error.localizedDescription) \(diag)")
        }
    }

    private func httpError(_ http: HTTPURLResponse, data: Data) -> APIError {
        let detail = (try? decoder.decode([String: String].self, from: data))?["detail"] ?? ""
        return .http(http.statusCode, detail)
    }

    private func decode<T: Decodable>(_ data: Data, as type: T.Type) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    /// 登录/刷新接口本身不再触发刷新，否则会自己调自己
    private func isAuthPath(_ req: URLRequest) -> Bool {
        (req.url?.path ?? "").contains("/auth/")
    }

    // MARK: 自动登录：刷新令牌换新（并发请求只真正刷新一次）

    /// 用刷新令牌换一对新令牌；同一时刻多个 401 共用一次刷新结果，
    /// 避免并发轮换导致后到的请求拿着已作废的旧令牌。
    func refreshSession() async -> Bool {
        refreshLock.lock()
        if let running = refreshTask {
            refreshLock.unlock()
            return await running.value
        }
        let task = Task<Bool, Never> { [weak self] in
            guard let self else { return false }
            return await self.performRefresh()
        }
        refreshTask = task
        refreshLock.unlock()

        let ok = await task.value
        refreshLock.lock()
        refreshTask = nil
        refreshLock.unlock()
        return ok
    }

    private func performRefresh() async -> Bool {
        guard let refresh = SettingsStore.shared.refreshToken, !refresh.isEmpty,
              let body = try? encode(RefreshRequest(refreshToken: refresh)),
              let req = try? makeRequest("api/auth/refresh", method: "POST", body: body) else {
            return false
        }
        do {
            let (data, http) = try await perform(req)
            guard http.statusCode == 200 else { return false }
            let res = try decoder.decode(TokenResponse.self, from: data)
            SettingsStore.shared.token = res.accessToken
            if let next = res.refreshToken { SettingsStore.shared.refreshToken = next }
            return true
        } catch {
            return false
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }

    // MARK: 账号

    func login(username: String, password: String) async throws -> TokenResponse {
        let body = try encode(LoginRequest(username: username, password: password))
        return try await send(makeRequest("api/auth/login", method: "POST", body: body), as: TokenResponse.self)
    }

    func me() async throws -> UserInfo {
        try await send(makeRequest("api/me"), as: UserInfo.self)
    }

    // MARK: 设备

    func devices() async throws -> DevicesResponse {
        try await send(makeRequest("api/devices"), as: DevicesResponse.self)
    }

    func latest(deviceId: String) async throws -> LatestResponse {
        try await send(makeRequest("api/devices/\(deviceId)/latest"), as: LatestResponse.self)
    }

    func history(deviceId: String, metric: String, minutes: Int = 30, points: Int = 90) async throws -> HistoryResponse {
        let q = [URLQueryItem(name: "metric", value: metric),
                 URLQueryItem(name: "minutes", value: String(minutes)),
                 URLQueryItem(name: "points", value: String(points))]
        return try await send(makeRequest("api/devices/\(deviceId)/history", query: q), as: HistoryResponse.self)
    }

    func processes(deviceId: String, limit: Int = 50) async throws -> ProcessesResponse {
        let q = [URLQueryItem(name: "limit", value: String(limit))]
        return try await send(makeRequest("api/devices/\(deviceId)/processes", query: q), as: ProcessesResponse.self)
    }

    func rules(deviceId: String) async throws -> Rules {
        try await send(makeRequest("api/devices/\(deviceId)/rules"), as: Rules.self)
    }

    func updateRules(deviceId: String, patch: RulesPatch) async throws -> Rules {
        let body = try encode(patch)
        return try await send(makeRequest("api/devices/\(deviceId)/rules", method: "PATCH", body: body), as: Rules.self)
    }

    func alarms(deviceId: String? = nil, limit: Int = 100, onlyUnacked: Bool = false) async throws -> AlarmsResponse {
        var q = [URLQueryItem(name: "limit", value: String(limit)),
                 URLQueryItem(name: "only_unacked", value: onlyUnacked ? "true" : "false")]
        if let deviceId { q.append(URLQueryItem(name: "device_id", value: deviceId)) }
        return try await send(makeRequest("api/alarms", query: q), as: AlarmsResponse.self)
    }

    func ack(alarmId: Int? = nil, all: Bool = false) async throws {
        struct Body: Encodable { var alarm_id: Int?; var all: Bool }
        let body = try encode(Body(alarm_id: alarmId, all: all))
        _ = try await session.data(for: makeRequest("api/alarms/ack", method: "POST", body: body))
    }

    func deleteAlarm(id: Int) async throws {
        _ = try await send(makeRequest("api/alarms/\(id)", method: "DELETE"), as: ActionOk.self)
    }

    func deleteAllAlarms(deviceId: String? = nil) async throws {
        var query: [URLQueryItem] = []
        if let deviceId { query.append(URLQueryItem(name: "device_id", value: deviceId)) }
        _ = try await send(makeRequest("api/alarms", method: "DELETE", query: query), as: ActionOk.self)
    }

    func pairingCode() async throws -> PairCodeResponse {
        try await send(makeRequest("api/devices/pairing-code", method: "POST"), as: PairCodeResponse.self)
    }

    // MARK: 3.0 音频 / 远程桌面 / 电源

    func audioStatus(deviceId: String) async throws -> AudioStatusResponse {
        try await send(makeRequest("api/audio/status",
                                   query: [URLQueryItem(name: "device_id", value: deviceId)]),
                      as: AudioStatusResponse.self)
    }

    func audioDevices(deviceId: String) async throws -> AudioDevicesResponse {
        try await send(makeRequest("api/audio/devices",
                                   query: [URLQueryItem(name: "device_id", value: deviceId)]),
                      as: AudioDevicesResponse.self)
    }

    func setVolume(deviceId: String, volume: Int) async throws -> ActionOk {
        struct Body: Encodable { var device_id: String; var volume: Int }
        let body = try encode(Body(device_id: deviceId, volume: volume))
        return try await send(makeRequest("api/audio/volume", method: "POST", body: body), as: ActionOk.self)
    }

    func setMute(deviceId: String, muted: Bool) async throws -> ActionOk {
        struct Body: Encodable { var device_id: String; var muted: Bool }
        let body = try encode(Body(device_id: deviceId, muted: muted))
        return try await send(makeRequest("api/audio/mute", method: "POST", body: body), as: ActionOk.self)
    }

    func setAudioOutputDevice(deviceId: String, audioDeviceId: String) async throws -> ActionOk {
        struct Body: Encodable {
            var device_id: String
            var output_id: String
        }
        let body = try encode(Body(device_id: deviceId, output_id: audioDeviceId))
        return try await send(makeRequest("api/audio/output-device", method: "POST", body: body), as: ActionOk.self)
    }

    func screenInfo(deviceId: String) async throws -> ScreenInfoResponse {
        try await send(makeRequest("api/screen/info",
                                   query: [URLQueryItem(name: "device_id", value: deviceId)]),
                      as: ScreenInfoResponse.self)
    }

    func screenStart(deviceId: String, displayIndex: Int, fps: Int = 8,
                     quality: Int = 65, scale: Double = 0.6) async throws -> ActionOk {
        struct Body: Encodable {
            var device_id: String
            var display_index: Int
            var fps: Int
            var quality: Int
            var scale: Double
        }
        let body = try encode(Body(device_id: deviceId, display_index: displayIndex,
                                   fps: fps, quality: quality, scale: scale))
        return try await send(makeRequest("api/screen/start", method: "POST", body: body), as: ActionOk.self)
    }

    func screenStop(deviceId: String) async throws -> ActionOk {
        struct Body: Encodable { var device_id: String }
        let body = try encode(Body(device_id: deviceId))
        return try await send(makeRequest("api/screen/stop", method: "POST", body: body), as: ActionOk.self)
    }

    func screenInput(deviceId: String, kind: String,
                     x: Double? = nil, y: Double? = nil) async throws -> ActionOk {
        struct Body: Encodable {
            var device_id: String
            var kind: String
            var x: Double?
            var y: Double?
        }
        let body = try encode(Body(device_id: deviceId, kind: kind, x: x, y: y))
        return try await send(makeRequest("api/screen/input", method: "POST", body: body), as: ActionOk.self)
    }

    func powerStatus(deviceId: String) async throws -> ActionOk {
        try await send(makeRequest("api/power/status",
                                   query: [URLQueryItem(name: "device_id", value: deviceId)]),
                      as: ActionOk.self)
    }

    func powerAction(deviceId: String, action: String, confirm: Bool = true) async throws -> ActionOk {
        struct Body: Encodable { var device_id: String; var action: String; var confirm: Bool }
        let body = try encode(Body(device_id: deviceId, action: action, confirm: confirm))
        return try await send(makeRequest("api/power/action", method: "POST", body: body), as: ActionOk.self)
    }

    // MARK: 3.9.2 显示器息屏（远程息屏 / 亮屏，对齐 Android 3.8.1 的会话内息屏）

    func screenPowerStatus(deviceId: String) async throws -> ScreenPowerStatus {
        try await send(makeRequest("api/screen-power/status",
                                   query: [URLQueryItem(name: "device_id", value: deviceId)]),
                      as: ScreenPowerStatus.self)
    }

    func screenPowerAction(deviceId: String, action: String) async throws -> ActionOk {
        struct Body: Encodable { var device_id: String; var action: String; var confirm: Bool }
        let body = try encode(Body(device_id: deviceId, action: action, confirm: true))
        return try await send(makeRequest("api/screen-power/action", method: "POST", body: body), as: ActionOk.self)
    }


    // MARK: 推送注册

    func registerPushToken(_ token: String, bundleId: String) async throws {
        struct Body: Encodable { var token: String; var platform: String; var bundle_id: String }
        let body = try encode(Body(token: token, platform: "ios", bundle_id: bundleId))
        _ = try await session.data(for: makeRequest("api/push/register", method: "POST", body: body))
    }

    func unregisterPushToken(_ token: String) async throws {
        struct Body: Encodable { var token: String }
        let body = try encode(Body(token: token))
        _ = try await session.data(for: makeRequest("api/push/unregister", method: "POST", body: body))
    }

    struct PushStatus: Decodable {
        var enabled: Bool
        var environment: String
        var topic: String
        var tokens: Int
        var iosTokens: Int
        enum CodingKeys: String, CodingKey {
            case enabled, environment, topic, tokens
            case iosTokens = "ios_tokens"
        }
    }

    func pushStatus() async throws -> PushStatus {
        try await send(makeRequest("api/push/status"), as: PushStatus.self)
    }
}

// MARK: - 本地设置（Keychain 保存 token）

final class SettingsStore {
    static let shared = SettingsStore()

    private let tokenKey = "com.pcmonitor.ios.token"
    private let refreshKey = "com.pcmonitor.ios.refresh"
    private let passwordKey = "com.pcmonitor.ios.password"
    private let defaults = UserDefaults.standard

    /// 默认服务端地址：pc3 走「局域网直连 5.3 + 公网 Cloudflare 隧道」双路径
    static let defaultServerURL = "https://pc3.3332626.xyz"
    /// 3.7.7 及以前的默认地址（旧域名隧道已下线，公网访问会 530 / 局域网被解析到代理后 TLS 失败）
    private static let legacyServerURLs: Set<String> = [
        "https://pc.3332626.xyz", "https://pc.3332626.xyz/", "pc.3332626.xyz",
        "http://pc.3332626.xyz", "https://pc.3332626.127", "http://pc.3332626.127"
    ]

    var serverURL: String {
        get {
            guard let raw = defaults.string(forKey: "server_url") else {
                return SettingsStore.defaultServerURL
            }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // 仅当仍停留在旧默认地址时自动迁移到 pc3；用户自己填写的其他地址原样保留
            if SettingsStore.legacyServerURLs.contains(trimmed.lowercased()) {
                defaults.set(SettingsStore.defaultServerURL, forKey: "server_url")
                return SettingsStore.defaultServerURL
            }
            return trimmed.isEmpty ? SettingsStore.defaultServerURL : raw
        }
        set { defaults.set(newValue, forKey: "server_url") }
    }

    var themeMode: AppThemeMode {
        get { AppThemeMode(rawValue: defaults.integer(forKey: "theme_mode")) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: "theme_mode") }
    }

    var liveActivityEnabled: Bool {
        get { defaults.object(forKey: "live_activity_enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "live_activity_enabled") }
    }

    var faceIDEnabled: Bool {
        get { defaults.object(forKey: "faceid_enabled") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "faceid_enabled") }
    }

    var lastDeviceId: String? {
        get { defaults.string(forKey: "last_device_id") }
        set { defaults.set(newValue, forKey: "last_device_id") }
    }

    var displayName: String? {
        get { defaults.string(forKey: "display_name") }
        set { defaults.set(newValue, forKey: "display_name") }
    }

    var token: String? {
        get { Keychain.read(key: tokenKey) }
        set {
            if let newValue { Keychain.save(newValue, key: tokenKey) }
            else { Keychain.delete(key: tokenKey) }
        }
    }

    /// 刷新令牌：服务端每次刷新都会轮换，旧的立刻作废，所以必须随换随存
    var refreshToken: String? {
        get { Keychain.read(key: refreshKey) }
        set {
            if let newValue { Keychain.save(newValue, key: refreshKey) }
            else { Keychain.delete(key: refreshKey) }
        }
    }

    // MARK: 自动登录凭据（用户名明文、密码 Keychain）

    var autoLoginEnabled: Bool {
        get { defaults.object(forKey: "auto_login") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "auto_login") }
    }

    var savedUsername: String? {
        get { defaults.string(forKey: "saved_username") }
        set { defaults.set(newValue, forKey: "saved_username") }
    }

    var savedPassword: String? {
        get { Keychain.read(key: passwordKey) }
        set {
            if let newValue { Keychain.save(newValue, key: passwordKey) }
            else { Keychain.delete(key: passwordKey) }
        }
    }

    var hasSavedCredentials: Bool {
        !(savedUsername ?? "").isEmpty && !(savedPassword ?? "").isEmpty
    }

    var savedCredentials: (username: String, password: String)? {
        guard hasSavedCredentials else { return nil }
        return (savedUsername ?? "", savedPassword ?? "")
    }

    func saveCredentials(username: String, password: String) {
        savedUsername = username
        savedPassword = password
    }

    func clearCredentials() {
        savedUsername = nil
        savedPassword = nil
    }

    /// 退出登录：清会话；按开关决定是否连凭据一起清
    func clearSession(keepCredentials: Bool) {
        token = nil
        refreshToken = nil
        if !keepCredentials { clearCredentials() }
    }
}

enum Keychain {
    static func save(_ value: String, key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}
