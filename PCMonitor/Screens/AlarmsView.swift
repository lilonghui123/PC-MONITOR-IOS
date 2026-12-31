import SwiftUI

struct AlarmsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var onlyUnacked = false
    @State private var pendingDelete: Alarm?
    @State private var showClearConfirm = false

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
            .alert("删除这条报警？", isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )) {
                Button("取消", role: .cancel) { pendingDelete = nil }
                Button("删除", role: .destructive) {
                    if let target = pendingDelete {
                        pendingDelete = nil
                        Task { await model.deleteAlarm(target) }
                    }
                }
            } message: {
                Text(pendingDelete?.label ?? "")
            }
            .confirmationDialog("清空全部报警记录？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("全部删除", role: .destructive) {
                    Task { await model.deleteAllAlarms() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将从服务端数据库中彻底删除，不只是标记已处理。")
            }
        }
    }

    private func header(_ p: PcPalette) -> some View {
        HStack(spacing: 10) {
            Picker("筛选", selection: $onlyUnacked) {
                Text("全部").tag(false)
                Text("未处理").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 160)
            Spacer()
            Button {
                Task { await model.ackAll() }
            } label: {
                Text("全部已处理")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.accent)
            }
            .disabled(model.alarms.allSatisfy { $0.ack })
            if !model.alarms.isEmpty {
                Button {
                    showClearConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14))
                        .foregroundStyle(p.danger)
                        .padding(6)
                        .background(p.danger.opacity(0.1))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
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
                        Button {
                            pendingDelete = alarm
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(p.textSecondary)
                                .frame(width: 24, height: 24)
                                .background(p.cardElevated)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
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
