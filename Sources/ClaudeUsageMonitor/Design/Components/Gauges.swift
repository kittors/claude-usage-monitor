import SwiftUI

/// 细进度条（单色填充）
struct ThinBar: View {
    var fraction: Double
    var color: Color = Palette.accent
    var height: CGFloat = 4
    var delay: Double = 0.08

    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                if fraction > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, geo.size.width * min(1, max(0, shown))))
                }
            }
        }
        .frame(height: height)
        .modifier(GrowingValue(target: fraction, delay: delay, shown: $shown))
    }
}

/// 极简柱状图：无坐标轴
struct MiniBars: View {
    var values: [Double]
    var highlightIndex: Int?
    /// 从这一根起属于当前选中的周期，比周期外的亮一些
    var periodStart: Int?
    /// 指着的那一根
    var hovered: Int?

    static let spacing: CGFloat = 2

    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { geo in
            let width = Self.barWidth(geo.size.width, count: values.count)
            let maxValue = max(values.max() ?? 0, 0.0001)
            HStack(alignment: .bottom, spacing: Self.spacing) {
                ForEach(values.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: min(2, width / 2), style: .continuous)
                        .fill(barColor(i))
                        .frame(width: width, height: max(1.5, geo.size.height * values[i] / maxValue * shown))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .modifier(GrowingValue(target: 1, delay: 0.12, shown: $shown))
    }

    static func barWidth(_ width: CGFloat, count: Int) -> CGFloat {
        max(1, (width - spacing * CGFloat(max(0, count - 1))) / CGFloat(max(1, count)))
    }

    /// 横向位置落在第几根
    static func index(at x: CGFloat, width: CGFloat, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return min(count - 1, max(0, Int(x / (barWidth(width, count: count) + spacing))))
    }

    /// 第 i 根占的那一小条，说明的箭头对着它
    static func region(_ i: Int, width: CGFloat, height: CGFloat, count: Int) -> CGRect {
        let bar = barWidth(width, count: count)
        return CGRect(x: CGFloat(i) * (bar + spacing), y: 0, width: bar, height: height)
    }

    /// 指针所在（没有时是今天）用强调色；当前周期里的天比周期外的亮一些
    private func barColor(_ i: Int) -> Color {
        if hovered == i || (hovered == nil && i == highlightIndex) { return Palette.accent }
        let inPeriod = periodStart.map { i >= $0 } ?? true
        return Color.white.opacity(inPeriod ? 0.34 : 0.14)
    }
}
