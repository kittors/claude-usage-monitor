import SwiftUI

/// 一串点连成的平滑曲线，和它下面到底边为止的那一块
enum SoftHill {
    /// 上沿
    static func edge(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first, points.count > 1 else { return path }
        path.move(to: first)
        addCurve(points, to: &path)
        return path
    }

    /// 上沿下面填到 `bottom` 为止
    static func path(_ points: [CGPoint], bottom: CGFloat) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last, last.x > first.x else { return path }
        path.move(to: CGPoint(x: first.x, y: bottom))
        path.addLine(to: first)
        addCurve(points, to: &path)
        path.addLine(to: CGPoint(x: last.x, y: bottom))
        path.closeSubpath()
        return path
    }

    /// 两点之间用单调三次曲线（Steffen 方法，和 d3 的 monotoneX 一样），
    /// 只会在这两个点的高低之间，不会冲出去画出比实际更高或更低的弯
    private static func addCurve(_ p: [CGPoint], to path: inout Path) {
        guard p.count > 2 else {
            p.dropFirst().forEach { path.addLine(to: $0) }
            return
        }
        let n = p.count
        let h = (0..<(n - 1)).map { max(p[$0 + 1].x - p[$0].x, 0.001) }
        let slope = (0..<(n - 1)).map { (p[$0 + 1].y - p[$0].y) / h[$0] }
        func sign(_ v: CGFloat) -> CGFloat { v > 0 ? 1 : (v < 0 ? -1 : 0) }
        /// 两端的切线：照着旁边那段推，再限住大小、方向和那一段一致
        func end(_ s: CGFloat, _ neighbor: CGFloat) -> CGFloat {
            let t = (3 * s - neighbor) / 2
            if sign(t) != sign(s) { return 0 }
            return abs(t) > 3 * abs(s) ? 3 * s : t
        }
        var tangent = [CGFloat](repeating: 0, count: n)
        for i in 1..<(n - 1) {
            let mean = (slope[i - 1] * h[i] + slope[i] * h[i - 1]) / (h[i - 1] + h[i])
            tangent[i] = (sign(slope[i - 1]) + sign(slope[i])) * min(abs(slope[i - 1]), abs(slope[i]), abs(mean) / 2)
        }
        tangent[0] = end(slope[0], tangent[1])
        tangent[n - 1] = end(slope[n - 2], tangent[n - 2])
        for i in 0..<(n - 1) {
            let dx = h[i] / 3
            path.addCurve(
                to: p[i + 1],
                control1: CGPoint(x: p[i].x + dx, y: p[i].y + dx * tangent[i]),
                control2: CGPoint(x: p[i + 1].x - dx, y: p[i + 1].y - dx * tangent[i + 1])
            )
        }
    }
}
