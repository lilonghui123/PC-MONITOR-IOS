import SwiftUI

/// 剪贴板同步页：状态、手动同步、设备权限提示、敏感过滤、历史。
/// 设计风格与 PC Monitor 3.0 深色科技风一致（复用 PcCard / PcBackground）。
struct ClipboardView: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var engine: PcClipboardEngine
    @State private var manualText = ""
    @State private var showStopConfirm = false

    init(deviceId: String, deviceName: String) {
        _engine = StateObject(wrappedValue: PcClipboardEngine(
            deviceId: deviceId,
            deviceName: deviceName,
            channel: UnavailableChannel(reason: "iOS 端尚未集成 WebRTC 框架")
        ))
    }

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        ScrollView {
            VStack(spacing: 14) {
                statusCard(p)
                actionCard(p)
                manualCard(p)
                settingsCard(p)
                historyCard(p)
                stopCard(p)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(PcBackground(palette: p).ignoresSafeArea())
        .navigationTitle("剪贴板同步")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { engine.start() }
        .onDisappear { engine.stop() }
        .confirmationDialog("停止剪贴板同步？", isPresented: $showStopConfirm, titleVisibility: .visible) {
            Button("立即停止同步", role: .destructive) { stopNow() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将关闭自动同步并停止本页监听；正文不会留在任何服务器上。")
        }
    }

    // MARK: 状态

    private func statusCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "同步状态", trailing: engine.status.channelReady ? "通道就绪" : "通道未接入")
                HStack(spacing: 8) {
                    StatusDot(online: engine.status.channelReady)
                    Text(engine.status.channelReady ? "P2P 通道就绪，可以同步" : "P2P 通道未接入，同步已暂停")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(engine.status.channelReady ? p.normal : p.warning)
                }
                if let at = engine.status.lastSyncAt {
                    InfoRow(label: "最近同步",
                            value: "\(Self.fmtTime(at)) · \(engine.status.lastDirection.isEmpty ? "—" : engine.status.lastDirection)")
                } else {
                    InfoRow(label: "最近同步", value: "还没有同步记录")
                }
                InfoRow(label: "最近结果", value: engine.status.lastResult,
                        valueColor: engine.status.lastResult.contains("已") ? p.normal : p.textSecondary)
                InfoRow(label: "发送 / 接收", value: "\(engine.status.sent) / \(engine.status.received)")
                InfoRow(label: "抑制回传 / 敏感拦截",
                        value: "\(engine.status.suppressed) / \(engine.status.rejectedSensitive)")
                Text(engine.status.platformNote)
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 手动同步

    private func actionCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "手动同步", trailing: "系统限制时的兜底")
                HStack(spacing: 10) {
                    actionButton(p, title: "立即同步 ⇢ 电脑", tint: p.accent) {
                        _ = engine.syncNow()
                    }
                    actionButton(p, title: "⇠ 从电脑拉取", tint: p.textPrimary) {
                        engine.pullFromPc()
                    }
                }
                Text("iOS 不允许普通 App 在后台持续读取剪贴板。App 在前台时才会检测变化；后台请回到本页点“立即同步”，或用手动粘贴发送。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 手动粘贴发送

    private func manualCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "手动粘贴发送", trailing: "不依赖剪贴板授权")
                TextEditor(text: $manualText)
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(p.cardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        if manualText.isEmpty {
                            Text("在这里粘贴要发送到电脑的文字")
                                .font(.system(size: 12))
                                .foregroundStyle(p.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 12)
                                .allowsHitTesting(false)
                        }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(p.textPrimary)
                HStack {
                    Text("\(manualText.count) 字 · 上限 \(engine.settings.maxLength)")
                        .font(.system(size: 11))
                        .foregroundStyle(p.textSecondary)
                    Spacer()
                    actionButton(p, title: "发送到电脑 ⇢", tint: p.accent, enabled: !manualText.isEmpty) {
                        if engine.sendManual(manualText) { manualText = "" }
                    }
                }
            }
        }
    }

    // MARK: 设置

    private func settingsCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "同步设置", trailing: "设备级授权")
                toggleRow(p, "自动同步", sub: "前台检测到剪贴板变化后同步", value: binding(\.enabled))
                toggleRow(p, "允许同步敏感内容", sub: "默认拦截密码、验证码、私钥等", value: binding(\.allowSensitive))
                toggleRow(p, "记录本地历史", sub: "关闭时不保存正文；开启后仅在本机加密保存", value: binding(\.historyEnabled))

                Divider().overlay(p.border)

                Text("同步方向")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(p.textPrimary)
                Picker("同步方向", selection: binding(\.mode)) {
                    Text("双向自动").tag("auto_both")
                    Text("手机 → 电脑").tag("to_pc")
                    Text("电脑 → 手机").tag("to_mobile")
                    Text("仅手动").tag("manual")
                }
                .pickerStyle(.segmented)

                Text("内容长度上限")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(p.textPrimary)
                Picker("内容长度上限", selection: binding(\.maxLength)) {
                    Text("5K").tag(5000)
                    Text("20K").tag(20000)
                    Text("50K").tag(50000)
                }
                .pickerStyle(.segmented)

                Text("历史保留时长")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(p.textPrimary)
                Picker("历史保留时长", selection: binding(\.historyTtlHours)) {
                    Text("24 小时").tag(24)
                    Text("7 天").tag(168)
                    Text("30 天").tag(720)
                }
                .pickerStyle(.segmented)
            }
        }
    }

    // MARK: 历史

    private func historyCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "剪贴板历史", trailing: engine.settings.historyEnabled ? "\(engine.status.historyCount) 条" : "未开启")
                if !engine.settings.historyEnabled {
                    Text("默认关闭。开启后只在本机加密保存，可随时清空或删除单条。")
                        .font(.system(size: 11))
                        .foregroundStyle(p.textSecondary)
                } else if engine.history.isEmpty {
                    Text("还没有历史记录")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                } else {
                    ForEach(engine.history.prefix(8)) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.preview)
                                    .font(.system(size: 12))
                                    .foregroundStyle(p.textPrimary)
                                    .lineLimit(2)
                                Text("\(Self.fmtTime(entry.at)) · \(entry.direction) · \(entry.length) 字")
                                    .font(.system(size: 10))
                                    .foregroundStyle(p.textSecondary)
                            }
                            Spacer()
                            Button {
                                engine.copyHistory(entry)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12))
                                    .foregroundStyle(p.accent)
                            }
                            Button {
                                engine.deleteHistory(entry)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(p.danger)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button {
                        engine.clearHistory()
                    } label: {
                        Text("清空历史")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.danger)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: 紧急停止

    private func stopCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "紧急停止", trailing: "立即生效")
                Text("关闭自动同步并停止本页监听，同时断开同步会话。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                Button {
                    showStopConfirm = true
                } label: {
                    Text("立即停止同步")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(p.danger)
                        .background(p.danger.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 组件

    private func toggleRow(_ p: PcPalette, _ title: String, sub: String, value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(p.textPrimary)
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
            }
        }
        .tint(p.accent)
    }

    private func actionButton(_ p: PcPalette, title: String, tint: Color, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(enabled ? tint : p.textSecondary)
                .background((enabled ? tint : p.textSecondary).opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<ClipSettings, T>) -> Binding<T> {
        Binding(
            get: { engine.settings[keyPath: keyPath] },
            set: { newValue in
                engine.updateSettings { s in
                    var copy = s
                    copy[keyPath: keyPath] = newValue
                    return copy
                }
            }
        )
    }

    private func stopNow() {
        engine.updateSettings { s in
            var copy = s
            copy.enabled = false
            return copy
        }
        engine.clearHistory()
        engine.stop()
    }

    private static func fmtTime(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f.string(from: d)
    }
}
