import SwiftUI

/// 与 Android 完全一致的语义调色板，深浅两套
struct PcPalette {
    let background, card, cardElevated, border: Color
    let accent, accentDim, onAccent: Color
    let normal, warning, danger: Color
    let textPrimary, textSecondary, track: Color
}

let darkPalette = PcPalette(
    background: Color(hex: 0x0B1120),
    card: Color(hex: 0x151F32),
    cardElevated: Color(hex: 0x1B2740),
    border: Color(hex: 0x223049),
    accent: Color(hex: 0x00B8FF),
    accentDim: Color(hex: 0x0A7EA4),
    onAccent: Color(hex: 0x001018),
    normal: Color(hex: 0x00D68F),
    warning: Color(hex: 0xFFB020),
    danger: Color(hex: 0xFF4757),
    textPrimary: Color(hex: 0xF1F5F9),
    textSecondary: Color(hex: 0x94A3B8),
    track: Color(hex: 0x20304B)
)

let lightPalette = PcPalette(
    background: Color(hex: 0xF2F6FC),
    card: Color(hex: 0xFFFFFF),
    cardElevated: Color(hex: 0xEDF3FB),
    border: Color(hex: 0xD6E0EE),
    accent: Color(hex: 0x0091D5),
    accentDim: Color(hex: 0x0A7EA4),
    onAccent: Color(hex: 0x001018),
    normal: Color(hex: 0x00A36C),
    warning: Color(hex: 0xC97A00),
    danger: Color(hex: 0xDE2F42),
    textPrimary: Color(hex: 0x0D1726),
    textSecondary: Color(hex: 0x586A80),
    track: Color(hex: 0xDCE6F3)
)

enum AppThemeMode: Int, CaseIterable, Identifiable {
    case system = 0, dark = 1, light = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .dark: return "深色"
        case .light: return "浅色"
        }
    }
}

/// 全局主题解析：跟随系统 / 强制深浅
enum Palette {
    static func forColorScheme(_ scheme: ColorScheme) -> PcPalette {
        scheme == .dark ? darkPalette : lightPalette
    }

    static func resolve(mode: AppThemeMode, system: ColorScheme) -> PcPalette {
        switch mode {
        case .system: return forColorScheme(system)
        case .dark: return darkPalette
        case .light: return lightPalette
        }
    }

    static func levelColor(_ level: String, _ p: PcPalette) -> Color {
        switch level.lowercased() {
        case "critical", "danger": return p.danger
        case "warning": return p.warning
        default: return p.normal
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// 页面背景：底色 + 两团柔光，给上层 Liquid Glass 卡片提供折射/取色来源。
/// Page background: base color plus two soft glows, so the Liquid Glass cards above
/// have something to refract and tint.
struct PcBackground: View {
    let palette: PcPalette

    var body: some View {
        GeometryReader { geo in
            ZStack {
                palette.background
                Circle()
                    .fill(palette.accent.opacity(0.26))
                    .frame(width: geo.size.width * 0.85)
                    .blur(radius: 95)
                    .offset(x: -geo.size.width * 0.28, y: -geo.size.height * 0.26)
                Circle()
                    .fill(palette.accentDim.opacity(0.22))
                    .frame(width: geo.size.width * 0.75)
                    .blur(radius: 85)
                    .offset(x: geo.size.width * 0.30, y: geo.size.height * 0.30)
                Circle()
                    .fill(palette.normal.opacity(0.10))
                    .frame(width: geo.size.width * 0.45)
                    .blur(radius: 70)
                    .offset(x: geo.size.width * 0.34, y: -geo.size.height * 0.36)
            }
        }
    }
}

/// 数值格式化：单位规范与 Android 保持一致
enum Fmt {
    static func pct(_ v: Double?) -> String {
        guard let v else { return "—" }
        return String(format: "%.1f", v)
    }

    static func temp(_ v: Double?) -> String {
        guard let v else { return "—" }
        return String(format: "%.1f", v)
    }

    static func bytes(_ v: Int?) -> String {
        guard let v, v > 0 else { return "0 B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(v)
        var idx = 0
        while value >= 1024, idx < units.count - 1 { value /= 1024; idx += 1 }
        return String(format: idx <= 1 ? "%.0f %@" : "%.2f %@", value, units[idx])
    }

    static func rate(_ bps: Double?) -> String {
        guard let bps else { return "0 B/s" }
        return bytes(Int(max(0, bps))) + "/s"
    }

    static func uptime(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "—" }
        let d = seconds / 86400
        let h = (seconds % 86400) / 3600
        let m = (seconds % 3600) / 60
        if d > 0 { return "\(d)天 \(h)时" }
        if h > 0 { return "\(h)时 \(m)分" }
        return "\(m)分"
    }

    static func hz(_ mhz: Double?) -> String {
        guard let mhz else { return "—" }
        return String(format: "%.0f MHz", mhz)
    }

    static func time(_ iso: String?) -> String {
        guard let iso else { return "—" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return iso }
        let out = DateFormatter()
        out.dateFormat = "MM-dd HH:mm:ss"
        return out.string(from: date)
    }
}
