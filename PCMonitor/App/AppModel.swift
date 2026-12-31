import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    // 账号
    @Published var user: UserInfo?
    @Published var isLoggedIn = false
    @Published var serverURL = SettingsStore.shared.serverURL

    // 设备与实时数据
    @Published var devices: [DeviceCard] = []
    @Published var selectedDeviceId: String?
    @Published var snapshot: Snapshot?
    @Published var online = false
    @Published var lastReceived: String?
    @Published var wsConnected = false

    // 报警 / 规则
    @Published var alarms: [Alarm] = []
    @Published var unackedCount = 0
    @Published var rules: Rules?

    // UI 状态
    @Published var loading = false
    @Published var historyLoading = false
    @Published var errorMessage: String?
    @Published var themeMode: AppThemeMode = SettingsStore.shared.themeMode
    @Published var faceIDEnabled: Bool = SettingsStore.shared.faceIDEnabled
    @Published var locked = false
    @Published var history: [String: [HistoryPoint]] = [:]
    @Published var pushStatus: APIClient.PushStatus?
    @Published var liveActivityEnabled: Bool = SettingsStore.shared.liveActivityEnabled

    private let api = APIClient.shared
    private let realtime = RealtimeClient()
    private var pollTask: Task<Void, Never>?

    var selectedDevice: DeviceCard? {
        devices.first { $0.id == selectedDeviceId } ?? devices.first
    }

    var effectiveDeviceId: String? { selectedDeviceId ?? devices.first?.id }

    init() {
        realtime.onEvent = { [weak self] event in
            guard let self else { return }
            Task { @MainActor in self.handle(event) }
        }
        realtime.onStateChange = { [weak self] connected in
            Task { @MainActor in self?.wsConnected = connected }
        }
    }

    // MARK: 启动 / 登录

    func bootstrap() {
        if SettingsStore.shared.token != nil {
            isLoggedIn = true
            Task { await startAfterLogin() }
            return
        }
        // 令牌没了但自动登录开着且有保存的账号密码：先进主界面占位，后台静默重登
        if SettingsStore.shared.autoLoginEnabled, let creds = SettingsStore.shared.savedCredentials {
            isLoggedIn = true
            loading = true
            Task {
                if await silentLogin(creds.username, creds.password) {
                    await startAfterLogin()
                } else {
                    loading = false
                    isLoggedIn = false
                }
            }
            return
        }
        isLoggedIn = false
    }

    func login(username: String, password: String, remember: Bool = true) async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        let name = username.trimmingCharacters(in: .whitespaces)
        do {
            let result = try await api.login(username: name, password: password)
            applyLogin(result)
            SettingsStore.shared.autoLoginEnabled = remember
            if remember {
                SettingsStore.shared.saveCredentials(username: name, password: password)
            } else {
                SettingsStore.shared.clearCredentials()
            }
            await startAfterLogin()
        } catch let error as APIError {
            // 服务端把刷新令牌作废了（例如在别处改过密码）：丢掉旧令牌，回到密码登录
            if case APIError.http(401, _) = error { SettingsStore.shared.refreshToken = nil }
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyLogin(_ result: TokenResponse) {
        SettingsStore.shared.token = result.accessToken
        if let refresh = result.refreshToken { SettingsStore.shared.refreshToken = refresh }
        SettingsStore.shared.displayName = result.user?.displayName ?? result.user?.username
        user = result.user
        isLoggedIn = true
        errorMessage = nil
        PushManager.shared.requestAuthorizationAndRegister()
    }

    private func startAfterLogin() async {
        await refreshAll()
        startRealtime()
        startPolling()
    }

    /// 用保存的账号密码静默重登；成功返回 true
    @discardableResult
    private func silentLogin(_ username: String, _ password: String) async -> Bool {
        do {
            let result = try await api.login(username: username, password: password)
            applyLogin(result)
            return true
        } catch {
            return false
        }
    }

    /// 会话失效时的兜底：先换刷新令牌，再退到账号密码静默重登
    private func recoverSession() async -> Bool {
        if await api.refreshSession() { return true }
        if SettingsStore.shared.autoLoginEnabled, let creds = SettingsStore.shared.savedCredentials {
            return await silentLogin(creds.username, creds.password)
        }
        return false
    }

    func logout() {
        realtime.disconnect()
        pollTask?.cancel()
        pollTask = nil
        // 主动退出：令牌与刷新令牌一起清掉，避免下次冷启动又被自动登录回去
        SettingsStore.shared.clearSession(keepCredentials: false)
        user = nil
        devices = []
        snapshot = nil
        alarms = []
        history = [:]
        isLoggedIn = false
        Task { await LiveActivityManager.shared.endAll() }
    }

    // MARK: 数据刷新

    func refreshAll(isRetry: Bool = false) async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            async let meTask = api.me()
            async let devicesTask = api.devices()
            let (me, list) = try await (meTask, devicesTask)
            user = me
            devices = list.devices
            if selectedDeviceId == nil {
                selectedDeviceId = SettingsStore.shared.lastDeviceId.flatMap { id in
                    list.devices.contains { $0.id == id } ? id : nil
                } ?? list.devices.first?.id
            }
            if let id = effectiveDeviceId {
                await loadLatest(id)
                await loadAlarms()
                await loadRules(id)
            }
        } catch {
            var expired = false
            if case APIError.http(401, _) = error { expired = true }
            // 令牌过期先尝试静默续期/重登，只有真的救不回来才退出登录
            if expired, !isRetry, await recoverSession() {
                await refreshAll(isRetry: true)
                return
            }
            errorMessage = error.localizedDescription
            if expired { logout() }
        }
    }

    func loadLatest(_ deviceId: String) async {
        do {
            let latest = try await api.latest(deviceId: deviceId)
            snapshot = latest.data
            online = latest.online
            lastReceived = latest.receivedAt
            syncLiveActivity()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectDevice(_ id: String) {
        selectedDeviceId = id
        SettingsStore.shared.lastDeviceId = id
        snapshot = nil
        history = [:]
        realtime.switchDevice(id)
        Task {
            await loadLatest(id)
            await loadRules(id)
            await loadAlarms()
        }
    }

    func loadHistory(metric: String, minutes: Int = 30, points: Int = 90) async {
        guard let id = effectiveDeviceId else { return }
        historyLoading = true
        defer { historyLoading = false }
        do {
            let res = try await api.history(deviceId: id, metric: metric, minutes: minutes, points: points)
            history[metric] = res.points
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadAlarms() async {
        do {
            let res = try await api.alarms(deviceId: nil, limit: 100)
            alarms = res.alarms
            unackedCount = res.unacked
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadRules(_ deviceId: String) async {
        rules = try? await api.rules(deviceId: deviceId)
    }

    func updateRules(_ patch: RulesPatch) async {
        guard let id = effectiveDeviceId else { return }
        do {
            rules = try await api.updateRules(deviceId: id, patch: patch)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func ack(_ alarm: Alarm) async {
        do {
            try await api.ack(alarmId: alarm.id)
            await loadAlarms()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func ackAll() async {
        do {
            try await api.ack(all: true)
            await loadAlarms()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteAlarm(_ alarm: Alarm) async {
        do {
            try await api.deleteAlarm(id: alarm.id)
            await loadAlarms()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteAllAlarms() async {
        do {
            try await api.deleteAllAlarms(deviceId: nil)
            await loadAlarms()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: 灵动岛 / 实时活动

    func setLiveActivityEnabled(_ enabled: Bool) {
        liveActivityEnabled = enabled
        SettingsStore.shared.liveActivityEnabled = enabled
        if enabled {
            Task { await LiveActivityManager.shared.sync(
                deviceId: effectiveDeviceId ?? "",
                deviceName: selectedDevice?.name ?? "PC Monitor",
                online: online,
                snapshot: snapshot,
                unackedAlarms: unackedCount,
                force: true
            ) }
        } else {
            Task { await LiveActivityManager.shared.endAll() }
        }
    }

    func syncLiveActivity(force: Bool = false) {
        guard liveActivityEnabled, isLoggedIn else { return }
        let devId = effectiveDeviceId ?? ""
        let devName = selectedDevice?.name ?? "PC Monitor"
        let isOnline = online
        let snap = snapshot
        let unacked = unackedCount
        Task { @MainActor in
            await LiveActivityManager.shared.sync(deviceId: devId,
                                                  deviceName: devName,
                                                  online: isOnline,
                                                  snapshot: snap,
                                                  unackedAlarms: unacked,
                                                  force: force)
        }
    }

    func refreshLiveActivityNow() async {
        guard liveActivityEnabled else {
            await LiveActivityManager.shared.endAll()
            return
        }
        if let id = effectiveDeviceId { await loadLatest(id) }
        await LiveActivityManager.shared.sync(deviceId: effectiveDeviceId ?? "",
                                              deviceName: selectedDevice?.name ?? "PC Monitor",
                                              online: online,
                                              snapshot: snapshot,
                                              unackedAlarms: unackedCount,
                                              force: true)
    }

    func setTheme(_ mode: AppThemeMode) {
        themeMode = mode
        SettingsStore.shared.themeMode = mode
    }

    func setFaceID(_ enabled: Bool) {
        faceIDEnabled = enabled
        SettingsStore.shared.faceIDEnabled = enabled
    }

    func setAutoLogin(_ enabled: Bool) {
        SettingsStore.shared.autoLoginEnabled = enabled
        if !enabled { SettingsStore.shared.clearCredentials() }
    }

    func setServerURL(_ url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        SettingsStore.shared.serverURL = trimmed
        serverURL = trimmed
        realtime.disconnect()
        Task {
            await refreshAll()
            startRealtime()
        }
    }

    // MARK: 实时

    func startRealtime() {
        realtime.connect(deviceId: effectiveDeviceId)
    }

    func startPolling() {
        pollTask?.cancel()
        // WebSocket 断线时兜底轮询，保证 App 里数据不会长时间停在旧值
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 8 * 1_000_000_000)
                guard let self, !self.wsConnected, !Task.isCancelled else { continue }
                if let id = self.effectiveDeviceId {
                    await self.loadLatest(id)
                }
            }
        }
    }

    private func handle(_ event: WsEvent) {
        switch event {
        case let .snapshot(evt):
            guard evt.deviceId == effectiveDeviceId else { return }
            snapshot = evt.data
            online = evt.online
            lastReceived = evt.receivedAt
            NetTrend.shared.append(down: evt.data.network.downBps, ts: evt.data.ts)
            syncLiveActivity()
            if let index = devices.firstIndex(where: { $0.id == evt.deviceId }) {
                let old = devices[index]
                let summary = DeviceSummary(cpu: evt.data.cpu.usage,
                                            mem: evt.data.memory.percent,
                                            gpu: evt.data.gpu.usage,
                                            cpuTemp: evt.data.cpu.tempC,
                                            gpuTemp: evt.data.gpu.tempC,
                                            uptimeSeconds: evt.data.uptimeSeconds,
                                            netUp: evt.data.network.upBps,
                                            netDown: evt.data.network.downBps)
                devices[index] = DeviceCard(id: old.id, name: old.name, hostname: old.hostname,
                                            osCaption: old.osCaption, online: true,
                                            lastSeen: evt.receivedAt, agentVersion: old.agentVersion,
                                            summary: summary)
            }
        case let .status(id, isOnline):
            if let index = devices.firstIndex(where: { $0.id == id }) {
                let old = devices[index]
                devices[index] = DeviceCard(id: old.id, name: old.name, hostname: old.hostname,
                                            osCaption: old.osCaption, online: isOnline,
                                            lastSeen: old.lastSeen, agentVersion: old.agentVersion,
                                            summary: old.summary)
            }
            if id == effectiveDeviceId { online = isOnline }
            syncLiveActivity(force: true)
            Task { await loadAlarms() }
        case let .alarm(alarm):
            alarms.insert(alarm, at: 0)
            unackedCount = alarms.filter { !$0.ack }.count
        case .hello, .pong, .unknown:
            break
        }
    }
}
