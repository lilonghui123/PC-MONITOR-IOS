import Foundation

// MARK: - 3.0 远程控制模型

struct AudioStatusResponse: Decodable {
    var volume: Double?
    var muted: Bool?
    var deviceName: String?
    var available: Bool?
    var error: String?

    enum CodingKeys: String, CodingKey {
        case volume, muted, available, error
        case deviceName = "device_name"
        case device
    }

    private struct DeviceRef: Decodable { var id: String; var name: String }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        volume = try c.decodeIfPresent(Double.self, forKey: .volume)
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted)
        available = try c.decodeIfPresent(Bool.self, forKey: .available)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        if let name = try c.decodeIfPresent(String.self, forKey: .deviceName) {
            deviceName = name
        } else if let dev = try c.decodeIfPresent(DeviceRef.self, forKey: .device) {
            deviceName = dev.name
        }
    }
}

struct AudioDeviceInfo: Decodable, Identifiable, Hashable {
    var id: String
    var name: String
    var isDefault: Bool

    enum CodingKeys: String, CodingKey { case id, name, isDefault = "is_default" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        name = (try c.decodeIfPresent(String.self, forKey: .name)) ?? "未知设备"
        isDefault = (try c.decodeIfPresent(Bool.self, forKey: .isDefault)) ?? false
    }
}

struct AudioDevicesResponse: Decodable {
    var devices: [AudioDeviceInfo]
    private var current: Current?
    private struct Current: Decodable { var id: String; var name: String }

    enum CodingKeys: String, CodingKey { case devices, current }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        devices = (try c.decodeIfPresent([AudioDeviceInfo].self, forKey: .devices)) ?? []
        current = try c.decodeIfPresent(Current.self, forKey: .current)
    }
}

struct ScreenDisplayInfo: Decodable, Identifiable, Hashable {
    var index: Int
    var id: Int { index }
    var width: Int
    var height: Int
    var primary: Bool
    var x: Int
    var y: Int

    enum CodingKeys: String, CodingKey { case index, width, height, primary, x, y }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = (try c.decodeIfPresent(Int.self, forKey: .index)) ?? 0
        width = (try c.decodeIfPresent(Int.self, forKey: .width)) ?? 0
        height = (try c.decodeIfPresent(Int.self, forKey: .height)) ?? 0
        primary = (try c.decodeIfPresent(Bool.self, forKey: .primary)) ?? false
        x = (try c.decodeIfPresent(Int.self, forKey: .x)) ?? 0
        y = (try c.decodeIfPresent(Int.self, forKey: .y)) ?? 0
    }
}

struct ScreenInfoResponse: Decodable {
    var displays: [ScreenDisplayInfo]
    var maxFps: Int?

    enum CodingKeys: String, CodingKey { case displays, maxFps = "max_fps" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displays = (try c.decodeIfPresent([ScreenDisplayInfo].self, forKey: .displays)) ?? []
        maxFps = try c.decodeIfPresent(Int.self, forKey: .maxFps)
    }
}

struct ActionOk: Decodable {
    var ok: Bool?
    var detail: String?
    var message: String?
    var granted: Bool?
    var reason: String?
}

// MARK: - 3.8.1 显示器息屏（对应服务端 /api/screen-power/status）

struct ScreenPowerStatus: Decodable {
    var power: String
    var lastAction: String?
    var monitorCount: Int
    var wakeNote: String?
    var ok: Bool?

    enum CodingKeys: String, CodingKey {
        case ok, power
        case lastAction = "last_action"
        case monitorCount = "monitor_count"
        case wakeNote = "wake_note"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        power = (try c.decodeIfPresent(String.self, forKey: .power)) ?? "on"
        lastAction = try c.decodeIfPresent(String.self, forKey: .lastAction)
        wakeNote = try c.decodeIfPresent(String.self, forKey: .wakeNote)
        monitorCount = (try c.decodeIfPresent(Int.self, forKey: .monitorCount)) ?? 0
    }
}
