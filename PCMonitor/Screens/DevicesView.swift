import SwiftUI

struct DevicesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var showPairing = false
    @State private var pairCode: PairCodeResponse?
    @State private var pairError: String?

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(model.devices) { device in
                        card(device, p)
                    }
                    if model.devices.isEmpty {
                        PcCard {
                            VStack(spacing: 10) {
                                Image(systemName: "plus.desktopcomputer")
                                    .font(.system(size: 32)).foregroundStyle(p.textSecondary)
                                Text("还没有绑定的电脑")
                                    .font(.system(size: 15, weight: .medium)).foregroundStyle(p.textPrimary)
                                Text("生成配对码，在 Windows Agent 里填写即可绑定。")
                                    .font(.system(size: 12)).foregroundStyle(p.textSecondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 20)
                        }
                    }
                    Button {
                        showPairing = true
                        pairError = nil
                        pairCode = nil
                        Task {
                            do { pairCode = try await APIClient.shared.pairingCode() }
                            catch { pairError = error.localizedDescription }
                        }
                    } label: {
                        Label("添加电脑（生成配对码）", systemImage: "plus.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(p.accent)
                            .background(p.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.accent.opacity(0.4), lineWidth: 1))
                    }
                }
                .padding(16)
            }
            .background(PcBackground(palette: p).ignoresSafeArea())
            .navigationTitle("设备")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.refreshAll() }
            .sheet(isPresented: $showPairing) { pairingSheet(p) }
        }
    }

    private func card(_ device: DeviceCard, _ p: PcPalette) -> some View {
        let selected = device.id == model.effectiveDeviceId
        return Button {
            model.selectDevice(device.id)
        } label: {
            PcCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "desktopcomputer")
                            .foregroundStyle(device.online ? p.accent : p.textSecondary)
                        Text(device.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(p.textPrimary)
                        if selected {
                            Text("当前")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .foregroundStyle(p.accent)
                                .background(p.accent.opacity(0.14))
                                .clipShape(Capsule())
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            StatusDot(online: device.online)
                            Text(device.online ? "在线" : "离线")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(device.online ? p.normal : p.danger)
                        }
                    }
                    InfoRow(label: "系统", value: device.osCaption ?? "—")
                    InfoRow(label: "最后在线", value: Fmt.time(device.lastSeen))
                    HStack(spacing: 18) {
                        StatTile(title: "CPU", value: Fmt.pct(device.summary?.cpu), unit: "%")
                        StatTile(title: "内存", value: Fmt.pct(device.summary?.mem), unit: "%",
                                 tint: (device.summary?.mem ?? 0) >= 90 ? p.danger : p.textPrimary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func pairingSheet(_ p: PcPalette) -> some View {
        VStack(spacing: 18) {
            Capsule().fill(p.border).frame(width: 44, height: 4).padding(.top, 8)
            Text("添加电脑")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(p.textPrimary)
            if let code = pairCode {
                VStack(spacing: 10) {
                    Text(code.code)
                        .font(.system(size: 34, weight: .bold, design: .monospaced))
                        .foregroundStyle(p.accent)
                        .textSelection(.enabled)
                    Text("\(code.expiresAt) 到期")
                        .font(.system(size: 11)).foregroundStyle(p.textSecondary)
                }
                .padding(.vertical, 10)
                Text("在 Windows 采集端运行 PCMonitorAgent.exe，填入配对码与服务端地址即可绑定；绑定后所有手机端共享同一台电脑的数据。")
                    .font(.system(size: 12)).foregroundStyle(p.textSecondary)
                    .multilineTextAlignment(.center)
            } else if let pairError {
                Text(pairError).font(.system(size: 12)).foregroundStyle(p.danger)
            } else {
                ProgressView().tint(p.accent).padding(.vertical, 20)
            }
            Button("关闭") { showPairing = false }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(p.accent)
            Spacer()
        }
        .padding(20)
        .presentationDetents([.height(320)])
        .background(p.background)
    }
}
