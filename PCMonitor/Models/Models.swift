import Foundation

// MARK: - 账号

struct UserInfo: Codable, Identifiable, Hashable {
    var id: Int = 0
    var username: String = ""
    var displayName: String?
    var deviceCount: Int = 0

    enum CodingKeys: String, CodingKey {
        case id, username
        case displayName = "display_name"
        case deviceCount = "device_count"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id) ?? 0
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        deviceCount = try c.decodeIfPresent(Int.self, forKey: .deviceCount) ?? 0
    }
}

struct TokenResponse: Codable {
    var accessToken: String
    var tokenType: String = "bearer"
    var expiresIn: Int = 0
    var refreshToken: String?
    var refreshExpiresIn: Int = 0
    var user: UserInfo?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case refreshExpiresIn = "refresh_expires_in"
        case user
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try c.decode(String.self, forKey: .accessToken)
        tokenType = try c.decodeIfPresent(String.self, forKey: .tokenType) ?? "bearer"
        expiresIn = try c.decodeIfPresent(Int.self, forKey: .expiresIn) ?? 0
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken)
        refreshExpiresIn = try c.decodeIfPresent(Int.self, forKey: .refreshExpiresIn) ?? 0
        user = try c.decodeIfPresent(UserInfo.self, forKey: .user)
    }
}

struct LoginRequest: Codable { var username: String; var password: String }

/// 刷新令牌请求：服务端轮换刷新令牌，旧的立即作废
struct RefreshRequest: Codable {
    var refreshToken: String
    enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token" }
}

struct PairCodeResponse: Codable {
    var code: String
    var expiresAt: String
    var serverHint: String
    enum CodingKeys: String, CodingKey { case code, expiresAt = "expires_at", serverHint = "server_hint" }
}

// MARK: - 设备

struct DeviceSummary: Codable, Hashable {
    var cpu: Double?
    var mem: Double?
    var gpu: Double?
    var cpuTemp: Double?
    var gpuTemp: Double?
    var uptimeSeconds: Int?
    var netUp: Double?
    var netDown: Double?

    enum CodingKeys: String, CodingKey {
        case cpu, mem, gpu
        case cpuTemp = "cpu_temp"
        case gpuTemp = "gpu_temp"
        case uptimeSeconds = "uptime_seconds"
        case netUp = "net_up"
        case netDown = "net_down"
    }
}

struct DeviceCard: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var hostname: String?
    var osCaption: String?
    var online: Bool = false
    var lastSeen: String?
    var agentVersion: String?
    var summary: DeviceSummary?

    enum CodingKeys: String, CodingKey {
        case id, name, hostname, online, summary
        case osCaption = "os_caption"
        case lastSeen = "last_seen"
        case agentVersion = "agent_version"
    }
}

struct DevicesResponse: Codable {
    var devices: [DeviceCard] = []
    var count: Int = 0
    var serverTime: String?
    enum CodingKeys: String, CodingKey { case devices, count, serverTime = "server_time" }
}

struct LatestResponse: Codable {
    var device: DeviceCard?
    var online: Bool = false
    var receivedAt: String?
    var data: Snapshot?
    enum CodingKeys: String, CodingKey { case device, online, data, receivedAt = "received_at" }
}

// MARK: - 历史 / 进程

struct HistoryPoint: Codable, Identifiable {
    var ts: Int
    var value: Double?
    var id: Int { ts }
    var date: Date { Date(timeIntervalSince1970: TimeInterval(ts)) }
}

struct HistoryResponse: Codable {
    var metric: String
    var minutes: Int
    var points: [HistoryPoint]
}

struct ProcInfo: Codable, Identifiable, Hashable {
    var pid: Int
    var name: String
    var cpu: Double
    var mem: Int
    var status: String?
    var username: String?
    var exe: String?
    var id: Int { pid }
}

struct ProcessesResponse: Codable {
    var processes: [ProcInfo] = []
    var total: Int = 0

    enum CodingKeys: String, CodingKey { case processes, total }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        processes = try c.decodeIfPresent([ProcInfo].self, forKey: .processes) ?? []
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? processes.count
    }
}

// MARK: - 报警

struct Alarm: Codable, Identifiable, Hashable {
    var id: Int
    var deviceId: String
    var deviceName: String?
    var type: String
    var label: String
    var level: String
    var value: Double?
    var threshold: Double?
    var message: String?
    var createdAt: String
    var ack: Bool

    enum CodingKeys: String, CodingKey {
        case id, type, label, level, value, threshold, message, ack
        case deviceId = "device_id"
        case deviceName = "device_name"
        case createdAt = "created_at"
    }

    var isCritical: Bool { level == "critical" }
}

struct AlarmsResponse: Codable {
    var alarms: [Alarm] = []
    var unacked: Int = 0
}

// MARK: - 阈值规则

struct QuietHours: Codable, Hashable {
    var enabled: Bool = false
    var start: String = "23:00"
    var end: String = "07:00"
}

struct Rules: Codable, Hashable {
    var enabled: Bool = true
    var cpuUsage: Double = 90
    var memUsage: Double = 90
    var cpuTemp: Double = 85
    var gpuTemp: Double = 85
    var diskFreePercent: Double = 10
    var offlineSeconds: Int = 25
    var quietHours: QuietHours?

    enum CodingKeys: String, CodingKey {
        case enabled
        case cpuUsage = "cpu_usage"
        case memUsage = "mem_usage"
        case cpuTemp = "cpu_temp"
        case gpuTemp = "gpu_temp"
        case diskFreePercent = "disk_free_percent"
        case offlineSeconds = "offline_seconds"
        case quietHours = "quiet_hours"
    }
}

struct RulesPatch: Codable {
    var cpuUsage: Double?
    var memUsage: Double?
    var cpuTemp: Double?
    var gpuTemp: Double?
    var diskFreePercent: Double?
    var enabled: Bool?

    enum CodingKeys: String, CodingKey {
        case enabled
        case cpuUsage = "cpu_usage"
        case memUsage = "mem_usage"
        case cpuTemp = "cpu_temp"
        case gpuTemp = "gpu_temp"
        case diskFreePercent = "disk_free_percent"
    }
}

// MARK: - 实时快照（与 Windows Agent 上报结构一致）

struct OsInfo: Codable, Hashable {
    var caption: String?
    var version: String?
    var build: String?
    var arch: String?
    var hostname: String?
    var bootTime: Int?
    var uptimeSeconds: Int?
    enum CodingKeys: String, CodingKey {
        case caption, version, build, arch, hostname
        case bootTime = "boot_time"
        case uptimeSeconds = "uptime_seconds"
    }
}

struct CpuInfo: Codable, Hashable {
    var model: String?
    var physicalCores: Int = 0
    var logicalCores: Int = 0
    var usage: Double?
    var perCore: [Double] = []
    var freqMhz: Double?
    var tempC: Double?
    var tempSource: String?
    enum CodingKeys: String, CodingKey {
        case model, usage
        case physicalCores = "physical_cores"
        case logicalCores = "logical_cores"
        case perCore = "per_core"
        case freqMhz = "freq_mhz"
        case tempC = "temp_c"
        case tempSource = "temp_source"
    }
}

struct MemoryInfo: Codable, Hashable {
    var total: Int = 0
    var used: Int = 0
    var available: Int = 0
    var percent: Double?
    var swapTotal: Int = 0
    var swapUsed: Int = 0
    var swapPercent: Double?
    enum CodingKeys: String, CodingKey {
        case total, used, available, percent
        case swapTotal = "swap_total"
        case swapUsed = "swap_used"
        case swapPercent = "swap_percent"
    }
}

struct GpuInfo: Codable, Hashable {
    var name: String?
    var usage: Double?
    var tempC: Double?
    var vramTotal: Int?
    var vramUsed: Int?
    var vramPercent: Double?
    var powerW: Double?
    var fanPercent: Double?
    var driverVersion: String?
    var vendor: String?
    var source: String?
    var usable: Bool = false
    var vramEstimated: Bool = false
    var count: Int = 0
    var gpus: [GpuInfo] = []
    enum CodingKeys: String, CodingKey {
        case name, usage, vendor, source, usable, count, gpus
        case tempC = "temp_c"
        case vramTotal = "vram_total"
        case vramUsed = "vram_used"
        case vramPercent = "vram_percent"
        case powerW = "power_w"
        case fanPercent = "fan_percent"
        case driverVersion = "driver_version"
        case vramEstimated = "vram_estimated"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        usage = try c.decodeIfPresent(Double.self, forKey: .usage)
        tempC = try c.decodeIfPresent(Double.self, forKey: .tempC)
        vramTotal = try c.decodeIfPresent(Int.self, forKey: .vramTotal)
        vramUsed = try c.decodeIfPresent(Int.self, forKey: .vramUsed)
        vramPercent = try c.decodeIfPresent(Double.self, forKey: .vramPercent)
        powerW = try c.decodeIfPresent(Double.self, forKey: .powerW)
        fanPercent = try c.decodeIfPresent(Double.self, forKey: .fanPercent)
        driverVersion = try c.decodeIfPresent(String.self, forKey: .driverVersion)
        vendor = try c.decodeIfPresent(String.self, forKey: .vendor)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        usable = try c.decodeIfPresent(Bool.self, forKey: .usable) ?? false
        vramEstimated = try c.decodeIfPresent(Bool.self, forKey: .vramEstimated) ?? false
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
        gpus = try c.decodeIfPresent([GpuInfo].self, forKey: .gpus) ?? []
    }
}

struct Partition: Codable, Hashable, Identifiable {
    var name: String?
    var mountpoint: String?
    var fstype: String?
    var total: Int = 0
    var used: Int = 0
    var free: Int = 0
    var percent: Double?
    var freePercent: Double?
    var id: String { mountpoint ?? name ?? UUID().uuidString }
    enum CodingKeys: String, CodingKey {
        case name, mountpoint, fstype, total, used, free, percent
        case freePercent = "free_percent"
    }
}

struct PhysicalDisk: Codable, Hashable {
    var model: String?
    var serial: String?
    var mediaType: String?
    var busType: String?
    var size: Int?
    var health: String?
    var smartTempC: Double?
    var wear: Double?
    var powerOnHours: Double?
    enum CodingKeys: String, CodingKey {
        case model, serial, size, health, wear
        case mediaType = "media_type"
        case busType = "bus_type"
        case smartTempC = "smart_temp_c"
        case powerOnHours = "power_on_hours"
    }
}

struct DiskInfo: Codable, Hashable {
    var partitions: [Partition] = []
    var physical: [PhysicalDisk] = []
    var total: Int?
    var used: Int?
    var percent: Double?
    var minFreePercent: Double?
    var smartAvailable: Bool = false
    enum CodingKeys: String, CodingKey {
        case partitions, physical, total, used, percent
        case minFreePercent = "min_free_percent"
        case smartAvailable = "smart_available"
    }
}

struct NetInterface: Codable, Hashable, Identifiable {
    var name: String
    var upBps: Double = 0
    var downBps: Double = 0
    var isUp: Bool?
    var speedMbps: Int?
    var id: String { name }
    enum CodingKeys: String, CodingKey {
        case name
        case upBps = "up_bps"
        case downBps = "down_bps"
        case isUp = "is_up"
        case speedMbps = "speed_mbps"
    }
}

struct NetworkInfo: Codable, Hashable {
    var upBps: Double = 0
    var downBps: Double = 0
    var upTotalToday: Int = 0
    var downTotalToday: Int = 0
    var pingMs: Double?
    var connected: Bool = false
    var primaryInterface: String?
    var interfaces: [NetInterface] = []
    enum CodingKeys: String, CodingKey {
        case connected, interfaces
        case upBps = "up_bps"
        case downBps = "down_bps"
        case upTotalToday = "up_total_today"
        case downTotalToday = "down_total_today"
        case pingMs = "ping_ms"
        case primaryInterface = "primary_interface"
    }
}

struct Capabilities: Codable, Hashable {
    var cpuTemp: Bool = false
    var gpuTemp: Bool = false
    var gpuUsage: Bool = false
    var vram: Bool = false
    var smart: Bool = false
    var physicalDisk: Bool = false
    enum CodingKeys: String, CodingKey {
        case vram, smart
        case cpuTemp = "cpu_temp"
        case gpuTemp = "gpu_temp"
        case gpuUsage = "gpu_usage"
        case physicalDisk = "physical_disk"
    }
}

struct Snapshot: Codable, Hashable {
    var ts: Int = 0
    var agentVersion: String?
    var hostname: String?
    var os = OsInfo()
    var cpu = CpuInfo()
    var memory = MemoryInfo()
    var gpu = GpuInfo()
    var disks = DiskInfo()
    var network = NetworkInfo()
    var uptimeSeconds: Int = 0
    var processes: [ProcInfo] = []
    var processCount: Int = 0
    var capabilities = Capabilities()

    enum CodingKeys: String, CodingKey {
        case ts, hostname, os, cpu, memory, gpu, disks, network, processes, capabilities
        case agentVersion = "agent_version"
        case uptimeSeconds = "uptime_seconds"
        case processCount = "process_count"
    }
}

// MARK: - WebSocket 事件

enum WsEvent {
    case hello(String?)
    case snapshot(SnapshotEvent)
    case status(deviceId: String, online: Bool)
    case alarm(Alarm)
    case pong
    case unknown
}

struct SnapshotEvent {
    var deviceId: String
    var deviceName: String?
    var online: Bool
    var receivedAt: String?
    var data: Snapshot
}
