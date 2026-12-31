import Foundation
import CryptoKit
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Security)
import Security
#endif

// MARK: - 通道抽象
//
// 剪贴板正文只允许走 P2P（WebRTC DataChannel）。iOS 端当前工程未集成
// WebRTC 框架，因此提供 UnavailableChannel：isReady 恒为 false，send 恒为
// false。引擎在通道不可用时一律暂停同步并把原因写进状态，绝不上传云端。
// 将来接入 GoogleWebRTC 后，只需实现一个满足本协议的 WebRTC 通道并注入。
protocol ClipboardChannel: AnyObject {
    var isReady: Bool { get }
    /// 返回 false 表示没有送达（引擎会把它记为"已暂停，未发送"）。
    func send(_ payload: [String: Any]) -> Bool
}

final class UnavailableChannel: ClipboardChannel {
    let reason: String
    init(reason: String) { self.reason = reason }
    var isReady: Bool { false }
    func send(_ payload: [String: Any]) -> Bool { false }
}

// MARK: - 设置与状态

struct ClipSettings: Codable, Equatable {
    var enabled: Bool = true
    /// auto_both / to_mobile(电脑→本机, 即 pull 方向) / to_pc(本机→电脑) / manual
    var mode: String = "manual"
    var allowSensitive: Bool = false
    var wifiOnly: Bool = false
    var p2pOnly: Bool = true
    var maxLength: Int = 20000
    var historyEnabled: Bool = false
    var historyTtlHours: Int = 24

    static func clamp(_ s: ClipSettings) -> ClipSettings {
        var out = s
        if ![5000, 20000, 50000].contains(out.maxLength) { out.maxLength = 20000 }
        if ![24, 168, 720].contains(out.historyTtlHours) { out.historyTtlHours = 24 }
        if !["auto_both", "to_pc", "to_mobile", "manual"].contains(out.mode) { out.mode = "manual" }
        return out
    }
}

struct ClipStatus: Equatable {
    var channelReady: Bool = false
    var enabled: Bool = true
    var mode: String = "manual"
    var lastSyncAt: Date? = nil
    var lastDirection: String = ""
    var lastResult: String = "—"
    var sent: Int = 0
    var received: Int = 0
    var applied: Int = 0
    var suppressed: Int = 0
    var rejectedSensitive: Int = 0
    var systemBlocked: Int = 0
    var historyCount: Int = 0
    var platformNote: String = "iOS 只在前台同步；读取剪贴板会触发系统粘贴提示。"
}

struct ClipHistoryEntry: Codable, Identifiable {
    var id: String
    /// 全文只在本地加密文件里；界面上只显示前 60 字。
    var text: String
    var source: String
    var direction: String
    var at: Date
    var length: Int
    var result: String

    var preview: String { String(text.prefix(60)) }
}

// MARK: - 敏感内容检测（与 Android / Windows 同一套规则）

enum ClipSensitive {
    static func kinds(_ text: String) -> [String] {
        var out: [String] = []
        let lower = text.lowercased()

        // 私钥块
        if text.contains("PRIVATE KEY") && text.contains("BEGIN") {
            out.append("private_key")
        }
        // 常见 API Key 前缀
        let apiPrefixes = ["sk-", "ghp_", "gho_", "ghs_", "akia", "asia", "xoxb-", "xoxp-", "aiza"]
        let trimmed = lower.trimmingCharacters(in: .whitespacesAndNewlines)
        if apiPrefixes.contains(where: { trimmed.hasPrefix($0) }) {
            out.append("api_key")
        }
        // JWT：三段 base64url 用点分隔
        let jwtParts = text.split(separator: ".")
        if jwtParts.count == 3, text.count > 40,
           jwtParts.allSatisfy({ $0.count >= 8 && $0.allSatisfy { c in
               c.isLetter || c.isNumber || c == "-" || c == "_" }
           }) {
            out.append("jwt")
        }
        // 口令类关键词
        if lower.contains("password") || text.contains("密码") || text.contains("口令") {
            out.append("password")
        }
        // 身份证（18 位，末位可为 X）
        let idPattern = "^\\d{17}[\\dXx]$"
        if text.range(of: idPattern, options: .regularExpression) != nil {
            out.append("id_card")
        }
        // 纯 4~8 位数字验证码
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.count >= 4, digits.count <= 8, digits.allSatisfy({ $0.isNumber }) {
            out.append("otp")
        }
        // 银行卡：13~19 位数字并通过 Luhn
        let compact = text.filter { $0.isNumber }
        if (13...19).contains(compact.count), compact.count == text.filter({ !$0.isWhitespace && $0 != "-" }).count,
           luhn(compact) {
            out.append("bank_card")
        }
        return Array(Set(out)).sorted()
    }

    static func luhn(_ digits: String) -> Bool {
        guard digits.allSatisfy({ $0.isNumber }), !digits.isEmpty else { return false }
        var sum = 0
        let chars = Array(digits.reversed())
        for (i, ch) in chars.enumerated() {
            guard let v = ch.wholeNumberValue else { return false }
            if i % 2 == 1 {
                let doubled = v * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += v
            }
        }
        return sum % 10 == 0
    }
}

// MARK: - 引擎

@MainActor
final class PcClipboardEngine: ObservableObject {
    @Published private(set) var status = ClipStatus()
    @Published private(set) var settings = ClipSettings()
    @Published private(set) var history: [ClipHistoryEntry] = []

    private let deviceId: String
    private let deviceName: String
    private let channel: ClipboardChannel
    private let defaults = UserDefaults.standard
    private let settingsKey = "pcm_clipboard_ios"
    private let historyFile: URL

    private var pollTimer: Timer?
    private var lastChangeCount = 0
    private var remoteHash: String?
    private var appliedAt: Date?
    private var seen: [String: Date] = [:]
    private var seq = 0
    private var seqByDevice: [String: Int] = [:]

    private let messageTTL: TimeInterval = 90
    private let dupWindow: TimeInterval = 180

    init(deviceId: String, deviceName: String, channel: ClipboardChannel) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.channel = channel
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.historyFile = base.appendingPathComponent("pcm_clipboard_history.bin")
        loadSettings()
        loadHistory()
        status.enabled = settings.enabled
        status.mode = settings.mode
        status.channelReady = channel.isReady
    }

    // MARK: 生命周期

    func start() {
        status.channelReady = channel.isReady
        if channel.isReady {
            status.platformNote = "P2P 通道就绪，可按设置同步纯文本。"
        } else {
            status.platformNote = "P2P 通道未接入（iOS 端尚未集成 WebRTC 框架），同步已暂停，正文不会离开本机。"
        }
        #if canImport(UIKit)
        lastChangeCount = UIPasteboard.general.changeCount
        #endif
        startPolling()
        refreshHistoryCount()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func startPolling() {
        pollTimer?.invalidate()
        guard settings.enabled else { pollTimer = nil; return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    /// 前台轮询：只有 changeCount 变了才读取，避免反复触发系统粘贴提示。
    private func tick() {
        #if canImport(UIKit)
        let pasteboard = UIPasteboard.general
        let current = pasteboard.changeCount
        guard current != lastChangeCount else { return }
        lastChangeCount = current
        guard settings.enabled, settings.mode == "auto_both" || settings.mode == "to_pc" else { return }
        guard let text = pasteboard.string, !text.isEmpty else { return }
        handleLocalText(text, manual: false)
        #endif
    }

    // MARK: 设置

    func updateSettings(_ transform: (ClipSettings) -> ClipSettings) {
        settings = ClipSettings.clamp(transform(settings))
        saveSettings()
        status.enabled = settings.enabled
        status.mode = settings.mode
        if settings.enabled { startPolling() } else { pollTimer?.invalidate(); pollTimer = nil }
        if !settings.historyEnabled {
            history = []
            try? FileManager.default.removeItem(at: historyFile)
        }
        refreshHistoryCount()
    }

    private func loadSettings() {
        if let data = defaults.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(ClipSettings.self, from: data) {
            settings = ClipSettings.clamp(decoded)
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: settingsKey)
        }
    }

    // MARK: 本机 → 电脑

    /// 受系统限制时用户手动发起：读取当前剪贴板并推送。
    @discardableResult
    func syncNow() -> Bool {
        #if canImport(UIKit)
        let pasteboard = UIPasteboard.general
        lastChangeCount = pasteboard.changeCount
        guard let text = pasteboard.string, !text.isEmpty else {
            record("本机剪贴板为空，没有可发送的内容", direction: "本机 → 电脑", ok: false)
            return false
        }
        return handleLocalText(text, manual: true)
        #else
        return false
        #endif
    }

    /// 手动粘贴发送（用户在输入框里粘贴后发送，不依赖剪贴板读取授权）。
    @discardableResult
    func sendManual(_ text: String) -> Bool {
        handleLocalText(text, manual: true)
    }

    @discardableResult
    private func handleLocalText(_ text: String, manual: Bool) -> Bool {
        let trimmedForCheck = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedForCheck.isEmpty else {
            record("内容为空，未发送", direction: "本机 → 电脑", ok: false)
            return false
        }
        guard settings.enabled else {
            record("剪贴板同步已关闭，正文未发送", direction: "本机 → 电脑", ok: false)
            return false
        }
        if !manual && (settings.mode == "manual" || settings.mode == "to_mobile") { return false }
        if text.count > settings.maxLength {
            record("内容 \(text.count) 字，超过上限 \(settings.maxLength)", direction: "本机 → 电脑", ok: false)
            return false
        }
        // 自身写入的回声直接吞掉
        let hash = Self.sha256Hex(text)
        if let remoteHash, remoteHash == hash, let appliedAt, Date().timeIntervalSince(appliedAt) < dupWindow {
            status.suppressed += 1
            return false
        }
        let kinds = ClipSensitive.kinds(text)
        if !kinds.isEmpty && !settings.allowSensitive {
            status.rejectedSensitive += 1
            record("疑似敏感内容（\(kinds.joined(separator: ", "))），已暂停同步，正文未离开本机",
                   direction: "本机 → 电脑", ok: false)
            return false
        }
        guard channel.isReady else {
            record("P2P 通道未接入，已暂停同步（不会走云端）", direction: "本机 → 电脑", ok: false)
            return false
        }
        seq += 1
        let msg: [String: Any] = [
            "type": "clipboard_update",
            "message_id": UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            "device_id": deviceId,
            "content_type": "text/plain",
            "content": text,
            "content_hash": hash,
            "created_at": Self.isoNow(),
            "expires_at": Self.iso(Date().addingTimeInterval(messageTTL)),
            "seq": seq,
            "origin": "ios",
        ]
        let ok = channel.send(msg)
        if ok {
            status.sent += 1
            record("已发送到电脑（\(text.count) 字）", direction: "本机 → 电脑", ok: true)
        } else {
            record("通道发送失败，已暂停同步", direction: "本机 → 电脑", ok: false)
        }
        return ok
    }

    // MARK: 电脑 → 本机

    func pullFromPc() {
        guard channel.isReady else {
            record("P2P 通道未接入，无法从电脑拉取", direction: "电脑 → 本机", ok: false)
            return
        }
        let msg: [String: Any] = [
            "type": "clipboard_pull",
            "message_id": UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            "device_id": deviceId,
            "created_at": Self.isoNow(),
        ]
        if !channel.send(msg) {
            record("通道发送失败，未拉取", direction: "电脑 → 本机", ok: false)
        }
    }

    /// 处理来自电脑的消息（update / ack / status / error）。
    func handle(_ payload: [String: Any]) {
        guard let type = payload["type"] as? String else { return }
        switch type {
        case "clipboard_update":
            acceptUpdate(payload)
        case "clipboard_ack":
            let ok = payload["ok"] as? Bool ?? true
            if ok {
                status.lastResult = "电脑已写入剪贴板"
                status.lastDirection = "本机 → 电脑"
                status.lastSyncAt = Date()
            } else {
                record("电脑拒绝了本次同步", direction: "本机 → 电脑", ok: false)
            }
        case "clipboard_status":
            if let st = payload["status"] as? [String: Any] {
                status.enabled = st["enabled"] as? Bool ?? status.enabled
            }
        case "clipboard_error":
            let reason = payload["error"] as? String ?? "远端错误"
            record("电脑端：\(reason)", direction: "电脑 → 本机", ok: false)
        default:
            break
        }
    }

    private func acceptUpdate(_ msg: [String: Any]) {
        guard settings.enabled else { return }
        guard settings.mode == "auto_both" || settings.mode == "to_mobile" || settings.mode == "manual" else { return }

        guard let mid = msg["message_id"] as? String, !mid.isEmpty else { return }
        let now = Date()
        // 重复消息过滤
        seen = seen.filter { now.timeIntervalSince($0.value) < dupWindow }
        if seen[mid] != nil { return }
        seen[mid] = now

        // 过期消息
        if let exp = msg["expires_at"] as? String,
           let d = Self.parse(exp), d < now { return }

        guard let text = msg["content"] as? String else { return }
        guard text.count <= settings.maxLength else {
            record("电脑发来 \(text.count) 字，超过上限 \(settings.maxLength)", direction: "电脑 → 本机", ok: false)
            return
        }

        let hash = msg["content_hash"] as? String ?? Self.sha256Hex(text)
        if hash != Self.sha256Hex(text) {
            record("内容完整性校验失败，已丢弃", direction: "电脑 → 本机", ok: false)
            return
        }
        // 循环同步防护
        if let remoteHash, remoteHash == hash, let appliedAt, now.timeIntervalSince(appliedAt) < dupWindow {
            status.suppressed += 1
            return
        }
        let kinds = ClipSensitive.kinds(text)
        if !kinds.isEmpty && !settings.allowSensitive {
            // 敏感内容落地本机剪贴板后可能被其他 App 读取，默认不写入
            status.rejectedSensitive += 1
            record("电脑发来疑似敏感内容（\(kinds.joined(separator: ", "))），已拒绝写入本机剪贴板",
                   direction: "电脑 → 本机", ok: false)
            return
        }

        #if canImport(UIKit)
        // 序列号与接收时间共同判断新旧，防止时钟偏差造成回退覆盖
        let incomingSeq = msg["seq"] as? Int ?? 0
        let sender = msg["device_id"] as? String ?? "pc"
        let lastSeq = seqByDevice[sender] ?? -1
        if incomingSeq > 0 && incomingSeq <= lastSeq { return }
        if incomingSeq > 0 { seqByDevice[sender] = incomingSeq }

        UIPasteboard.general.string = text
        lastChangeCount = UIPasteboard.general.changeCount
        remoteHash = hash
        appliedAt = now
        status.received += 1
        status.applied += 1
        status.lastDirection = "电脑 → 本机"
        status.lastResult = "已写入本机剪贴板"
        status.lastSyncAt = now
        appendHistory(text, source: msg["device_id"] as? String ?? "电脑",
                      direction: "电脑 → 本机", result: "已应用")
        if let mid = msg["message_id"] as? String {
            let ack: [String: Any] = ["type": "clipboard_ack", "message_id": mid, "ok": true, "applied": true]
            _ = channel.send(ack)
        }
        #endif
    }

    // MARK: 记录与历史

    private func record(_ result: String, direction: String, ok: Bool) {
        status.lastResult = result
        status.lastDirection = direction
        status.lastSyncAt = Date()
    }

    private func appendHistory(_ text: String, source: String, direction: String, result: String) {
        guard settings.historyEnabled else { return }
        let entry = ClipHistoryEntry(
            id: UUID().uuidString,
            text: text,
            source: source,
            direction: direction,
            at: Date(),
            length: text.count,
            result: result
        )
        history.insert(entry, at: 0)
        pruneHistory()
        persistHistory()
        refreshHistoryCount()
    }

    private func pruneHistory() {
        let cutoff = Date().addingTimeInterval(-Double(settings.historyTtlHours) * 3600)
        history = history.filter { $0.at >= cutoff }
        if history.count > 200 { history = Array(history.prefix(200)) }
    }

    /// 历史正文只在本地加密保存（AES-GCM，密钥在 Keychain）。
    private func persistHistory() {
        guard settings.historyEnabled else { return }
        if let data = try? JSONEncoder().encode(history),
           let key = Self.historyKey(),
           let sealed = try? AES.GCM.seal(data, using: key) {
            try? sealed.combined?.write(to: historyFile, options: .atomic)
        }
    }

    private func loadHistory() {
        guard settings.historyEnabled,
              let raw = try? Data(contentsOf: historyFile),
              let key = Self.historyKey(),
              let box = try? AES.GCM.SealedBox(combined: raw),
              let data = try? AES.GCM.open(box, using: key),
              let decoded = try? JSONDecoder().decode([ClipHistoryEntry].self, from: data) else {
            history = []
            return
        }
        history = decoded
        pruneHistory()
    }

    func clearHistory() {
        history = []
        try? FileManager.default.removeItem(at: historyFile)
        refreshHistoryCount()
    }

    func copyHistory(_ entry: ClipHistoryEntry) {
        #if canImport(UIKit)
        UIPasteboard.general.string = entry.text
        lastChangeCount = UIPasteboard.general.changeCount
        record("已复制历史内容到本机剪贴板", direction: "本机", ok: true)
        #endif
    }

    func deleteHistory(_ entry: ClipHistoryEntry) {
        history.removeAll { $0.id == entry.id }
        persistHistory()
        refreshHistoryCount()
    }

    private func refreshHistoryCount() { status.historyCount = history.count }

    // MARK: 工具

    static func sha256Hex(_ s: String) -> String {
        let digest = SHA256.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    static func isoNow() -> String { iso(Date()) }

    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    static func historyKey() -> SymmetricKey? {
        #if canImport(Security)
        let service = "com.pcmonitor.app.clipboard"
        let account = "history-key"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        let raw = key.withUnsafeBytes { Data($0) }
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: raw,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        SecItemDelete(add as CFDictionary)
        SecItemAdd(add as CFDictionary, nil)
        return key
        #else
        return SymmetricKey(size: .bits256)
        #endif
    }
}
