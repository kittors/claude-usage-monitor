import Foundation

/// 限额的颜色档，看的是「会不会提前用完」，不是单看百分比：第 5 天用了 26% 很宽裕，第 1 天用了 26% 就太快了。
public enum UsageTone: Int, Sendable, Equatable, Comparable {
    /// 宽裕：离安全线还远
    case calm
    /// 快到安全线，或者已经用了八成
    case near
    /// 超过安全线，或者已经用了九成
    case over
    /// 快用完了
    case critical

    public static func < (a: UsageTone, b: UsageTone) -> Bool { a.rawValue < b.rawValue }

    /// 用到安全线的这么多时开始提醒
    static let nearShare = 0.85

    /// 和安全线比，再和还剩多少比，取更严重的那个。没有安全线（窗口还没开始、已经重置）时只看还剩多少
    public static func tone(for usage: Double, line: LimitPace.Line? = nil) -> UsageTone {
        let left: UsageTone = switch usage {
        case ..<0.8: .calm
        case ..<0.9: .near
        case ..<0.95: .over
        default: .critical
        }
        guard let line, !line.settling else { return left }
        let pace: UsageTone = line.isExceeded(by: usage) ? .over : (usage > line.fraction * nearShare ? .near : .calm)
        return max(left, pace)
    }

    /// 深色背景（面板、深色菜单栏）上的颜色，0xRRGGBB
    public var hex: UInt32 {
        switch self {
        case .calm: 0x6CC08B
        case .near: 0xE3A24B
        case .over: 0xE8833F
        case .critical: 0xF0655A
        }
    }

    /// 浅色菜单栏上的警示色：压暗到在白色和天蓝色壁纸上都看得清（对比度至少 3.5）。宽裕时不上色，用菜单栏自己的黑白
    public var hexOnLight: UInt32 {
        switch self {
        case .calm: 0x000000
        case .near: 0x7A4700
        case .over: 0x9A3A00
        case .critical: 0xB0160E
        }
    }
}
