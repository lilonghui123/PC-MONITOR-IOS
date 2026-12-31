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

/// 卡片表面：液态玻璃（Liquid Glass）质感。
/// 半透明超薄材质 + 品牌色折射渐变 + 顶部弧形高光带 + 渐变描边 + 双层阴影；
/// 背后的 PcBackground 光斑会透进卡片，形成真实折射感。
/// Card surface with a Liquid Glass look: ultra-thin material, tinted refracting
/// gradient, an arc highlight band at the top, a gradient hairline border and
/// layered shadows. The glows from PcBackground show through the glass.
struct PcCardSurface: ViewModifier {
    let palette: PcPalette
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    palette.accent.opacity(0.18),
                                    Color.white.opacity(0.03),
                                    palette.accentDim.opacity(0.12)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Capsule()
                        .fill(Color.white.opacity(0.20))
                        .frame(height: 16)
                        .blur(radius: 10)
                        .offset(y: -radius * 0.55)
                        .padding(.horizontal, 24)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.45),
                                Color.white.opacity(0.06),
                                palette.accent.opacity(0.30)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(0.35), radius: 20, x: 0, y: 12)
            .shadow(color: palette.accent.opacity(0.12), radius: 1, x: 0, y: 0)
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

// MARK: - 底部 Dock（液态玻璃悬浮条，带液态滑动）

/// 自绘底部 Dock：胶囊形液态玻璃 + 可拖动的液滴高亮 + 拖尾光晕 + 过期高光。
/// 手指在 Dock 上左右滑动时，高亮胶囊跟手移动并随速度拉长，松手后按弹簧
/// 落入最近的图标；不拖动时就是普通点选。
/// Hand-rolled Liquid Glass dock with a draggable "liquid pill": the highlight
/// follows your finger, stretches with drag velocity, and springs to the nearest
/// item on release.
struct PcDock: View {
    @Binding var selection: RootView.Tab
    var unackedCount: Int = 0
    @Environment(\.colorScheme) private var scheme

    /// 拖动中的胶囊中心；nil 表示归位到当前选中项。
    @State private var dragCenter: CGFloat? = nil
    /// 拖动拉伸系数（1.0 = 未拉长）。
    @State private var stretch: CGFloat = 1.0
    @State private var isDragging = false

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
            let pillW = (cellW - 7) * stretch
            let midY = geo.size.height / 2

            ZStack {
                // 拖尾光晕：胶囊移动时在下方拖出的一层品牌色柔光
                Capsule()
                    .fill(p.accent.opacity(isDragging ? 0.32 : 0.20))
                    .frame(width: pillW * 1.04, height: 34)
                    .blur(radius: 13)
                    .position(x: x, y: midY)

                // 液滴主体
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.34),
                                p.accent.opacity(0.22),
                                p.accentDim.opacity(0.15)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.60), p.accent.opacity(0.30)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                    )
                    .frame(width: pillW, height: 40)
                    .shadow(color: p.accent.opacity(isDragging ? 0.50 : 0.38), radius: 12, y: 2)
                    .position(x: x, y: midY)

                // 液面高光：比胶囊稍慢跟上，形成黏滞的流动感
                Capsule()
                    .fill(Color.white.opacity(isDragging ? 0.32 : 0.20))
                    .frame(width: pillW * 0.68, height: 5)
                    .blur(radius: 3)
                    .position(x: x, y: midY - 11)
                    .animation(.spring(response: 0.46, dampingFraction: 0.78), value: x)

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
                        isDragging = true
                        guard abs(value.translation.width) > 5 else { return }
                        stretch = 1 + min(abs(value.translation.width) / 260, 0.14)
                        dragCenter = min(max(value.location.x, cellW / 2), geo.size.width - cellW / 2)
                    }
                    .onEnded { value in
                        let raw = Int(floor(value.location.x / cellW))
                        let target = min(max(raw, 0), items.count - 1)
                        let tab = items[target].tab
                        if tab != selection { selectionHaptic() }
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.72, blendDuration: 0.2)) {
                            selection = tab
                            dragCenter = nil
                            stretch = 1
                            isDragging = false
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
