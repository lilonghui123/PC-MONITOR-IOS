import SwiftUI

// MARK: - 远程控制（3.0）

struct RemoteControlView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    @State private var volume: Double = 0
    @State private var muted = false
    @State private var deviceName = "-"
    @State private var audioAvailable = true
    @State private var devices: [AudioDeviceInfo] = []
    @State private var displays: [ScreenDisplayInfo] = []
    @State private var displayIndex = 0
    @State private var screenRunning = false
    @State private var screenPower: ScreenPowerStatus?
    @State private var screenPowerBusy = false
    @State private var busy = false
    @State private var message: String?
    @State private var pendingPower: String?

    private let api = APIClient.shared

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    audioCard(p)
                    screenCard(p)
                    screenPowerCard(p)
                    clipboardCard(p)
                    powerCard(p)
                    noteCard(p)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(PcBackground(palette: p).ignoresSafeArea())
            .navigationTitle("远程控制")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if busy { ProgressView() }
                    else if let message {
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .task { await reload() }
            .confirmationDialog("确认操作", isPresented: Binding(
                get: { pendingPower != nil },
                set: { if !$0 { pendingPower = nil } }
            ), titleVisibility: .visible) {
                Button("确定", role: .destructive) {
                    if let action = pendingPower { Task { await runPower(action) } }
                    pendingPower = nil
                }
                Button("取消", role: .cancel) { pendingPower = nil }
            } message: {
                Text(powerConfirmText)
            }
        }
    }

    private var powerConfirmText: String {
        switch pendingPower {
        case "shutdown": return "将关闭 \(deviceLabel)，此操作不可撤销。"
        case "restart": return "将重启 \(deviceLabel)，未保存的工作会丢失。"
        case "sleep": return "将让 \(deviceLabel) 进入睡眠。"
        case "lock": return "将锁定 \(deviceLabel) 的屏幕。"
        default: return ""
        }
    }

    private var deviceLabel: String {
        model.selectedDevice?.name ?? "目标电脑"
    }

    // MARK: 卡片

    private func audioCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "音频", trailing: audioAvailable ? "真实设备" : "不支持")
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(volume))%")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(muted ? p.warning : p.accent)
                    Spacer()
                    Text(muted ? "已静音" : deviceName)
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                        .lineLimit(1)
                }
                Slider(value: $volume, in: 0...100, step: 1) { editing in
                    if !editing { Task { await setVolume(Int(volume)) } }
                }
                .tint(p.accent)
                .disabled(!audioAvailable)

                HStack(spacing: 10) {
                    button(p, title: "-5") { Task { await nudge(-5) } }
                    button(p, title: "+5") { Task { await nudge(5) } }
                    button(p, title: muted ? "取消静音" : "静音", tint: p.warning) {
                        Task { await setMute(!muted) }
                    }
                }

                if !devices.isEmpty {
                    Divider().overlay(p.border)
                    ForEach(devices) { dev in
                        Button {
                            Task { await switchOutput(dev.id) }
                        } label: {
                            HStack {
                                Image(systemName: dev.isDefault ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(dev.isDefault ? p.normal : p.textSecondary)
                                Text(dev.name)
                                    .font(.system(size: 13))
                                    .foregroundStyle(p.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func screenCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "远程桌面", trailing: screenRunning ? "会话进行中" : "未开始")
                ForEach(displays) { d in
                    Button {
                        displayIndex = d.index
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: displayIndex == d.index ? "inset.rectangle.fill" : "rectangle")
                                .foregroundStyle(displayIndex == d.index ? p.accent : p.textSecondary)
                            Text("屏\(d.index + 1) \(d.width)x\(d.height)\(d.primary ? " · 主屏" : "")")
                                .font(.system(size: 13))
                                .foregroundStyle(p.textPrimary)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 10) {
                    button(p, title: screenRunning ? "停止" : "开始", tint: screenRunning ? p.warning : p.accent) {
                        Task { await toggleScreen() }
                    }
                }
                Text("iOS 端点开始后在电脑端确认授权；画面帧渲染通道尚未在 iPhone 真机验证（本仓库仅提供信令与命令通道）。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
            }
        }
    }

    private var screenPowerTrailing: String {
        guard let sp = screenPower else { return "未读取" }
        return sp.power == "off" ? "已息屏" : "亮屏中"
    }

    private func screenPowerCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "屏幕息屏", trailing: screenPowerTrailing)
                HStack(spacing: 10) {
                    button(p, title: screenPowerBusy ? "执行中…" : "息屏", tint: p.warning) {
                        Task { await runScreenPower("off") }
                    }
                    button(p, title: "亮屏", tint: p.accent) {
                        Task { await runScreenPower("on") }
                    }
                }
                if let sp = screenPower {
                    InfoRow(label: "显示器", value: "\(sp.monitorCount) 台")
                    InfoRow(label: "当前状态", value: sp.power == "off" ? "已息屏" : "亮屏",
                            valueColor: sp.power == "off" ? p.warning : p.normal)
                    if let last = sp.lastAction, !last.isEmpty {
                        InfoRow(label: "最近动作", value: last)
                    }
                    if let note = sp.wakeNote, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(p.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("息屏/亮屏直接由电脑采集端执行，立即生效；显示器深度待机后若未点亮，动一下电脑键鼠即可。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func powerCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "电源", trailing: deviceLabel)
                HStack(spacing: 10) {
                    button(p, title: "关机", tint: p.danger) { pendingPower = "shutdown" }
                    button(p, title: "重启", tint: p.warning) { pendingPower = "restart" }
                }
                HStack(spacing: 10) {
                    button(p, title: "睡眠") { pendingPower = "sleep" }
                    button(p, title: "锁屏") { pendingPower = "lock" }
                }
                Text("所有电源操作需要二次确认，并写入电脑端审计日志。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
            }
        }
    }

    private func clipboardCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "剪贴板同步", trailing: "P2P DataChannel")
                Text("在电脑与 iPhone 之间同步纯文本。前台才检测剪贴板变化，读取时遵守系统粘贴提示；敏感内容默认拦截，正文不经过云端。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                NavigationLink {
                    ClipboardView(deviceId: model.effectiveDeviceId ?? "", deviceName: deviceLabel)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.on.clipboard")
                        Text("打开剪贴板同步")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(p.accent)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .background(p.accent.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func noteCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "状态")
                InfoRow(label: "设备", value: deviceLabel)
                InfoRow(label: "WebSocket", value: model.wsConnected ? "已连接" : "断开",
                        valueColor: model.wsConnected ? p.normal : p.warning)
                InfoRow(label: "音频输出", value: deviceName)
                if let message {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
    }

    // MARK: 按钮

    private func button(_ p: PcPalette, title: String, tint: Color? = nil,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .foregroundStyle(tint ?? p.accent)
                .background((tint ?? p.accent).opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 操作

    private func reload() async {
        guard let id = model.effectiveDeviceId else { return }
        await loadAudio(id)
        await loadScreenPower(id)
        do {
            let info = try await api.screenInfo(deviceId: id)
            displays = info.displays
            if let primary = info.displays.first(where: { $0.primary }) { displayIndex = primary.index }
            else { displayIndex = info.displays.first?.index ?? 0 }
        } catch {
            message = "显示器信息：\(error.localizedDescription)"
        }
    }

    private func loadAudio(_ id: String) async {
        do {
            let status = try await api.audioStatus(deviceId: id)
            volume = status.volume ?? 0
            muted = status.muted ?? false
            deviceName = status.deviceName ?? "-"
            audioAvailable = status.available ?? true
            if let error = status.error { message = error }
            let list = try await api.audioDevices(deviceId: id)
            devices = list.devices
        } catch {
            audioAvailable = false
            message = error.localizedDescription
        }
    }

    private func withBusy(_ work: @escaping () async throws -> String?) async {
        busy = true
        defer { busy = false }
        do {
            message = try await work()
            if let id = model.effectiveDeviceId { await loadAudio(id) }
        } catch {
            message = error.localizedDescription
        }
    }

    private func setVolume(_ value: Int) async {
        guard let id = model.effectiveDeviceId else { return }
        await withBusy { [volume] in
            _ = try await api.setVolume(deviceId: id, volume: value)
            return "音量 \(value)%"
        }
        volume = Double(value)
    }

    private func nudge(_ delta: Int) async {
        let target = max(0, min(100, Int(volume) + delta))
        await setVolume(target)
    }

    private func setMute(_ value: Bool) async {
        guard let id = model.effectiveDeviceId else { return }
        await withBusy {
            _ = try await api.setMute(deviceId: id, muted: value)
            return value ? "已静音" : "已取消静音"
        }
        muted = value
    }

    private func switchOutput(_ devId: String) async {
        guard let id = model.effectiveDeviceId else { return }
        await withBusy {
            _ = try await api.setAudioOutputDevice(deviceId: id, audioDeviceId: devId)
            return "已切换输出设备"
        }
    }

    private func toggleScreen() async {
        guard let id = model.effectiveDeviceId else { return }
        if screenRunning {
            await withBusy {
                _ = try await api.screenStop(deviceId: id)
                return "会话已停止"
            }
            screenRunning = false
        } else {
            await withBusy {
                _ = try await api.screenStart(deviceId: id, displayIndex: displayIndex)
                return "已请求授权，请在电脑上确认"
            }
            screenRunning = true
        }
    }

    private func runPower(_ action: String) async {
        guard let id = model.effectiveDeviceId else { return }
        await withBusy {
            _ = try await api.powerAction(deviceId: id, action: action, confirm: true)
            return "已执行 \(action)"
        }
    }

    private func loadScreenPower(_ id: String) async {
        do {
            screenPower = try await api.screenPowerStatus(deviceId: id)
        } catch {
            screenPower = nil
            message = "屏幕电源：\(error.localizedDescription)"
        }
    }

    private func runScreenPower(_ action: String) async {
        guard let id = model.effectiveDeviceId else { return }
        screenPowerBusy = true
        defer { screenPowerBusy = false }
        do {
            _ = try await api.screenPowerAction(deviceId: id, action: action)
            message = action == "off" ? "已发送息屏指令" : "已发送亮屏指令"
            await loadScreenPower(id)
        } catch {
            message = error.localizedDescription
        }
    }
}

