import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    @State private var username = SettingsStore.shared.savedUsername ?? ""
    @State private var password = ""
    @State private var server = SettingsStore.shared.serverURL
    @State private var showServer = false
    @State private var autoLogin = SettingsStore.shared.autoLoginEnabled

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(p)
                serverSection(p)
                fields(p)
                autoLoginRow(p)
                if let error = model.errorMessage {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(p.danger)
                }
                Button {
                    if server.trimmingCharacters(in: .whitespaces) != SettingsStore.shared.serverURL {
                        model.setServerURL(server)
                    }
                    Task { await model.login(username: username, password: password, remember: autoLogin) }
                } label: {
                    HStack {
                        if model.loading { ProgressView().tint(p.onAccent) }
                        Text(model.loading ? "登录中…" : "登录")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .foregroundStyle(p.onAccent)
                    .background(p.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(model.loading || username.isEmpty || password.isEmpty)
                .opacity(username.isEmpty || password.isEmpty ? 0.5 : 1)

                Text("账号由管理员在服务端创建，注册默认关闭。所有数据来自 Windows Agent 的真实硬件采集。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
            .padding(.top, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(PcBackground(palette: p).ignoresSafeArea())
    }

    private func header(_ p: PcPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(p.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PC Monitor")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(p.textPrimary)
                    Text("远程电脑状态监控 · iOS")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
    }

    private func serverSection(_ p: PcPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation { showServer.toggle() }
            } label: {
                HStack {
                    Text("服务器地址")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                    Spacer()
                    Text(server)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(p.accent)
                        .lineLimit(1)
                    Image(systemName: showServer ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11))
                        .foregroundStyle(p.textSecondary)
                }
            }
            if showServer {
                TextField("https://pc3.3332626.xyz", text: $server)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.system(size: 14))
                    .padding(12)
                    .background(p.cardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(p.textPrimary)
                    .onSubmit { SettingsStore.shared.serverURL = server }
            }
        }
        .padding(14)
        .background(p.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.border, lineWidth: 1))
    }

    private func fields(_ p: PcPalette) -> some View {
        VStack(spacing: 12) {
            TextField("用户名", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(14)
                .background(p.card)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(p.textPrimary)
            SecureField("密码", text: $password)
                .textInputAutocapitalization(.never)
                .padding(14)
                .background(p.card)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(p.textPrimary)
                .onSubmit {
                    Task { await model.login(username: username, password: password, remember: autoLogin) }
                }
        }
    }

    private func autoLoginRow(_ p: PcPalette) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "bolt.badge.automatic.fill")
                .font(.system(size: 16))
                .foregroundStyle(p.accent)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text("自动登录")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(p.textPrimary)
                Text("记住账号密码，下次打开直接进入；密码只存在本机 Keychain，不随日志或截图外泄。")
                    .font(.system(size: 11))
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $autoLogin)
                .labelsHidden()
                .tint(p.accent)
                .onChange(of: autoLogin) { _, enabled in
                    SettingsStore.shared.autoLoginEnabled = enabled
                    if !enabled { SettingsStore.shared.clearCredentials() }
                }
        }
        .padding(14)
        .background(p.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.border, lineWidth: 1))
    }
}
