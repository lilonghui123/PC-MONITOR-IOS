import SwiftUI

struct MonitorHubView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if model.snapshot == nil && model.loading {
                        SkeletonBox(height: 60)
                        SkeletonBox(height: 60)
                        SkeletonBox(height: 60)
                    } else {
                        rows(p)
                    }
                }
                .padding(16)
            }
            .background(PcBackground(palette: p).ignoresSafeArea())
            .navigationTitle("监控")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: MetricRoute.self) { DetailView(route: $0) }
        }
    }

    private func rows(_ p: PcPalette) -> some View {
        let snap = model.snapshot
        return VStack(spacing: 12) {
            ForEach(MetricRoute.allCases, id: \.self) { route in
                NavigationLink(value: route) {
                    PcCard(padding: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: route.icon)
                                .font(.system(size: 18))
                                .foregroundStyle(p.accent)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(route.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(p.textPrimary)
                                Text(subtitle(route, snap))
                                    .font(.system(size: 12))
                                    .foregroundStyle(p.textSecondary)
                            }
                            Spacer()
                            Text(value(route, snap))
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(p.textPrimary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12))
                                .foregroundStyle(p.textSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func subtitle(_ route: MetricRoute, _ snap: Snapshot?) -> String {
        switch route {
        case .cpu:
            return snap?.cpu.model.map { "\($0) · \(snap?.cpu.logicalCores ?? 0) 线程" } ?? "处理器"
        case .memory:
            return "已用 \(Fmt.bytes(snap?.memory.used)) / 共 \(Fmt.bytes(snap?.memory.total))"
        case .gpu:
            return snap?.gpu.name ?? (snap?.gpu.usable == true ? "显卡" : "未检测到独显")
        case .disk:
            let count = snap?.disks.partitions.count ?? 0
            return "\(count) 个分区"
        case .network:
            return snap?.network.primaryInterface ?? "网络接口"
        case .processes:
            return "共 \(snap?.processCount ?? 0) 个进程（只读）"
        }
    }

    private func value(_ route: MetricRoute, _ snap: Snapshot?) -> String {
        switch route {
        case .cpu: return "\(Fmt.pct(snap?.cpu.usage))%"
        case .memory: return "\(Fmt.pct(snap?.memory.percent))%"
        case .gpu: return snap?.gpu.usable == true ? "\(Fmt.pct(snap?.gpu.usage))%" : "—"
        case .disk: return "\(Fmt.pct(snap?.disks.percent))%"
        case .network: return Fmt.rate(snap?.network.downBps)
        case .processes: return "\(snap?.processCount ?? 0)"
        }
    }
}
