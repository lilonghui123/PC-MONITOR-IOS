import ActivityKit
import Foundation

/// 灵动岛 / 实时活动的数据状态（主 App 与 Widget 扩展共用）
struct PCMonitorActivityState: Codable, Hashable {
    var online: Bool
    var cpuUsage: Double?
    var cpuTemp: Double?
    var memUsage: Double?
    var gpuUsage: Double?
    var netUpBps: Double
    var netDownBps: Double
    var pingMs: Double?
    var unackedAlarms: Int
    var updatedAt: Date

    init(online: Bool = false,
         cpuUsage: Double? = nil,
         cpuTemp: Double? = nil,
         memUsage: Double? = nil,
         gpuUsage: Double? = nil,
         netUpBps: Double = 0,
         netDownBps: Double = 0,
         pingMs: Double? = nil,
         unackedAlarms: Int = 0,
         updatedAt: Date = Date()) {
        self.online = online
        self.cpuUsage = cpuUsage
        self.cpuTemp = cpuTemp
        self.memUsage = memUsage
        self.gpuUsage = gpuUsage
        self.netUpBps = netUpBps
        self.netDownBps = netDownBps
        self.pingMs = pingMs
        self.unackedAlarms = unackedAlarms
        self.updatedAt = updatedAt
    }
}

struct PCMonitorActivityAttributes: ActivityAttributes {
    typealias ContentState = PCMonitorActivityState

    var deviceId: String
    var deviceName: String

    init(deviceId: String, deviceName: String) {
        self.deviceId = deviceId
        self.deviceName = deviceName
    }
}
