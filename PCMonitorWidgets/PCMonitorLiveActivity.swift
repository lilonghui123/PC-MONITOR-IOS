import ActivityKit
import SwiftUI
import WidgetKit

private enum LAStyle {
    static let cyan = Color(red: 0.0, green: 0.72, blue: 1.0)
    static let green = Color(red: 0.0, green: 0.84, blue: 0.56)
    static let orange = Color(red: 1.0, green: 0.69, blue: 0.13)
    static let red = Color(red: 1.0, green: 0.28, blue: 0.34)
    static let sub = Color(red: 0.58, green: 0.64, blue: 0.72)
    static let cardBg = Color(red: 0.08, green: 0.12, blue: 0.20)
}

private func laPct(_ value: Double?, digits: Int = 0) -> String {
    guard let value else { return "—" }
    return String(format: "%.\(digits)f%%", value)
}

private func laTemp(_ value: Double?, digits: Int = 0) -> String {
    guard let value else { return "—" }
    return String(format: "%.\(digits)f°", value)
}

private func laRate(_ bps: Double) -> String {
    let v = max(bps, 0)
    let units = ["B/s", "KB/s", "MB/s", "GB/s"]
    var value = v
    var idx = 0
    while value >= 1024, idx < units.count - 1 {
        value /= 1024
        idx += 1
    }
    if idx == 0 { return String(format: "%.0fB", value) }
    if value >= 100 { return String(format: "%.0f%@", value, String(units[idx].prefix(2))) }
    return String(format: "%.1f%@", value, String(units[idx].prefix(2)))
}

private func laClock(_ date: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    return f.string(from: date)
}

struct PCMonitorLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PCMonitorActivityAttributes.self) { context in
            LockScreenActivityView(state: context.state, deviceName: context.attributes.deviceName)
                .widgetURL(URL(string: "pcmonitor://dashboard"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(context.state.online ? LAStyle.green : LAStyle.red)
                                .frame(width: 8, height: 8)
                            Text(context.attributes.deviceName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        Text(context.state.online ? "电脑在线 · 实时监控中" : "设备离线")
                            .font(.system(size: 11))
                            .foregroundStyle(context.state.online ? LAStyle.sub : LAStyle.red)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.state.online ? laTemp(context.state.cpuTemp, digits: 1) : "—")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(LAStyle.cyan)
                            .monospacedDigit()
                        Text("CPU 温度")
                            .font(.system(size: 10))
                            .foregroundStyle(LAStyle.sub)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HStack(spacing: 0) {
                            IslandMetric(label: "CPU", value: laPct(context.state.cpuUsage), valueColor: .white)
                            IslandMetric(label: "内存", value: laPct(context.state.memUsage), valueColor: .white)
                            IslandMetric(label: "↓ 下载", value: laRate(context.state.netDownBps), valueColor: LAStyle.green)
                            IslandMetric(label: "↑ 上传", value: laRate(context.state.netUpBps), valueColor: LAStyle.orange)
                        }
                        HStack(spacing: 8) {
                            Text(laClock(context.state.updatedAt) + " 更新")
                                .font(.system(size: 10))
                                .foregroundStyle(LAStyle.sub)
                            Spacer()
                            if context.state.unackedAlarms > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: "bell.fill")
                                    Text("\(context.state.unackedAlarms) 条未处理报警")
                                }
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(LAStyle.orange)
                            } else if context.state.pingMs != nil {
                                Text(String(format: "延迟 %.0f ms", context.state.pingMs ?? 0))
                                    .font(.system(size: 10))
                                    .foregroundStyle(LAStyle.sub)
                            }
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(context.state.online ? LAStyle.green : LAStyle.red)
            } compactTrailing: {
                Text(context.state.online ? laTemp(context.state.cpuTemp) : "离线")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(context.state.online ? LAStyle.cyan : LAStyle.red)
                    .lineLimit(1)
            } minimal: {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 12))
                    .foregroundStyle(context.state.online ? LAStyle.green : LAStyle.red)
            }
            .widgetURL(URL(string: "pcmonitor://dashboard"))
            .keylineTint(LAStyle.cyan)
        }
    }
}

private struct IslandMetric: View {
    let label: String
    let value: String
    let valueColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(LAStyle.sub)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LockScreenActivityView: View {
    let state: PCMonitorActivityState
    let deviceName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(LAStyle.cyan)
                Text(deviceName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(state.online ? LAStyle.green : LAStyle.red)
                        .frame(width: 7, height: 7)
                    Text(state.online ? "在线" : "离线")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(state.online ? LAStyle.green : LAStyle.red)
                }
            }
            HStack(spacing: 0) {
                LockMetric(title: "CPU", value: laPct(state.cpuUsage, digits: 1))
                LockMetric(title: "CPU 温度", value: state.online ? laTemp(state.cpuTemp, digits: 1) : "—")
                LockMetric(title: "内存", value: laPct(state.memUsage, digits: 1))
                LockMetric(title: "下载", value: laRate(state.netDownBps))
            }
            HStack(spacing: 10) {
                Text("上传 " + laRate(state.netUpBps))
                if state.unackedAlarms > 0 {
                    Spacer()
                    Text("\(state.unackedAlarms) 条未处理报警")
                        .foregroundStyle(LAStyle.orange)
                } else {
                    Spacer()
                    Text("更新于 " + laClock(state.updatedAt))
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(LAStyle.sub)
        }
        .padding(16)
        .activityBackgroundTint(LAStyle.cardBg)
        .activitySystemActionForegroundColor(LAStyle.cyan)
    }
}

private struct LockMetric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(LAStyle.sub)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
