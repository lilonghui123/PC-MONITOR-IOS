import SwiftUI

enum MetricRoute: String, Hashable, CaseIterable {
    case cpu, memory, gpu, disk, network, processes
    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "内存"
        case .gpu: return "GPU"
        case .disk: return "硬盘"
        case .network: return "网络"
        case .processes: return "进程"
        }
    }
    var icon: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .gpu: return "display"
        case .disk: return "internaldrive"
        case .network: return "network"
        case .processes: return "list.bullet.rectangle"
        }
    }
    /// 历史接口的 metric 名（与服务端一致）
    var historyMetric: String? {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "mem"
        case .gpu: return "gpu"
        case .disk: return "disk_free"
        case .network: return "up"
        case .processes: return nil
        }
    }
}

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header(p)
                    if model.loading && model.snapshot == nil {
                        skeleton
                    } else if model.snapshot == nil {
                        emptyState(p)
                    } else {
                        deviceCard(p)
                        gauges(p)
                        networkCard(p)
                        bottomStats(p)
                    }
                    if let error = model.errorMessage {
                        Text(error).font(.system(size: 12)).foregroundStyle(p.danger)
                    }
                }
                .padding(16)
            }
            .background(PcBackground(palette: p).ignoresSafeArea())
            .navigationDestination(for: MetricRoute.self) { route in
                DetailView(route: route)
            }
            .refreshable { await model.refreshAll() }
        }
    }

    private func header(_ p: PcPalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg.rectangle.fill")
                .font(.system(size: 24))
                .foregroundStyle(p.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("PC Monitor")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(p.textPrimary)
                HStack(spacing: 6) {
                    StatusDot(online: model.online)
                    Text(model.selectedDevice?.name ?? "未绑定设备")
                        .font(.system(size: 11))
                        .foregroundStyle(p.textSecondary)
                }
            }
            Spacer()
            if !model.wsConnected {
                Text("重连中")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(p.warning)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(p.warning.opacity(0.14))
                    .clipShape(Capsule())
            }
            NavigationLink { ProfileView() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(p.textSecondary)
            }
        }
        .padding(.top, 4)
    }

    private func deviceCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(model.selectedDevice?.name ?? "设备")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(p.textPrimary)
                    Spacer()
                    HStack(spacing: 6) {
                        StatusDot(online: model.online)
                        Text(model.online ? "在线" : "离线")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(model.online ? p.normal : p.danger)
                    }
                }
                InfoRow(label: "系统", value: model.selectedDevice?.osCaption ?? model.snapshot?.os.caption ?? "—")
                InfoRow(label: "在线时长", value: Fmt.uptime(model.snapshot?.uptimeSeconds))
                InfoRow(label: "最后更新", value: Fmt.time(model.lastReceived))
                InfoRow(label: "连接状态",
                        value: model.wsConnected ? "实时推送中" : "轮询刷新",
                        valueColor: model.wsConnected ? p.normal : p.warning)
                HStack {
                    Button {
                        model.setLiveActivityEnabled(!model.liveActivityEnabled)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: model.liveActivityEnabled ? "checkmark.circle.fill" : "circle")
                            Text(model.liveActivityEnabled ? "灵动岛已开启 · 点按关闭" : "开启灵动岛实时显示")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .foregroundStyle(model.liveActivityEnabled ? p.accent : p.textSecondary)
                        .background((model.liveActivityEnabled ? p.accent : p.textSecondary).opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
    }

    private func gauges(_ p: PcPalette) -> some View {
        let snap = model.snapshot
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            NavigationLink(value: MetricRoute.cpu) {
                PcCard(padding: 12) {
                    MetricGauge(value: snap?.cpu.usage, caption: "CPU", statusText: level(snap?.cpu.usage, p))
                }
            }.buttonStyle(.plain)
            NavigationLink(value: MetricRoute.memory) {
                PcCard(padding: 12) {
                    MetricGauge(value: snap?.memory.percent, caption: "内存", statusText: level(snap?.memory.percent, p))
                }
            }.buttonStyle(.plain)
            NavigationLink(value: MetricRoute.gpu) {
                PcCard(padding: 12) {
                    MetricGauge(value: snap?.gpu.usable == true ? snap?.gpu.usage : nil,
                                caption: "GPU",
                                statusText: snap?.gpu.usable == true ? "实时" : "不可用")
                }
            }.buttonStyle(.plain)
            NavigationLink(value: MetricRoute.cpu) {
                PcCard(padding: 12) {
                    MetricGauge(value: snap?.cpu.tempC, unit: "℃", caption: "CPU 温度", maxValue: 100,
                                statusText: snap?.cpu.tempC == nil ? "暂无数据" : ((snap?.cpu.tempC ?? 0) > 80 ? "偏高" : "正常"))
                }
            }.buttonStyle(.plain)
        }
    }

    private func level(_ value: Double?, _ p: PcPalette) -> String {
        guard let value else { return "不可用" }
        if value >= 90 { return "偏高" }
        if value >= 70 { return "注意" }
        return "正常"
    }

    private func networkCard(_ p: PcPalette) -> some View {
        let net = model.snapshot?.network
        return PcCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("网络").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.textPrimary)
                    Spacer()
                    Text(net?.primaryInterface ?? (net?.connected == true ? "已连接" : "未连接"))
                        .font(.system(size: 11)).foregroundStyle(p.textSecondary)
                }
                HStack(spacing: 18) {
                    statBlock(p, icon: "arrow.up", title: "上传", value: Fmt.rate(net?.upBps), tint: p.warning)
                    statBlock(p, icon: "arrow.down", title: "下载", value: Fmt.rate(net?.downBps), tint: p.normal)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("延迟").font(.system(size: 11)).foregroundStyle(p.textSecondary)
                        Text(net?.pingMs != nil ? String(format: "%.0f ms", net!.pingMs!) : "—")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(p.textPrimary)
                    }
                }
                Sparkline(points: liveNetPoints(), color: p.accent, height: 58)
            }
        }
    }

    private func statBlock(_ p: PcPalette, icon: String, title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 10)).foregroundStyle(tint)
                Text(title).font(.system(size: 11)).foregroundStyle(p.textSecondary)
            }
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(p.textPrimary)
        }
    }

    private func bottomStats(_ p: PcPalette) -> some View {
        PcCard {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                StatTile(title: "硬盘使用率",
                         value: String(format: "%.1f", model.snapshot?.disks.percent ?? 0), unit: "%",
                         tint: (model.snapshot?.disks.percent ?? 0) > 90 ? p.danger : p.textPrimary)
                StatTile(title: "GPU 温度",
                         value: Fmt.temp(model.snapshot?.gpu.tempC), unit: "℃")
                StatTile(title: "系统运行时间", value: Fmt.uptime(model.snapshot?.uptimeSeconds))
                StatTile(title: "运行进程数",
                         value: "\(model.snapshot?.processCount ?? 0)", unit: "个")
            }
        }
    }

    private var skeleton: some View {
        VStack(spacing: 14) {
            SkeletonBox(height: 150)
            HStack(spacing: 12) { SkeletonBox(height: 160); SkeletonBox(height: 160) }
            HStack(spacing: 12) { SkeletonBox(height: 160); SkeletonBox(height: 160) }
            SkeletonBox(height: 140)
        }
    }

    private func emptyState(_ p: PcPalette) -> some View {
        PcCard {
            VStack(spacing: 10) {
                Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                    .font(.system(size: 34)).foregroundStyle(p.textSecondary)
                Text("还没有在线设备").font(.system(size: 15, weight: .medium)).foregroundStyle(p.textPrimary)
                Text("在「设备」页生成配对码，然后在 Windows 采集端填入即可绑定。")
                    .font(.system(size: 12)).foregroundStyle(p.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
    }

    /// 用当前网络速率累积出一段走势（仅展示本次会话，不做伪造历史）
    private func liveNetPoints() -> [Double] {
        var values = NetTrend.shared.values
        if values.count < 2 { values = [0, 0] }
        return values
            .suffix(40)
            .map { $0 }
    }
}

/// 网络速率走势：由实时快照累积，App 重启后清空，不生成假数据
final class NetTrend {
    static let shared = NetTrend()
    private(set) var values: [Double] = []
    private var lastTs = 0

    func append(down: Double, ts: Int) {
        guard ts != lastTs else { return }
        lastTs = ts
        values.append(down)
        if values.count > 60 { values.removeFirst(values.count - 60) }
    }
}
