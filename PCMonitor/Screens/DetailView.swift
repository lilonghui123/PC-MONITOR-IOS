import SwiftUI

struct DetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    let route: MetricRoute

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        ScrollView {
            VStack(spacing: 14) {
                switch route {
                case .cpu: cpuSection(p)
                case .memory: memorySection(p)
                case .gpu: gpuSection(p)
                case .disk: diskSection(p)
                case .network: networkSection(p)
                case .processes: processesSection(p)
                }
            }
            .padding(16)
        }
        .background(PcBackground(palette: p).ignoresSafeArea())
        .navigationTitle(route.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let metric = route.historyMetric {
                await model.loadHistory(metric: metric, minutes: 30, points: 90)
            }
        }
    }

    // MARK: 历史图

    private func historyCard(_ p: PcPalette, metric: String, tint: Color? = nil, title: String = "近 30 分钟") -> some View {
        let points = model.history[metric]?.compactMap { $0.value } ?? []
        return PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: title, trailing: points.isEmpty ? nil : "\(points.count) 个采样点")
                if model.historyLoading && points.isEmpty {
                    SkeletonBox(height: 90)
                } else if points.isEmpty {
                    Text("暂无历史数据")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 90)
                } else {
                    Sparkline(points: points, color: tint ?? p.accent, height: 92)
                }
            }
        }
    }

    // MARK: CPU

    private func cpuSection(_ p: PcPalette) -> some View {
        let cpu = model.snapshot?.cpu
        let maxValue = model.history["cpu"]?.compactMap { $0.value }.max() ?? cpu?.usage
        return Group {
            PcCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(cpu?.model ?? "未知处理器")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(p.textPrimary)
                    InfoRow(label: "物理核心", value: "\(cpu?.physicalCores ?? 0) 核")
                    InfoRow(label: "逻辑线程", value: "\(cpu?.logicalCores ?? 0) 线程")
                    InfoRow(label: "当前频率", value: Fmt.hz(cpu?.freqMhz))
                    InfoRow(label: "总体使用率", value: "\(Fmt.pct(cpu?.usage))%",
                            valueColor: (cpu?.usage ?? 0) >= 90 ? p.danger : p.textPrimary)
                    InfoRow(label: "CPU 温度",
                            value: cpu?.tempC != nil ? "\(Fmt.temp(cpu?.tempC))℃" : "不可用")
                    if let source = cpu?.tempSource {
                        InfoRow(label: "温度来源", value: source)
                    }
                    InfoRow(label: "窗口内最高", value: maxValue != nil ? "\(Fmt.pct(maxValue))%" : "—")
                }
            }
            if let cores = cpu?.perCore, !cores.isEmpty {
                PcCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "各核心使用率", trailing: "\(cores.count) 核")
                        ForEach(Array(cores.enumerated()), id: \.offset) { idx, value in
                            HStack(spacing: 8) {
                                Text("C\(idx)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(p.textSecondary)
                                    .frame(width: 26, alignment: .leading)
                                UsageBar(percent: value, tint: value >= 90 ? p.danger : (value >= 70 ? p.warning : p.accent))
                                Text("\(Fmt.pct(value))%")
                                    .font(.system(size: 11, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(p.textPrimary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            historyCard(p, metric: "cpu", title: "CPU 使用率趋势")
        }
    }

    // MARK: 内存

    private func memorySection(_ p: PcPalette) -> some View {
        let mem = model.snapshot?.memory
        let top = (model.snapshot?.processes ?? []).sorted { $0.mem > $1.mem }.prefix(5)
        return Group {
            PcCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "内存总览", trailing: "\(Fmt.pct(mem?.percent))%")
                    UsageBar(percent: mem?.percent ?? 0, height: 10)
                    InfoRow(label: "总内存", value: Fmt.bytes(mem?.total))
                    InfoRow(label: "已用内存", value: Fmt.bytes(mem?.used))
                    InfoRow(label: "可用内存", value: Fmt.bytes(mem?.available))
                    if (mem?.swapTotal ?? 0) > 0 {
                        InfoRow(label: "交换分区", value: "\(Fmt.bytes(mem?.swapUsed)) / \(Fmt.bytes(mem?.swapTotal))")
                    }
                }
            }
            historyCard(p, metric: "mem", tint: p.normal, title: "内存使用趋势")
            PcCard {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "内存占用最高的进程")
                    if top.isEmpty {
                        Text("暂无进程数据").font(.system(size: 12)).foregroundStyle(p.textSecondary)
                    } else {
                        ForEach(top) { proc in
                            HStack {
                                Text(proc.name)
                                    .font(.system(size: 13))
                                    .foregroundStyle(p.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(Fmt.bytes(proc.mem))
                                    .font(.system(size: 12, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(p.textSecondary)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: GPU

    private func gpuSection(_ p: PcPalette) -> some View {
        let gpu = model.snapshot?.gpu
        return Group {
            if gpu?.usable != true {
                PcCard {
                    VStack(spacing: 8) {
                        Image(systemName: "display.trianglebadge.exclamationmark")
                            .font(.system(size: 30)).foregroundStyle(p.textSecondary)
                        Text("未检测到可用的 GPU 指标")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(p.textPrimary)
                        Text("采集端会尝试读取显卡驱动计数器，集显或缺少驱动时部分字段为不可用。")
                            .font(.system(size: 12)).foregroundStyle(p.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                }
            } else {
                PcCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(gpu?.name ?? "显卡").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.textPrimary)
                        MetricGauge(value: gpu?.usage, caption: "GPU 使用率")
                        InfoRow(label: "GPU 温度", value: gpu?.tempC != nil ? "\(Fmt.temp(gpu?.tempC))℃" : "不可用")
                        InfoRow(label: "显存总量", value: Fmt.bytes(gpu?.vramTotal))
                        InfoRow(label: "已用显存", value: Fmt.bytes(gpu?.vramUsed))
                        InfoRow(label: "显存使用率", value: "\(Fmt.pct(gpu?.vramPercent))%")
                        if let power = gpu?.powerW {
                            InfoRow(label: "GPU 功耗", value: String(format: "%.0f W", power))
                        }
                        if let fan = gpu?.fanPercent {
                            InfoRow(label: "风扇转速", value: "\(Int(fan))%")
                        }
                        if let driver = gpu?.driverVersion {
                            InfoRow(label: "驱动版本", value: driver)
                        }
                        if gpu?.vramEstimated == true {
                            InfoRow(label: "显存来源", value: "注册表估算", valueColor: p.warning)
                        }
                    }
                }
                historyCard(p, metric: "gpu", tint: p.warning, title: "GPU 使用率趋势")
            }
        }
    }

    // MARK: 硬盘

    private func diskSection(_ p: PcPalette) -> some View {
        let disk = model.snapshot?.disks
        return Group {
            PcCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "容量总览", trailing: "\(Fmt.pct(disk?.percent))%")
                    InfoRow(label: "总容量", value: Fmt.bytes(disk?.total))
                    InfoRow(label: "已用空间", value: Fmt.bytes(disk?.used))
                    let free = (disk?.total ?? 0) - (disk?.used ?? 0)
                    InfoRow(label: "剩余空间", value: Fmt.bytes(free),
                            valueColor: (disk?.minFreePercent ?? 100) < 10 ? p.danger : p.textPrimary)
                    UsageBar(percent: disk?.percent ?? 0, height: 10)
                }
            }
            PcCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "各分区使用率")
                    ForEach(disk?.partitions ?? []) { part in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(part.mountpoint ?? part.name ?? "分区")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(p.textPrimary)
                                Spacer()
                                Text("\(Fmt.bytes(part.used)) / \(Fmt.bytes(part.total))")
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(p.textSecondary)
                            }
                            UsageBar(percent: part.percent ?? 0,
                                     tint: (part.percent ?? 0) >= 90 ? p.danger : p.accent,
                                     height: 7)
                        }
                        if part.id != (disk?.partitions.last?.id ?? "") { Divider().overlay(p.border) }
                    }
                }
            }
            if let physical = disk?.physical, !physical.isEmpty {
                PcCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "物理硬盘 / SMART")
                        ForEach(Array(physical.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.model ?? "未知型号")
                                    .font(.system(size: 13, weight: .medium)).foregroundStyle(p.textPrimary)
                                HStack(spacing: 10) {
                                    Text(item.mediaType ?? "—")
                                    Text(Fmt.bytes(item.size))
                                    if let health = item.health { Text("健康：\(health)") }
                                    if let t = item.smartTempC { Text("\(Int(t))℃") }
                                }
                                .font(.system(size: 11))
                                .foregroundStyle(p.textSecondary)
                            }
                        }
                    }
                }
            }
            historyCard(p, metric: "disk_free", tint: p.danger, title: "剩余空间趋势（%）")
        }
    }

    // MARK: 网络

    private func networkSection(_ p: PcPalette) -> some View {
        let net = model.snapshot?.network
        return Group {
            PcCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "实时流量",
                                trailing: net?.connected == true ? "已连接" : "未连接")
                    HStack(spacing: 22) {
                        StatTile(title: "上传", value: Fmt.rate(net?.upBps), tint: p.warning)
                        StatTile(title: "下载", value: Fmt.rate(net?.downBps), tint: p.normal)
                    }
                    InfoRow(label: "网络延迟", value: net?.pingMs != nil ? String(format: "%.0f ms", net!.pingMs!) : "—")
                    InfoRow(label: "主接口", value: net?.primaryInterface ?? "—")
                    InfoRow(label: "今日上传", value: Fmt.bytes(net?.upTotalToday))
                    InfoRow(label: "今日下载", value: Fmt.bytes(net?.downTotalToday))
                }
            }
            historyCard(p, metric: "up", tint: p.warning, title: "上传速率趋势")
            if let interfaces = net?.interfaces, !interfaces.isEmpty {
                PcCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "网卡")
                        ForEach(interfaces) { nic in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(nic.name).font(.system(size: 13, weight: .medium)).foregroundStyle(p.textPrimary)
                                    Text(nic.isUp == true ? "已连接" : "未连接")
                                        .font(.system(size: 11)).foregroundStyle(p.textSecondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("↑ \(Fmt.rate(nic.upBps))")
                                    Text("↓ \(Fmt.rate(nic.downBps))")
                                }
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(p.textSecondary)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 进程

    private func processesSection(_ p: PcPalette) -> some View {
        let processes = (model.snapshot?.processes ?? []).sorted { $0.cpu > $1.cpu }
        return PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "进程列表（只读）",
                             trailing: "共 \(model.snapshot?.processCount ?? processes.count) 个")
                if processes.isEmpty {
                    Text("采集端未上报进程数据").font(.system(size: 12)).foregroundStyle(p.textSecondary)
                } else {
                    HStack {
                        Text("进程").frame(maxWidth: .infinity, alignment: .leading)
                        Text("PID").frame(width: 58, alignment: .trailing)
                        Text("CPU").frame(width: 50, alignment: .trailing)
                        Text("内存").frame(width: 66, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(p.textSecondary)
                    Divider().overlay(p.border)
                    ForEach(processes.prefix(40)) { proc in
                        HStack(spacing: 4) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(proc.name).font(.system(size: 12)).foregroundStyle(p.textPrimary).lineLimit(1)
                                if let status = proc.status {
                                    Text(status).font(.system(size: 9)).foregroundStyle(p.textSecondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(proc.pid)")
                                .frame(width: 58, alignment: .trailing)
                            Text(String(format: "%.1f", proc.cpu))
                                .frame(width: 50, alignment: .trailing)
                                .foregroundStyle(proc.cpu >= 50 ? p.warning : p.textPrimary)
                            Text(Fmt.bytes(proc.mem))
                                .frame(width: 66, alignment: .trailing)
                        }
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .padding(.vertical, 2)
                    }
                    Text("出于安全考虑，App 默认只读查看，不提供结束进程等操作。")
                        .font(.system(size: 11))
                        .foregroundStyle(p.textSecondary)
                        .padding(.top, 4)
                }
            }
        }
    }
}
