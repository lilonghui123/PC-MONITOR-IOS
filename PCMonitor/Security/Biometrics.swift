import Foundation
import LocalAuthentication

/// Face ID / Touch ID 门禁。设备不支持或未录入时退回密码回退策略。
enum Biometrics {
    static var biometryType: LABiometryType {
        let ctx = LAContext()
        var error: NSError?
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return ctx.biometryType
    }

    static var available: Bool {
        let ctx = LAContext()
        var error: NSError?
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    static var label: String {
        switch biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "生物识别"
        }
    }

    /// 返回是否通过；用户取消视为失败但不抛出
    static func authenticate(reason: String = "解锁 PC Monitor") async -> Bool {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "使用密码"
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        do {
            return try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}
