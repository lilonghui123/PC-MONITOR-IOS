import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var laManager = LiveActivityManager.shared

    @State private var showServer = false
    @State private var serverDraft = SettingsStore.shared.serverURL
    @State private var showRules = false
    @State private var showPushInfo = false
    @State private var autoLogin = SettingsStore.shared.autoLoginEnabled
    @State private var hasCreds = SettingsStore.shared.hasSavedCredentials

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    account(p)
                    serverCard(p)
                    appearance(p)
                    liveActivityCard(p)
                    security(p)
                    pushCard(p)
                    rulesCard(p)
                    about(p)
                    Button {
                        model.logout()
                    } label: {
                        Text("退出登录")
                            .font(.system(size: 15, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .foregroundStyle(p.danger)
                            .background(p.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding(16)
            }
            .background(PcBackground(palette: p).ignoresSafeArea())
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                model.pushStatus = try? await APIClient.shared.pushStatus()
            }
            .sheet(isPresented: $showRules) { RulesSheet() }
            .sheet(isPresented: $showPushInfo) { pushSheet(p) }
        }
    }

    private func account(_ p: PcPalette) -> some View {
        PcCard {
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(p.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.user?.displayName ?? SettingsStore.shared.displayName ?? "已登录")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(p.textPrimary)
                    Text("@" + (model.user?.username ?? "demo"))
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(model.devices.count)")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(p.textPrimary)
                    Text("台设备").font(.system(size: 11)).foregroundStyle(p.textSecondary)
                }
            }
        }
    }

    private func serverCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "服务器")
                Button {
                    showServer.toggle()
                } label: {
                    InfoRow(label: "服务端地址", value: model.serverURL, valueColor: p.accent)
                }
                if showServer {
                    TextField("https://pc3.3332626.xyz", text: $serverDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(size: 13))
                        .padding(10)
                        .background(p.cardElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(p.textPrimary)
                    Button("保存并重新连接") {
                        model.setServerURL(serverDraft)
                        showServer = false
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(p.accent)
                }
                InfoRow(label: "WebSocket", value: model.wsConnected ? "已连接" : "未连接",
                        valueColor: model.wsConnected ? p.normal : p.warning)
            }
        }
    }

    private func appearance(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "外观")
                Picker("主题", selection: Binding(
                    get: { model.themeMode },
                    set: { model.setTheme($0) }
                )) {
                    ForEach(AppThemeMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private func security(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "安全")
                Toggle(isOn: Binding(
                    get: { model.faceIDEnabled },
                    set: { model.setFaceID($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Biometrics.label) 解锁")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(p.textPrimary)
                        Text(Biometrics.available ? "启动与回到前台时验证身份" : "本机未录入生物识别，设置后仍需密码")
                            .font(.system(size: 11))
                            .foregroundStyle(p.textSecondary)
                    }
                }
                .tint(p.accent)
                Toggle(isOn: $autoLogin) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动登录")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(p.textPrimary)
                        Text(hasCreds ? "已保存账号密码（Keychain），冷启动免登录"
                                     : "还没保存账号密码，退出登录后需重新输入")
                            .font(.system(size: 11))
                            .foregroundStyle(p.textSecondary)
                    }
                }
                .tint(p.accent)
                .onChange(of: autoLogin) { _, enabled in
                    model.setAutoLogin(enabled)
                    hasCreds = SettingsStore.shared.hasSavedCredentials
                }
                InfoRow(label: "登录令牌", value: "Keychain 存储（访问令牌 + 刷新令牌）")
            }
        }
    }

    private func pushCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "异常推送")
                InfoRow(label: "APNs 状态",
                        value: model.pushStatus?.enabled == true ? "已启用" : "服务端未配置密钥",
                        valueColor: model.pushStatus?.enabled == true ? p.normal : p.warning)
                InfoRow(label: "环境", value: model.pushStatus?.environment ?? "—")
                InfoRow(label: "本账号 token", value: "\(model.pushStatus?.iosTokens ?? 0) 个")
                Button("查看推送说明") { showPushInfo = true }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.accent)
            }
        }
    }

    private func rulesCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "报警阈值", trailing: model.effectiveDeviceId == nil ? nil : "可修改")
                InfoRow(label: "CPU 使用率", value: "≥ \(Fmt.pct(model.rules?.cpuUsage))%")
                InfoRow(label: "内存使用率", value: "≥ \(Fmt.pct(model.rules?.memUsage))%")
                InfoRow(label: "CPU 温度", value: "≥ \(Fmt.pct(model.rules?.cpuTemp))℃")
                InfoRow(label: "硬盘剩余", value: "≤ \(Fmt.pct(model.rules?.diskFreePercent))%")
                Button("编辑阈值") { showRules = true }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.accent)
                    .disabled(model.effectiveDeviceId == nil)
            }
        }
    }

    private func liveActivityCard(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "灵动岛 / 实时活动", trailing: model.liveActivityEnabled ? "已开启" : "已关闭")
                Toggle("在灵动岛显示电脑状态", isOn: Binding(
                    get: { model.liveActivityEnabled },
                    set: { model.setLiveActivityEnabled($0) }
                ))
                .tint(p.accent)
                .foregroundStyle(p.textPrimary)
                Text("上滑退出 App 或锁屏后：灵动岛左侧显示状态波形图标，右侧显示 CPU 温度；长按展开可看 CPU / 内存占用、上下行网速与报警数。锁屏也会同步显示一张监控卡片。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                InfoRow(label: "运行状态", value: laManager.lastStatus)
                if let err = laManager.lastError {
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(p.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("立即开启 / 刷新灵动岛") {
                    Task {
                        model.setLiveActivityEnabled(true)
                        await model.refreshLiveActivityNow()
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(p.accent)
            }
        }
    }

    private func about(_ p: PcPalette) -> some View {
        PcCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "关于")
                InfoRow(label: "App 版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0")
                InfoRow(label: "平台", value: "iOS · SwiftUI")
                InfoRow(label: "数据来源", value: "Windows Agent 真实硬件采集")
                InfoRow(label: "Bundle ID", value: Bundle.main.bundleIdentifier ?? "com.pcmonitor.app")
            }
        }
    }

    private func pushSheet(_ p: PcPalette) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("APNs 推送说明")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(p.textPrimary)
            Text("1. 服务端需配置 Apple 的 .p8 密钥（AuthKey_XXX.p8）、Key ID、Team ID 与 Bundle ID，并设置 PM_APNS_ENABLED=1。\n\n2. 首次登录 App 会请求通知权限，系统回调的 device token 自动上报到 /api/push/register。\n\n3. 报警产生时服务端通过 HTTP/2 直连 api.push.apple.com 下发，横幅标题为「设备 · 报警类型」。\n\n4. Xcode 直接运行时使用 sandbox 环境，TestFlight / App Store 使用 production，需要与服务端 PM_APNS_ENV 对齐。")
                .font(.system(size: 13))
                .foregroundStyle(p.textSecondary)
            Spacer()
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .background(p.background)
    }
}

/// 阈值编辑：改完立即 PATCH 到服务端并下发到采集端
struct RulesSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var cpu: Double = 90
    @State private var mem: Double = 90
    @State private var cpuTemp: Double = 85
    @State private var diskFree: Double = 10
    @State private var enabled = true

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Toggle("启用报警规则", isOn: $enabled)
                        .tint(p.accent)
                        .foregroundStyle(p.textPrimary)
                    slider("CPU 使用率", value: $cpu, range: 50...100, unit: "%")
                    slider("内存使用率", value: $mem, range: 50...100, unit: "%")
                    slider("CPU 温度", value: $cpuTemp, range: 60...100, unit: "℃")
                    slider("硬盘剩余空间", value: $diskFree, range: 1...30, unit: "%")
                }
                .padding(18)
            }
            .background(PcBackground(palette: p).ignoresSafeArea())
            .navigationTitle("报警阈值")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task {
                            await model.updateRules(RulesPatch(cpuUsage: cpu, memUsage: mem,
                                                               cpuTemp: cpuTemp, gpuTemp: nil,
                                                               diskFreePercent: diskFree, enabled: enabled))
                            dismiss()
                        }
                    }
                    .foregroundStyle(p.accent)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.foregroundStyle(p.textSecondary)
                }
            }
            .task {
                if let rules = model.rules {
                    cpu = rules.cpuUsage
                    mem = rules.memUsage
                    cpuTemp = rules.cpuTemp
                    diskFree = rules.diskFreePercent
                    enabled = rules.enabled
                }
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        let p = Palette.forColorScheme(scheme)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 13)).foregroundStyle(p.textSecondary)
                Spacer()
                Text("\(Int(value.wrappedValue))\(unit)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.textPrimary)
            }
            Slider(value: value, in: range, step: 1).tint(p.accent)
        }
        .padding(14)
        .background(p.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
