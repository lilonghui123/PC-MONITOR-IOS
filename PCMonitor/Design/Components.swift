import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 卡片

struct PcCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(PcCardSurface(palette: p))
    }
}

/// 卡片表面：纯色实底卡片（与 Android 一致的扁平风格）。
/// 不使用毛玻璃 / 折射渐变 / 高光带 / 彩色阴影，只有卡片底色 + 1px 描边。
struct PcCardSurface: ViewModifier {
    let palette: PcPalette
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(palette.card)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1)
            }
    }
}

struct SectionTitle: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var trailing: String? = nil

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        HStack {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(p.textPrimary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 12))
                    .foregroundStyle(p.textSecondary)
            }
        }
    }
}

struct InfoRow: View {
    @Environment(\.colorScheme) private var scheme
    let label: String
    let value: String
    var valueColor: Color? = nil

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(p.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(valueColor ?? p.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct LevelBadge: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    let level: String

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        let color = Palette.levelColor(level, p)
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

struct StatusDot: View {
    let online: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        Circle()
            .fill(online ? p.normal : p.danger)
            .frame(width: 8, height: 8)
            .overlay(Circle().stroke((online ? p.normal : p.danger).opacity(0.35), lineWidth: 3))
    }
}

// MARK: - 底部 Dock（扁平底栏，可左右滑动切页）

/// 底部 Dock：纯色实底条 + 选中项纯色底块（去掉了液态玻璃的毛玻璃/折射/拖尾光晕/拉伸变形）。
/// 手指左右滑动时底块跟手移动，松手后按弹簧落入最近的图标；不拖动时就是普通点选。
struct PcDock: View {
    @Binding var selection: RootView.Tab
    var unackedCount: Int = 0
    @Environment(\.colorScheme) private var scheme

    /// 拖动中的底块中心；nil 表示归位到当前选中项。
    @State private var dragCenter: CGFloat? = nil

    private struct Item {
        let tab: RootView.Tab
        let title: String
        let icon: String
    }

    private var items: [Item] {
        [
            Item(tab: .home, title: "首页", icon: "square.grid.2x2"),
            Item(tab: .monitor, title: "监控", icon: "waveform.path.ecg"),
            Item(tab: .remote, title: "远程", icon: "slider.horizontal.3"),
            Item(tab: .devices, title: "设备", icon: "desktopcomputer"),
            Item(tab: .alarms, title: "报警", icon: "bell"),
            Item(tab: .profile, title: "我的", icon: "person")
        ]
    }

    private let dockHeight: CGFloat = 52

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        GeometryReader { geo in
            let cellW = geo.size.width / CGFloat(items.count)
            let activeIndex = CGFloat(items.firstIndex(where: { $0.tab == selection }) ?? 0)
            let restX = activeIndex * cellW + cellW / 2
            let x = dragCenter ?? restX
            let pillW = cellW - 7
            let midY = geo.size.height / 2

            ZStack {
                // 选中态底块：纯色圆角矩形，拖动时跟手移动
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(p.accent.opacity(0.16))
                    .frame(width: pillW, height: 40)
                    .position(x: x, y: midY)

                HStack(spacing: 0) {
                    ForEach(items, id: \.title) { item in
                        itemView(item, palette: p, active: selection == item.tab)
                            .frame(width: cellW)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard abs(value.translation.width) > 5 else { return }
                        dragCenter = min(max(value.location.x, cellW / 2), geo.size.width - cellW / 2)
                    }
                    .onEnded { value in
                        let raw = Int(floor(value.location.x / cellW))
                        let target = min(max(raw, 0), items.count - 1)
                        let tab = items[target].tab
                        if tab != selection { selectionHaptic() }
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            selection = tab
                            dragCenter = nil
                        }
                    }
            )
        }
        .frame(height: dockHeight)
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .modifier(PcCardSurface(palette: p, radius: 32))
    }

    @ViewBuilder
    private func itemView(_ item: Item, palette p: PcPalette, active: Bool) -> some View {
        VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: item.icon)
                    .font(.system(size: 19, weight: active ? .semibold : .regular))
                    .frame(height: 23)
                if item.tab == .alarms && unackedCount > 0 {
                    Circle()
                        .fill(p.danger)
                        .frame(width: 7, height: 7)
                        .offset(x: 6, y: -3)
                }
            }
            Text(item.title)
                .font(.system(size: 9.5, weight: active ? .semibold : .regular))
        }
        .foregroundStyle(active ? p.accent : p.textSecondary.opacity(0.85))
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                selection = item.tab
            }
        }
    }

    private func selectionHaptic() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.9)
        #endif
    }
}


// MARK: - 环形仪表盘

struct MetricGauge: View {
    @Environment(\.colorScheme) private var scheme
    var value: Double?          // nil 表示硬件不支持
    var unit: String = "%"
    var caption: String
    var maxValue: Double = 100
    var statusText: String? = nil

    private var ratio: Double {
        guard let value else { return 0 }
        return min(max(value / maxValue, 0), 1)
    }

    private var tint: Color {
        let p = Palette.forColorScheme(scheme)
        guard let value else { return p.textSecondary }
        let percent = value / maxValue * 100
        if percent >= 90 { return p.danger }
        if percent >= 70 { return p.warning }
        return p.accent
    }

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(p.track, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: ratio)
                    .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.45), value: ratio)
                    .shadow(color: tint.opacity(0.35), radius: 8)
                VStack(spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(value == nil ? "—" : String(format: "%.1f", value!))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(p.textPrimary)
                            .monospacedDigit()
                        if value != nil {
                            Text(unit)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(p.textSecondary)
                        }
                    }
                    Text(caption)
                        .font(.system(size: 12))
                        .foregroundStyle(p.textSecondary)
                    if let statusText {
                        Text(statusText)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.levelColor(statusText == "正常" ? "ok" : "warning", p))
                    }
                }
            }
            .frame(height: 132)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 折线图（轻量 Canvas 实现，避免额外依赖）

struct Sparkline: View {
    @Environment(\.colorScheme) private var scheme
    var points: [Double]
    var color: Color? = nil
    var height: CGFloat = 64
    var showArea: Bool = true

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        let line = color ?? p.accent
        Canvas { ctx, size in
            guard points.count > 1 else { return }
            let maxV = max(points.max() ?? 1, 0.1)
            let minV = min(points.min() ?? 0, maxV)
            let span = max(maxV - minV, 0.1)
            func pt(_ i: Int, _ v: Double) -> CGPoint {
                let x = size.width * CGFloat(i) / CGFloat(points.count - 1)
                let y = size.height - CGFloat((v - minV) / span) * (size.height - 8) - 4
                return CGPoint(x: x, y: y)
            }
            var path = Path()
            for (i, v) in points.enumerated() {
                let q = pt(i, v)
                if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            if showArea {
                var area = path
                area.addLine(to: CGPoint(x: size.width, y: size.height))
                area.addLine(to: CGPoint(x: 0, y: size.height))
                ctx.fill(area, with: .color(line.opacity(0.12)))
            }
            ctx.stroke(path, with: .color(line), lineWidth: 1.6)
        }
        .frame(height: height)
        .overlay(alignment: .topTrailing) {
            if let last = points.last {
                Text(String(format: "%.1f", last))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(p.textSecondary)
                    .padding(4)
            }
        }
    }
}

// MARK: - 键值统计块

struct StatTile: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let value: String
    var unit: String? = nil
    var tint: Color? = nil

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(p.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint ?? p.textPrimary)
                if let unit {
                    Text(unit)
                        .font(.system(size: 11))
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 骨架屏

struct SkeletonBox: View {
    @Environment(\.colorScheme) private var scheme
    var height: CGFloat
    @State private var phase: CGFloat = 0

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(p.cardElevated)
            .frame(height: height)
            .overlay(
                LinearGradient(colors: [.clear, p.track.opacity(0.6), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .offset(x: phase)
                    .mask(RoundedRectangle(cornerRadius: 14, style: .continuous))
            )
            .onAppear {
                withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                    phase = 260
                }
            }
    }
}

// MARK: - 进度条

struct UsageBar: View {
    @Environment(\.colorScheme) private var scheme
    var percent: Double
    var tint: Color? = nil
    var height: CGFloat = 8

    var body: some View {
        let p = Palette.forColorScheme(scheme)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(p.track)
                Capsule()
                    .fill(tint ?? p.accent)
                    .frame(width: geo.size.width * CGFloat(min(max(percent, 0), 100) / 100))
                    .animation(.easeOut(duration: 0.4), value: percent)
            }
        }
        .frame(height: height)
    }
}
