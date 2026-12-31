import SwiftUI

struct AlarmsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var onlyUnacked = false

    private var filtered: [Alarm] {
        onlyUnacked ? model.alarms.filter { !$0.ack } : model.alarms
    }

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    header(p)
                    if filtered.isEmpty {
                        PcCard {
                            VStack(spacing: 8) {
                                Image(systemName: "checkmark.shield")
                                    .font(.system(size: 30)).foregroundStyle(p.normal)
                                Text("没有待处理报警")
                                    .font(.system(size: 14, weight: .medium)).foregroundStyle(p.textPrimary)
                                Text("阈值、离线、温度异常都会在这里按等级展示，并同时走 APNs 推送到已授权的 iPhone。")
                                    .font(.system(size: 12)).foregroundStyle(p.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 18)
                        }
                    } else {
                        ForEach(filtered) { alarm in
                            row(alarm, p)
                        }
                    }
                }
                .padding(16)
            }
            .background(PcBackground(palette: p).ignoresSafeArea())
            .navigationTitle("报警")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.loadAlarms() }
        }
    }

    private func header(_ p: PcPalette) -> some View {
        HStack(spacing: 10) {
            Picker("筛选", selection: $onlyUnacked) {
                Text("全部").tag(false)
                Text("未处理").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            Spacer()
            Button {
                Task { await model.ackAll() }
            } label: {
                Text("全部标记已处理")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.accent)
            }
            .disabled(model.alarms.allSatisfy { $0.ack })
        }
    }

    private func row(_ alarm: Alarm, _ p: PcPalette) -> some View {
        let color = Palette.levelColor(alarm.level, p)
        return PcCard(padding: 14) {
            HStack(alignment: .top, spacing: 12) {
                Capsule().fill(color).frame(width: 4)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(alarm.label)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(p.textPrimary)
                        LevelBadge(text: alarm.isCritical ? "严重" : "警告", level: alarm.level)
                        Spacer()
                        if alarm.ack {
                            Text("已处理").font(.system(size: 10)).foregroundStyle(p.textSecondary)
                        }
                    }
                    if let message = alarm.message {
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(p.textSecondary)
                    }
                    HStack(spacing: 10) {
                        Text(alarm.deviceName ?? alarm.deviceId.prefix(8).description)
                        Text(Fmt.time(alarm.createdAt))
                        if let value = alarm.value {
                            Text(String(format: "异常值 %.1f", value))
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                    if !alarm.ack {
                        Button {
                            Task { await model.ack(alarm) }
                        } label: {
                            Text("标记已处理")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .foregroundStyle(p.normal)
                                .background(p.normal.opacity(0.12))
                                .clipShape(Capsule())
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
    }
}
