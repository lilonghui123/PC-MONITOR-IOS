import ActivityKit
import BackgroundTasks
import Foundation

/// 负责启动 / 更新 / 结束 PC Monitor 的实时活动（灵动岛 + 锁屏卡片）。
/// 采用本地更新：App 在前台收到 WebSocket 快照时按节流间隔刷新，进入后台时再刷一次并注册后台刷新任务。
@MainActor
final class LiveActivityManager: ObservableObject {
    static let shared = LiveActivityManager()
    static let bgTaskIdentifier = "com.pcmonitor.app.liveactivity"

    @Published var lastStatus: String = "尚未启动"
    @Published var lastError: String?

    private var lastUpdateAt: Date = .distantPast
    private var lastSignature: String = ""
    private var backgroundRegistered = false

    func systemActivitiesEnabled() -> Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func sync(deviceId: String,
              deviceName: String,
              online: Bool,
              snapshot: Snapshot?,
              unackedAlarms: Int,
              force: Bool = false) async {
        guard SettingsStore.shared.liveActivityEnabled else {
            await endAll()
            return
        }
        guard systemActivitiesEnabled() else {
            lastStatus = "系统实时活动未开启"
            lastError = "请到 iPhone「设置 → PC Monitor」中打开「实时活动」，或检查系统是否禁用了实时活动。"
            return
        }

        let state = Self.makeState(online: online, snapshot: snapshot, unackedAlarms: unackedAlarms)
        let now = Date()
        let signature = Self.signature(of: state)
        if !force {
            // 数据没变时 20 秒内不重复推；数据变了也至少间隔 4 秒，避免触发系统实时活动更新频控
            if signature == lastSignature, now.timeIntervalSince(lastUpdateAt) < 20 { return }
            if now.timeIntervalSince(lastUpdateAt) < 4 { return }
        }

        let attributes = PCMonitorActivityAttributes(deviceId: deviceId, deviceName: deviceName)
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(120))

        // 清理其它设备的旧活动，保证灵动岛只显示当前选中的设备
        let all = Activity<PCMonitorActivityAttributes>.activities
        for act in all where act.attributes.deviceId != deviceId {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        let matching = Activity<PCMonitorActivityAttributes>.activities.filter { $0.attributes.deviceId == deviceId }

        do {
            if let current = matching.first {
                await current.update(content)
                for extra in matching.dropFirst() {
                    await extra.end(nil, dismissalPolicy: .immediate)
                }
            } else {
                _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
            }
            lastUpdateAt = now
            lastSignature = signature
            lastError = nil
            lastStatus = "灵动岛运行中 · \(deviceName)"
        } catch {
            lastError = "实时活动更新失败：\(error.localizedDescription)"
            lastStatus = "更新失败"
        }
    }

    func endAll() async {
        let all = Activity<PCMonitorActivityAttributes>.activities
        for act in all {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        lastUpdateAt = .distantPast
        lastSignature = ""
        lastStatus = "已关闭"
    }

    // MARK: - 后台刷新（尽量在退到桌面后仍定时刷新灵动岛数据）

    func registerBackgroundTasks(work: @escaping () async -> Void) {
        guard !backgroundRegistered else { return }
        backgroundRegistered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.bgTaskIdentifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                self.scheduleBackgroundRefresh(earliest: 180)
                await work()
                refresh.setTaskCompleted(success: true)
            }
        }
    }

    func scheduleBackgroundRefresh(earliest seconds: TimeInterval = 180) {
        guard SettingsStore.shared.liveActivityEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.bgTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: max(60, seconds))
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func makeState(online: Bool, snapshot: Snapshot?, unackedAlarms: Int) -> PCMonitorActivityState {
        PCMonitorActivityState(
            online: online,
            cpuUsage: snapshot?.cpu.usage,
            cpuTemp: snapshot?.cpu.tempC,
            memUsage: snapshot?.memory.percent,
            gpuUsage: snapshot?.gpu.usable == true ? snapshot?.gpu.usage : nil,
            netUpBps: snapshot?.network.upBps ?? 0,
            netDownBps: snapshot?.network.downBps ?? 0,
            pingMs: snapshot?.network.pingMs,
            unackedAlarms: unackedAlarms,
            updatedAt: Date()
        )
    }

    private static func signature(of state: PCMonitorActivityState) -> String {
        let parts: [String] = [
            state.online ? "1" : "0",
            state.cpuUsage.map { String(format: "%.0f", $0) } ?? "-",
            state.cpuTemp.map { String(format: "%.1f", $0) } ?? "-",
            state.memUsage.map { String(format: "%.1f", $0) } ?? "-",
            String(format: "%.0f", state.netDownBps / 1024),
            String(format: "%.0f", state.netUpBps / 1024),
            "\(state.unackedAlarms)"
        ]
        return parts.joined(separator: "|")
    }
}
