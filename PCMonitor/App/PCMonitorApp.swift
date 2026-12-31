import SwiftUI

@main
struct PCMonitorApp: App {
    @UIApplicationDelegateAdaptor(PushManager.self) private var pushDelegate
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(colorScheme)
        }
    }

    private var colorScheme: ColorScheme? {
        switch model.themeMode {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @State private var tab: Tab = .home

    enum Tab: Hashable { case home, monitor, remote, devices, alarms, profile }

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        ZStack {
            PcBackground(palette: p).ignoresSafeArea()
            if model.isLoggedIn {
                main
            } else {
                LoginView()
            }
            if model.locked && model.isLoggedIn {
                LockScreen()
            }
        }
        .task {
            model.bootstrap()
            LiveActivityManager.shared.registerBackgroundTasks { [model] in
                if let id = model.effectiveDeviceId { await model.loadLatest(id) }
                model.syncLiveActivity(force: true)
            }
            if SettingsStore.shared.faceIDEnabled && model.isLoggedIn {
                model.locked = true
            }
        }
        .onChange(of: phase) { _, newValue in
            if newValue == .background && SettingsStore.shared.faceIDEnabled && model.isLoggedIn {
                model.locked = true
            }
            if newValue == .background, model.isLoggedIn {
                model.syncLiveActivity(force: true)
                LiveActivityManager.shared.scheduleBackgroundRefresh(earliest: 180)
            } else if newValue == .active, model.isLoggedIn {
                model.syncLiveActivity(force: true)
            }
        }
        .onOpenURL { url in
            guard url.scheme == "pcmonitor" else { return }
            tab = .home
        }
    }

    private var main: some View {
        TabView(selection: $tab) {
            DashboardView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.home)
            MonitorHubView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.monitor)
            RemoteControlView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.remote)
            DevicesView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.devices)
            AlarmsView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.alarms)
            ProfileView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.profile)
        }
        .tint(Palette.forColorScheme(scheme).accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PcDock(selection: $tab, unackedCount: model.unackedCount)
        }
    }
}

/// Face ID 锁屏：覆盖在界面之上，验证通过后淡出
struct LockScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var message = "点按验证身份"
    @State private var busy = false

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        ZStack {
            PcBackground(palette: p).ignoresSafeArea()
            VStack(spacing: 24) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(p.accent)
                Text("PC Monitor 已锁定")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(p.textSecondary)
                Button {
                    Task { await unlock() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "faceid")
                        Text("使用 \(Biometrics.label) 解锁")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .foregroundStyle(p.onAccent)
                    .background(p.accent)
                    .clipShape(Capsule())
                }
                .disabled(busy)
                Button("退出登录") { model.logout() }
                    .font(.system(size: 12))
                    .foregroundStyle(p.textSecondary)
            }
        }
        .task { await unlock() }
    }

    private func unlock() async {
        busy = true
        defer { busy = false }
        let ok = await Biometrics.authenticate()
        if ok {
            withAnimation(.easeOut(duration: 0.25)) { model.locked = false }
            message = "点按验证身份"
        } else {
            message = "验证未通过，可重试或退出登录"
        }
    }
}
