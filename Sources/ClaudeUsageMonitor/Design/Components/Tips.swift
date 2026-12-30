import SwiftUI

// MARK: - 悬停说明

/// 指针停在面板里某一处时浮起的说明，从上到下：标题和它的数值、一条占比、几行「名称 数值」、一段补充，都可以没有。
/// 面板是不抢焦点的浮层，App 不在前台时系统的 `.help` 不弹，弹出来也要等一两秒，所以面板里的说明都用这个
struct Tip: Equatable {
    var title: String?
    /// 标题右边的数值，这一处最要紧的那个数
    var value: String?
    /// 各部分占多少，画成一条分段的细条，颜色和下面几行的圆点对应
    var parts: [Part] = []
    var rows: [Row] = []
    var note: String?

    struct Part: Equatable {
        var amount: Double
        var color: Color
    }

    struct Row: Equatable {
        var label: String
        var value: String
        /// 数值左边的次要数字，自成一列，例如金额旁边的 token 数
        var aside: String?
        /// 数值的颜色，默认是正文色
        var color: Color?
        /// 名称前面的小圆点，例如 token 类别的颜色
        var dot: Color?
        /// 和上一行之间隔一条细线，分成两组
        var separated = false

        init(_ label: String, _ value: String, aside: String? = nil, color: Color? = nil, dot: Color? = nil, separated: Bool = false) {
            self.label = label
            self.value = value
            self.aside = aside
            self.color = color
            self.dot = dot
            self.separated = separated
        }
    }

    init(title: String? = nil, value: String? = nil, parts: [Part] = [], rows: [Row] = [], note: String? = nil) {
        self.title = title
        self.value = value
        self.parts = parts
        self.rows = rows
        self.note = note
    }

    /// 只有一句话
    init(_ note: String) {
        self.note = note
    }

    var isEmpty: Bool { title == nil && rows.isEmpty && note?.isEmpty != false }

    /// 读屏用：标题、每行「名称 数值」和补充连成一段
    var plainText: String {
        var parts: [String] = []
        if let title { parts.append([title, value].compactMap { $0 }.joined(separator: " ")) }
        for row in rows { parts.append([row.label, row.aside, row.value].compactMap { $0 }.joined(separator: " ")) }
        if let note { parts.append(note) }
        return parts.joined(separator: "\n")
    }
}

extension View {
    /// 指针停在这里时浮起说明。`id` 在面板里不能重复；内容只在说明显示时才计算，跟着数据实时更新
    func tip(_ id: String, _ make: @escaping () -> Tip?) -> some View {
        modifier(TipTarget(id: id, make: make))
    }

    /// 图上某一处的说明：指着哪里由图自己算，`region` 是这张图坐标里的那一小块，为 nil 时收起。
    /// 指针在图上移动时说明跟着走，不用每个点重新等
    func tip(_ id: String, at region: CGRect?, _ make: @escaping () -> Tip?) -> some View {
        modifier(PointTip(id: id, region: region, make: make))
    }

    /// 指针在这里的位置，移开时为 nil
    func onPointer(_ action: @escaping (CGPoint?) -> Void) -> some View {
        contentShape(Rectangle()).onContinuousHover { phase in
            switch phase {
            case .active(let point): action(point)
            case .ended: action(nil)
            }
        }
    }
}

/// 面板里同一时刻只浮起一条说明。指针停 0.2 秒才出来，划过时不会一路闪；
/// 已经有说明（或刚收起）时移到另一处，直接换过去，不用再等
@MainActor
@Observable
final class TipCenter {
    /// 正在显示的那一处
    private(set) var shown: String?
    @ObservationIgnored private var hovered: String?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var hiddenAt = Date.distantPast
    /// 面板在屏幕上。收起后还要淡出一会儿才真正拿走，这段时间里指针划过也不理会
    @ObservationIgnored private var active = false

    private static let delay = Duration.milliseconds(200)
    /// 说明收起后这么久之内，移到另一处直接显示
    private static let warm: TimeInterval = 0.6

    /// 面板显示、收起时调用。两次都清掉状态：收起后指针离开的事件不会再来，下次打开不能还留着上次的说明
    func setActive(_ active: Bool) {
        self.active = active
        reset()
    }

    func enter(_ id: String) {
        guard active else { return }
        hovered = id
        pending?.cancel()
        pending = nil
        guard shown != id else { return }
        if shown != nil || Date().timeIntervalSince(hiddenAt) < Self.warm {
            show(id)
            return
        }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            self?.show(id)
        }
    }

    /// 指针离开。先进了另一处、后收到这一处的离开时，不能把新的说明收掉
    func exit(_ id: String) {
        guard hovered == id else { return }
        hovered = nil
        pending?.cancel()
        pending = nil
        if shown == id { hide() }
    }

    private func reset() {
        hovered = nil
        pending?.cancel()
        pending = nil
        // 已经没有说明时不再写一次：每写一次，面板里每一处的说明都要重新看一遍
        if shown != nil { shown = nil }
        hiddenAt = .distantPast
    }

    private func show(_ id: String) {
        guard active, hovered == id else { return }
        withAnimation(.easeOut(duration: 0.12)) { shown = id }
    }

    private func hide() {
        withAnimation(.easeOut(duration: 0.1)) { shown = nil }
        hiddenAt = Date()
    }
}

private struct TipTarget: ViewModifier {
    let id: String
    let make: () -> Tip?
    /// 设置窗口等没有说明层的地方为 nil，什么也不做
    @Environment(TipCenter.self) private var center: TipCenter?

    func body(content: Content) -> some View {
        // 只有正在显示的那一处才去算内容
        let tip = center?.shown == id ? make() : nil
        content
            .onHover { inside in
                guard let center else { return }
                if inside {
                    // 这一处暂时没有可说的就不占用，否则移到旁边时会被当成已经有说明浮着，直接弹出来
                    guard let tip = make(), !tip.isEmpty else { return }
                    center.enter(id)
                } else {
                    center.exit(id)
                }
            }
            // 收起、换成说明、数据变了不再显示时，指针离开的事件不会来
            .onDisappear { center?.exit(id) }
            .anchorPreference(key: TipKey.self, value: .bounds) { anchor in
                guard let tip, !tip.isEmpty else { return nil }
                return TipItem(id: id, anchor: anchor, tip: tip)
            }
    }
}

private struct PointTip: ViewModifier {
    let id: String
    let region: CGRect?
    let make: () -> Tip?
    @Environment(TipCenter.self) private var center: TipCenter?

    func body(content: Content) -> some View {
        let tip = region != nil && center?.shown == id ? make() : nil
        content
            .onChange(of: region != nil) { _, pointing in
                if pointing { center?.enter(id) } else { center?.exit(id) }
            }
            .onDisappear { center?.exit(id) }
            .anchorPreference(key: TipKey.self, value: .rect(region ?? .zero)) { anchor in
                guard let tip, !tip.isEmpty else { return nil }
                return TipItem(id: id, anchor: anchor, tip: tip)
            }
    }
}

struct TipItem: Equatable {
    let id: String
    let anchor: Anchor<CGRect>
    let tip: Tip
}

struct TipKey: PreferenceKey {
    static var defaultValue: TipItem? { nil }

    static func reduce(value: inout TipItem?, nextValue: () -> TipItem?) {
        if let next = nextValue() { value = next }
    }
}

/// 浮在面板最上层的说明。不接收指针，指针可以穿过它移到下面的内容上
struct TipLayer: View {
    let item: TipItem?

    var body: some View {
        GeometryReader { proxy in
            if let item {
                let target = proxy[item.anchor]
                TipPlacement(target: target) {
                    TipBubble(tip: item.tip)
                    TipArrow()
                    TipArrow().rotationEffect(.degrees(180))
                }
                // 指针在同一张图上移动、里面的数字变了：框子、文字和箭头同一帧一起到位。
                // 只要有一样带动画，就会和别的错开；箭头也要一直对准图上的竖线
                .transaction { $0.animation = nil }
                // 换到另一处时是新的一块：旧的原地淡出，新的在新位置浮上来，不会从一处滑到另一处
                .id(item.id)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 3)), removal: .opacity))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 说明放在目标下方、水平居中，用小箭头指着它；下方放不下就放上方，左右不超出面板。
/// 面板很矮、上下都放不下时，先加宽让它矮一些，再放在空的多的一边，这时不画箭头
private struct TipPlacement: Layout {
    let target: CGRect

    /// 目标到说明的距离，箭头画在这中间
    private static let gap: CGFloat = TipArrow.size.height + 2
    private static let margin: CGFloat = 8
    private static let maxWidth: CGFloat = 268

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let bubble = subviews[0]
        let target = target.offsetBy(dx: bounds.minX, dy: bounds.minY)
        let widest = (bounds.width - Self.margin * 2).rounded(.down)
        // 短的说明按内容收窄，长的到最大宽度后换行
        var width = min(Self.maxWidth, widest, bubble.sizeThatFits(.unspecified).width.rounded(.up))
        var height = bubble.sizeThatFits(ProposedViewSize(width: width, height: nil)).height.rounded(.up)
        let roomBelow = bounds.maxY - Self.margin - (target.maxY + Self.gap)
        let roomAbove = target.minY - Self.gap - (bounds.minY + Self.margin)
        // 上下都放不下（面板很矮）：先用满面板的宽度，让它矮一些
        if height > max(roomBelow, roomAbove), width < widest {
            width = widest
            height = bubble.sizeThatFits(ProposedViewSize(width: width, height: nil)).height.rounded(.up)
        }
        let y: CGFloat
        var pointsUp = false, pointsDown = false
        if height <= roomBelow {
            y = (target.maxY + Self.gap).rounded()
            pointsUp = true
        } else if height <= roomAbove {
            y = (target.minY - Self.gap - height).rounded()
            pointsDown = true
        } else if roomBelow >= roomAbove {
            // 还是放不下：放在空的多的一边，尽量不超出面板
            y = max(bounds.minY + Self.margin, bounds.maxY - Self.margin - height).rounded()
        } else {
            y = bounds.minY + Self.margin
        }
        let x = min(max(target.midX - width / 2, bounds.minX + Self.margin), bounds.maxX - Self.margin - width).rounded()
        bubble.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: width, height: height))

        // 箭头对着目标的中点，不伸到圆角上；和说明重叠一点，盖住那一段描边。用不上的那个收成零大小
        let arrow = TipArrow.size
        let reach = TipBubble.corner + arrow.width / 2
        let tip = min(max(target.midX, x + reach), x + width - reach)
        func place(_ index: Int, shown: Bool, y: CGFloat, anchor: UnitPoint) {
            subviews[index].place(at: CGPoint(x: tip, y: y), anchor: anchor, proposal: shown ? ProposedViewSize(arrow) : .zero)
        }
        place(1, shown: pointsUp, y: y + 0.5, anchor: .bottom)
        place(2, shown: pointsDown, y: y + height - 0.5, anchor: .top)
    }
}

/// 朝上的小箭头，尖上带一点圆角，底边敞开和说明连成一体
private struct TipArrow: View {
    static let size = CGSize(width: 13, height: 5.5)

    var body: some View {
        GeometryReader { geo in
            if geo.size.height > 0 {
                ZStack {
                    Self.outline(geo.size).fill(TipBubble.fill)
                    Self.outline(geo.size).stroke(TipBubble.edge, lineWidth: 0.5)
                }
            }
        }
    }

    private static func outline(_ size: CGSize) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        path.addArc(tangent1End: CGPoint(x: size.width / 2, y: 0), tangent2End: CGPoint(x: size.width, y: size.height), radius: 1.6)
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        return path
    }
}

private struct TipBubble: View {
    let tip: Tip

    static let corner: CGFloat = 10
    static let fill = Color(white: 0.125)
    static let edge = Color.white.opacity(0.16)

    var body: some View {
        // 只有一句话时，这句话就是正文
        let lone = tip.title == nil && tip.rows.isEmpty
        VStack(alignment: .leading, spacing: 8) {
            if let title = tip.title {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(title)
                        .fixedSize(horizontal: false, vertical: true)
                    if let value = tip.value {
                        Spacer(minLength: 0)
                        Text(value).fixedSize()
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text)
            }
            if tip.parts.contains(where: { $0.amount > 0 }) {
                TipParts(parts: tip.parts)
            }
            if !tip.rows.isEmpty { rows }
            if let note = tip.note, !note.isEmpty {
                Text(note)
                    .font(.system(size: lone ? 11.5 : 10.5))
                    .foregroundStyle(lone ? Palette.text : Color.white.opacity(0.5))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
            shape
                .fill(Self.fill)
                .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 5)
            shape.strokeBorder(Self.edge, lineWidth: 0.5)
        }
    }

    /// 大约占几个西文字符：汉字算两个
    private static func width(_ text: String) -> Int {
        text.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E80 ? 2 : 1) }
    }

    /// 名称靠左，数值靠右对齐；有次要数字时它自成一列
    private var rows: some View {
        let hasAside = tip.rows.contains { $0.aside != nil }
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(tip.rows.indices, id: \.self) { i in
                let row = tip.rows[i]
                if i > 0, row.separated {
                    Hairline().padding(.vertical, 2)
                }
                GridRow {
                    HStack(spacing: 6) {
                        if let dot = row.dot {
                            Circle()
                                .fill(dot)
                                .frame(width: 6, height: 6)
                        }
                        Text(row.label)
                    }
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if hasAside {
                        Text(row.aside ?? "")
                            .foregroundStyle(Palette.tertiary)
                            .fixedSize()
                            .gridColumnAlignment(.trailing)
                    }
                    Text(row.value)
                        .fontWeight(.medium)
                        .foregroundStyle(row.color ?? Palette.text)
                        .multilineTextAlignment(.trailing)
                        // 一般的数字、时刻不折行；很长的才换行
                        .fixedSize(horizontal: Self.width(row.value) <= 28, vertical: true)
                        .gridColumnAlignment(.trailing)
                }
            }
        }
        .font(.system(size: 11.5))
    }
}

/// 一条分段的细条：每段一个颜色，段与段之间留 1.5pt 的缝。很小的部分也至少看得见一点
private struct TipParts: View {
    let parts: [Tip.Part]

    var body: some View {
        GeometryReader { geo in
            let shown = parts.filter { $0.amount > 0 }
            let gap: CGFloat = 1.5, least: CGFloat = 2
            let total = shown.reduce(0) { $0 + $1.amount }
            let room = geo.size.width - gap * CGFloat(shown.count - 1) - least * CGFloat(shown.count)
            HStack(spacing: gap) {
                ForEach(shown.indices, id: \.self) { i in
                    Rectangle()
                        .fill(shown[i].color)
                        .frame(width: least + max(0, room) * shown[i].amount / max(total, .ulpOfOne))
                }
            }
        }
        .frame(height: 5)
        .clipShape(Capsule())
    }
}
