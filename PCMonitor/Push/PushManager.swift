import Foundation
import UIKit
import UserNotifications

/// APNs 注册与通知处理。Token 由系统回调取得后上报给服务端 /api/push/register。
final class PushManager: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let shared = PushManager()

    private var lastToken: String?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func requestAuthorizationAndRegister() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        lastToken = token
        guard SettingsStore.shared.token != nil else { return }
        let bundleId = Bundle.main.bundleIdentifier ?? "com.pcmonitor.app"
        Task {
            try? await APIClient.shared.registerPushToken(token, bundleId: bundleId)
        }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // 模拟器或未配置推送能力时会失败，属于预期情况
        print("[Push] 注册失败: \(error.localizedDescription)")
    }

    /// 前台收到通知也展示横幅，便于验收
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list, .badge])
    }

    /// 重新登录后补报一次 token（系统只在启动时回调）
    func reRegisterIfNeeded() {
        guard lastToken != nil else {
            requestAuthorizationAndRegister()
            return
        }
        UIApplication.shared.registerForRemoteNotifications()
    }

    func unregisterCurrentToken() {
        guard let token = lastToken else { return }
        Task { try? await APIClient.shared.unregisterPushToken(token) }
    }
}
