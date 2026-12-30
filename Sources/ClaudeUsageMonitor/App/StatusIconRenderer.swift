import AppKit
import SwiftUI
import UsageCore

/// 菜单栏图标绘制（CoreGraphics 实时绘制矢量）。
/// 平时是模板图，和别的图标一样跟着菜单栏变黑变白，什么壁纸上都看得清；
/// 只有额度快到安全线、超线、快用完，或者出口有危险时才上色，深色和浅色菜单栏各用一套颜色。
@MainActor
enum StatusIconRenderer {
    /// 菜单栏上的一个数值：小标签说明含义，数值要提醒时才上色
    struct Value: Equatable {
        var label: String
        var text: String
        /// 限额的占用比例；费用和速度为 nil
        var fraction: Double?
        var tone: UsageTone = .calm
        /// 整列的不透明度（设置页预览里突出某一列、或预览将要加入的一列）
        var emphasis: Double = 1
    }

    /// 圆环、双条画的占比
    struct Gauge: Equatable {
        var fraction: Double
        var tone: UsageTone = .calm
    }

    /// 出口的危险。安全时不画盾牌
    enum ExitAlert: Equatable {
        /// 出口在中国大陆、香港或澳门，或者确认不了
        case risk
        /// IPv6 直连，更重：Clawd 也一起变红
        case severe

        /// 安全、正在确认、还不知道时都没有。IPv6 直连不管开没开「出口安全」都要警告
        init?(_ shield: MenuShield, enabled: Bool) {
            switch shield {
            case .severe: self = .severe
            case .risk where enabled: self = .risk
            default: return nil
            }
        }
    }

    struct Input: Equatable {
        var icon: MenuBarIcon
        var style: MenuBarStyle
        /// 一个时单行显示；两个以上时每个数值一列，上面是小标签
        var values: [Value]
        /// 圆环 / 上方条：主指标
        var primary: Gauge
        /// 下方条：每周
        var secondary: Gauge
        /// 图标的颜色：显示出来的限额里最要紧的那一档
        var tone: UsageTone = .calm
        /// Clawd 当前这一帧
        var frame: MascotFrame = .rest
        /// 出口有危险时才有盾牌：Clawd 拿在手里；Claude 标志或圆环时放在数值右侧
        var exit: ExitAlert?
        /// 菜单栏是深色的（系统按壁纸决定）：上色时用亮一些的颜色
        var onDarkMenuBar: Bool = true

        /// 画的是 Clawd（圆环样式时换成圆环）
        var showsMascot: Bool { icon == .mascot && style != .ringPercent }
        /// 盾牌拿在 Clawd 手里
        var shieldInHand: Bool { exit != nil && showsMascot }

        /// 一处上色的都没有
        var isPlain: Bool {
            guard exit == nil, tone == .calm, values.allSatisfy({ $0.tone == .calm }) else { return false }
            return switch style {
            case .ringPercent: primary.tone == .calm
            case .dualBars: primary.tone == .calm && secondary.tone == .calm
            default: true
            }
        }
    }

    /// Clawd 的画框（官方 9×3 个字符）：菜单栏里一个象限像素 1pt 宽、2pt 高。
    /// 最左一列象限像素在任何姿态里都是空的，所以画框从 x = -1 开始，看得见的部分 17pt 宽。
    private static let mascotUnit = CGSize(width: 1, height: 2)
    private static let mascotBox = CGRect(
        x: -1, y: 4,
        width: CGFloat(Mascot.frameColumns) * mascotUnit.width,
        height: CGFloat(Mascot.frameRows) * mascotUnit.height
    )

    /// 拿在 Clawd 手里的盾牌：和 Clawd 同一套像素画（1pt 一个像素），叹号像 Clawd 的眼睛一样是镂空的。
    /// 紧贴身体右侧、挡住右臂，和身体之间留 1pt 缝。只在出口有危险时出现，红色；IPv6 直连时连 Clawd 一起变红。
    private enum HeldShield {
        static let origin = CGPoint(x: 16, y: 5)
        static let gap: CGFloat = 1
        static let pixels = [
            "#######",
            "#######",
            "#######",
            "#######",
            "#######",
            ".#####.",
            "..###..",
            "...#...",
        ]
        static let alert = [(3, 1), (3, 2), (3, 4)]
        static var width: CGFloat { CGFloat(pixels[0].count) }

        /// 镂空掉 `holes` 之后的盾牌，每行连续的像素合成一个矩形
        static func path(holes: [(Int, Int)] = []) -> CGPath {
            let path = CGMutablePath()
            for (y, row) in pixels.enumerated() {
                var filled: [Bool] = []
                for (x, ch) in row.enumerated() {
                    let isHole = holes.contains { hole in hole.0 == x && hole.1 == y }
                    filled.append(ch == "#" && !isHole)
                }
                var x = 0
                while x < filled.count {
                    guard filled[x] else { x += 1; continue }
                    let start = x
                    while x < filled.count, filled[x] { x += 1 }
                    path.addRect(CGRect(x: origin.x + CGFloat(start), y: origin.y + CGFloat(y), width: CGFloat(x - start), height: 1))
                }
            }
            return path
        }
    }

    static func image(_ input: Input) -> NSImage {
        let glyph = color(input.tone, input: input)
        let showsText = input.style == .iconPercent || input.style == .ringPercent
        let stacked = showsText && input.values.count > 1
        // 两行（小标签 + 数值）需要整条菜单栏的高度
        let height: CGFloat = stacked ? 22 : 18
        let top = (height - 18) / 2

        // 单行：只有一个数值
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: glyph]
        let text = showsText && !stacked ? (input.values.first?.text ?? "–") : nil
        let textSize = text.map { ($0 as NSString).size(withAttributes: attributes) } ?? .zero

        // 多列：每列上面是小标签，下面是数值，列内居中
        let columns = stacked ? input.values.map { Column($0, input: input) } : []
        let columnGap: CGFloat = 7

        let iconWidth: CGFloat = input.showsMascot ? (input.shieldInHand ? HeldShield.origin.x + HeldShield.width : mascotBox.maxX) : 16
        let shield: CGFloat = 13
        var width = iconWidth
        if text != nil { width += 4 + ceil(textSize.width) }
        if !columns.isEmpty { width += 5 + columns.reduce(0) { $0 + $1.width } + columnGap * CGFloat(columns.count - 1) }
        if input.style == .dualBars { width += 5 + 18 }
        if input.exit != nil, !input.shieldInHand { width += 4 + shield }

        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.translateBy(x: 0, y: top)
            if input.style == .ringPercent {
                drawRing(ctx, in: CGRect(x: 0, y: 1, width: 16, height: 16), fraction: input.primary.fraction, color: color(input.primary.tone, input: input))
            } else if input.icon == .logo {
                drawLogo(ctx, color: glyph)
            } else if let exit = input.exit {
                drawMascotWithShield(ctx, input, color: exit == .severe ? color(.critical, input: input) : glyph)
            } else {
                drawMascot(ctx, input.frame, color: glyph)
            }
            ctx.restoreGState()

            var cursor = iconWidth
            if let text {
                cursor += 4
                (text as NSString).draw(at: CGPoint(x: cursor, y: (height - textSize.height) / 2), withAttributes: attributes)
                cursor += ceil(textSize.width)
            }
            if !columns.isEmpty {
                cursor += 5
                for (index, column) in columns.enumerated() {
                    if index > 0 { cursor += columnGap }
                    column.draw(at: cursor, height: height)
                    cursor += column.width
                }
            }
            if input.style == .dualBars {
                let x = iconWidth + 5
                drawBar(ctx, CGRect(x: x, y: top + 5, width: 18, height: 3), fraction: input.primary.fraction, color: color(input.primary.tone, input: input))
                drawBar(ctx, CGRect(x: x, y: top + 10, width: 18, height: 3), fraction: input.secondary.fraction, color: color(input.secondary.tone, input: input))
                cursor = x + 18
            }
            if let exit = input.exit, !input.shieldInHand {
                drawShield(
                    ctx,
                    in: CGRect(x: cursor + 4, y: (height - shield) / 2, width: shield, height: shield),
                    severe: exit == .severe, color: color(.critical, input: input)
                )
            }
            return true
        }
        image.isTemplate = input.isPlain
        return image
    }

    /// 多个数值时的一列：小标签在上、数值在下，两行居中对齐
    @MainActor
    private struct Column {
        let label: NSAttributedString
        let value: NSAttributedString
        let width: CGFloat

        init(_ item: Value, input: Input) {
            // 标签总是中性色（深色菜单栏为白、浅色为黑），数值要提醒时才上色
            let base = StatusIconRenderer.color(.calm, input: input)
            let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
            label = NSAttributedString(string: item.label, attributes: [
                .font: labelFont,
                .foregroundColor: base.withAlphaComponent(0.7 * item.emphasis),
                .kern: 0.2,
            ])
            let valueColor = StatusIconRenderer.color(item.tone, input: input).withAlphaComponent(item.emphasis)
            value = NSAttributedString(string: item.text, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: valueColor,
            ])
            width = ceil(max(label.size().width, value.size().width))
        }

        func draw(at x: CGFloat, height: CGFloat) {
            let labelSize = label.size()
            let valueSize = value.size()
            label.draw(at: CGPoint(x: x + (width - labelSize.width) / 2, y: 0.5))
            value.draw(at: CGPoint(x: x + (width - valueSize.width) / 2, y: height - valueSize.height + 0.5))
        }
    }

    /// 宽裕时是菜单栏自己的黑或白，要提醒时按深浅各取一套
    private static func color(_ tone: UsageTone, input: Input) -> NSColor {
        guard tone != .calm else { return input.onDarkMenuBar ? .white : .black }
        return NSColor(hex: input.onDarkMenuBar ? tone.hex : tone.hexOnLight)
    }

    /// 和面板图标同一套语言：圆角细线、浅填充，中间是叹号。IPv6 直连时填满
    private static func drawShield(_ ctx: CGContext, in rect: CGRect, severe: Bool, color: NSColor) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY + 0.7))
        path.addLine(to: CGPoint(x: rect.maxX - 0.9, y: rect.minY + 2.6))
        path.addLine(to: CGPoint(x: rect.maxX - 0.9, y: rect.minY + rect.height * 0.52))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.maxY - 0.55),
            control: CGPoint(x: rect.maxX - 1.1, y: rect.maxY - 1.5)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + 0.9, y: rect.minY + rect.height * 0.52),
            control: CGPoint(x: rect.minX + 1.1, y: rect.maxY - 1.5)
        )
        path.addLine(to: CGPoint(x: rect.minX + 0.9, y: rect.minY + 2.6))
        path.closeSubpath()

        ctx.setLineWidth(severe ? 1.45 : 1.15)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.addPath(path)
        ctx.setFillColor(color.withAlphaComponent(severe ? 0.85 : 0.22).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(color.cgColor)
        ctx.strokePath()

        let mark = severe ? NSColor.white : color
        ctx.setStrokeColor(mark.cgColor)
        ctx.setFillColor(mark.cgColor)
        ctx.move(to: CGPoint(x: rect.midX, y: rect.midY - 2.15))
        ctx.addLine(to: CGPoint(x: rect.midX, y: rect.midY + 0.35))
        ctx.strokePath()
        ctx.fillEllipse(in: CGRect(x: rect.midX - 0.7, y: rect.midY + 1.35, width: 1.4, height: 1.4))
    }

    private static func drawMascotWithShield(_ ctx: CGContext, _ input: Input, color: NSColor) {
        // 在透明图层里画：让出缝隙只擦掉 Clawd，不会擦到菜单栏
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        drawMascot(ctx, input.frame, color: color)
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        ctx.addPath(HeldShield.path())
        ctx.setLineWidth(HeldShield.gap * 2)
        ctx.setLineJoin(.miter)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
        ctx.addPath(HeldShield.path(holes: HeldShield.alert))
        ctx.setFillColor(Self.color(.critical, input: input).cgColor)
        ctx.fillPath()
        ctx.endTransparencyLayer()
    }

    private static func drawLogo(_ ctx: CGContext, color: NSColor) {
        let rect = CGRect(x: 0.5, y: 1.5, width: 15, height: 15)
        let path = SVGShape(path: ClaudeBrand.logoPath, viewBox: ClaudeBrand.logoViewBox).path(in: rect)
        ctx.addPath(path.cgPath)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
    }

    /// 这一帧 Clawd 的像素（已按位移摆好，未裁切）
    private static func mascotPath(_ frame: MascotFrame) -> CGPath {
        let box = mascotBox, unit = mascotUnit
        let origin = CGPoint(x: box.minX + CGFloat(frame.x) * 2 * unit.width, y: box.minY + CGFloat(frame.offset) * 2 * unit.height)
        return Mascot.path(frame.pose, origin: origin, unit: unit).cgPath
    }

    /// Clawd 只在画框里看得见：往下沉时被地面挡住，从左边走进来时被左缘挡住，从上方落下时被画框顶部挡住。
    /// 1pt × 2pt 的整数像素，Retina 下边缘锐利。
    private static func drawMascot(_ ctx: CGContext, _ frame: MascotFrame, color: NSColor) {
        let box = mascotBox, unit = mascotUnit
        let cell = CGSize(width: 2 * unit.width, height: 2 * unit.height)
        // 尘土、影子在最下面一行，官方用灰色。尘土那两格盖住原来的内容（蹲下时的手）。
        let ground = box.minY + 2 * cell.height
        let dim = color.withAlphaComponent(0.5)
        var poofCells: [CGRect] = []
        if frame.poof != nil, frame.offset > 0 {
            poofCells = [0, 8].map { CGRect(x: box.minX + CGFloat($0) * cell.width, y: ground, width: cell.width, height: cell.height) }
        }

        ctx.saveGState()
        ctx.addRect(box)
        poofCells.forEach { ctx.addRect($0) }
        ctx.clip(using: .evenOdd)
        ctx.addPath(mascotPath(frame))
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        if let poof = frame.poof {
            for cell in poofCells {
                // 画框比看得见的部分往左多一列空像素：尘土跟着 Clawd 的中线往右挪半格
                drawPoof(ctx, poof, at: CGPoint(x: cell.midX + 0.5, y: cell.midY), color: dim)
            }
        }
        if let shadow = frame.shadow {
            let (column, count) = shadow == .wide ? (3, 3) : (4, 1)
            ctx.setFillColor(dim.cgColor)
            ctx.fill(CGRect(
                x: box.minX + CGFloat(column) * cell.width, y: box.maxY - cell.height / 8,
                width: CGFloat(count) * cell.width, height: cell.height / 8
            ))
        }
    }

    /// 「·」是一个点，「~」是一小段波浪
    private static func drawPoof(_ ctx: CGContext, _ poof: MascotFrame.Poof, at center: CGPoint, color: NSColor) {
        switch poof {
        case .dot:
            ctx.setFillColor(color.cgColor)
            ctx.fill(CGRect(x: center.x - 0.5, y: center.y - 0.5, width: 1, height: 1))
        case .wave:
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(0.8)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: center.x - 1.1, y: center.y + 0.2))
            ctx.addQuadCurve(to: center, control: CGPoint(x: center.x - 0.55, y: center.y - 0.9))
            ctx.addQuadCurve(to: CGPoint(x: center.x + 1.1, y: center.y - 0.2), control: CGPoint(x: center.x + 0.55, y: center.y + 0.9))
            ctx.strokePath()
        }
    }

    private static func drawRing(_ ctx: CGContext, in rect: CGRect, fraction: Double, color: NSColor) {
        let lineWidth: CGFloat = 2.2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = rect.width / 2 - lineWidth / 2 - 0.5
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(color.withAlphaComponent(0.25).cgColor)
        ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.strokePath()
        let f = min(1, max(0, fraction))
        guard f > 0.005 else { return }
        ctx.setStrokeColor(color.cgColor)
        ctx.addArc(center: center, radius: radius, startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 2 * f, clockwise: false)
        ctx.strokePath()
    }

    private static func drawBar(_ ctx: CGContext, _ rect: CGRect, fraction: Double, color: NSColor) {
        let radius = rect.height / 2
        ctx.setFillColor(color.withAlphaComponent(0.25).cgColor)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
        let f = min(1, max(0, fraction))
        guard f > 0.01 else { return }
        var fill = rect
        fill.size.width = max(rect.height, rect.width * f)
        ctx.setFillColor(color.cgColor)
        ctx.addPath(CGPath(roundedRect: fill, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1
        )
    }
}
