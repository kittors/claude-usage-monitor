import Foundation

/// 某个限额一次官方同步的读数
public struct LimitSample: Sendable, Equatable, Codable {
    public var at: Date
    /// 官方的整数百分比，和面板上显示的一样
    public var percent: Int

    public init(at: Date, percent: Int) {
        self.at = at
        self.percent = percent
    }
}

/// 各个限额在当前窗口里的官方读数，用来画走势。换了窗口就从头记
public struct LimitHistory: Sendable, Equatable, Codable {
    public struct Window: Sendable, Equatable, Codable {
        /// 这个窗口的重置时间
        public var end: Date
        /// 按时间排好
        public var samples: [LimitSample]
    }

    public private(set) var windows: [String: Window] = [:]

    public init() {}

    /// 记一次读数。百分比没变时只把上一次的时间往后移：一个数字最多留头尾两次，一周也就两百来条
    public mutating func note(_ id: String, _ sample: LimitSample, resetsAt end: Date) {
        guard var window = windows[id], abs(window.end.timeIntervalSince(end)) < 60 else {
            windows[id] = Window(end: end, samples: [sample])
            return
        }
        window.end = end
        // 比最后一次还早的（升级时补记以前存下的读数）插到它该在的位置
        guard let last = window.samples.last, sample.at > last.at else {
            if !window.samples.contains(where: { $0.at == sample.at }) {
                window.samples.append(sample)
                window.samples.sort { $0.at < $1.at }
                windows[id] = window
            }
            return
        }
        let n = window.samples.count
        if n >= 2, window.samples[n - 1].percent == sample.percent, window.samples[n - 2].percent == sample.percent {
            window.samples[n - 1] = sample
        } else {
            window.samples.append(sample)
        }
        windows[id] = window
    }

    /// 已经结束的窗口不再有用
    public mutating func prune(now: Date) {
        windows = windows.filter { $0.value.end > now }
    }

    /// 这个窗口里的读数
    public func samples(_ id: String, windowEnding end: Date) -> [LimitSample] {
        guard let window = windows[id], abs(window.end.timeIntervalSince(end)) < 60 else { return [] }
        return window.samples
    }
}

/// 一个窗口里本机消耗随时间的分布，按固定的时长分格
public struct SpendCurve: Sendable, Equatable {
    public var start: Date
    public var step: TimeInterval
    public var costs: [Double]

    public init(start: Date, step: TimeInterval, costs: [Double]) {
        self.start = start
        self.step = step
        self.costs = costs
    }

    /// 从 a 到 b 花了多少。落在格子中间时按时间折算
    public func total(from a: Date, to b: Date) -> Double {
        let lo = max(0, a.timeIntervalSince(start) / step)
        let hi = min(Double(costs.count), b.timeIntervalSince(start) / step)
        guard hi > lo else { return 0 }
        var sum = 0.0
        for i in Int(lo)..<min(costs.count, Int(hi.rounded(.up))) {
            sum += costs[i] * max(0, min(hi, Double(i + 1)) - max(lo, Double(i)))
        }
        return sum
    }

    public static func + (a: SpendCurve, b: SpendCurve) -> SpendCurve {
        guard a.start == b.start, a.step == b.step, a.costs.count == b.costs.count else { return a }
        return SpendCurve(start: a.start, step: a.step, costs: zip(a.costs, b.costs).map { $0 + $1 })
    }
}

/// 限额在当前窗口里的走势。每次官方同步的那一刻用官方的百分比，两次同步之间没有数字，
/// 按本机消耗的快慢连起来；右端总是最近一次的官方数字
public enum LimitTrend {
    public struct Point: Sendable, Equatable {
        public var t: Date
        public var fraction: Double

        public init(t: Date, fraction: Double) {
            self.t = t
            self.fraction = fraction
        }
    }

    /// - restartedAt: 官方中途重置过时估计的时刻，落在前后两次读数之间才用
    public static func points(start: Date, end: Date, now: Date, samples: [LimitSample],
                              curve: SpendCurve?, restartedAt: Date? = nil) -> [Point] {
        let step = curve?.step ?? end.timeIntervalSince(start) / 168
        let known = samples.filter { $0.at > start && $0.at <= now }.sorted { $0.at < $1.at }
        guard let last = known.last, step > 0 else { return [] }

        var points = [Point(t: start, fraction: 0)]
        /// 从上一个点连到 (t, fraction)：中间每格取一个点，涨多少按这一段里的消耗分
        func rise(to t: Date, _ fraction: Double) {
            guard let from = points.last, t > from.t else { return }
            let spent = curve?.total(from: from.t, to: t) ?? 0
            var next = start.addingTimeInterval((from.t.timeIntervalSince(start) / step).rounded(.down) * step + step)
            while next < t {
                let share = spent > 0
                    ? (curve?.total(from: from.t, to: next) ?? 0) / spent
                    : next.timeIntervalSince(from.t) / t.timeIntervalSince(from.t)
                points.append(Point(t: next, fraction: from.fraction + (fraction - from.fraction) * share))
                next = next.addingTimeInterval(step)
            }
            points.append(Point(t: t, fraction: fraction))
        }
        for (i, sample) in known.enumerated() {
            let fraction = Double(sample.percent) / 100
            // 低了一截：官方中途重置过，先掉到 0 再从 0 涨上来
            if i > 0, Double(known[i - 1].percent - sample.percent) >= MidweekReset.minimumDrop {
                let before = known[i - 1].at
                let at = restartedAt.flatMap { $0 > before && $0 < sample.at ? $0 : nil }
                    ?? before.addingTimeInterval(sample.at.timeIntervalSince(before) / 2)
                rise(to: at, Double(known[i - 1].percent) / 100)
                points.append(Point(t: at, fraction: 0))
            }
            rise(to: sample.at, fraction)
        }
        if now > last.at { points.append(Point(t: now, fraction: Double(last.percent) / 100)) }
        return points
    }

    /// 从官方中途重置的地方断开：最后一段是现在这份额度，前面的已经不算数了
    public static func segments(_ points: [Point]) -> [[Point]] {
        var segments: [[Point]] = []
        for point in points {
            if let last = segments.last?.last, point.t > last.t || point.fraction >= last.fraction {
                segments[segments.count - 1].append(point)
            } else {
                segments.append([point])
            }
        }
        return segments
    }

    /// 某一刻的高度。`points` 按时间排好；正好落在中途重置那一刻时取重置之后的
    public static func fraction(at t: Date, in points: [Point]) -> Double? {
        guard let first = points.first, let last = points.last, t >= first.t, t <= last.t else { return nil }
        guard let i = points.lastIndex(where: { $0.t <= t }), i + 1 < points.count else { return last.fraction }
        let a = points[i], b = points[i + 1]
        let span = b.t.timeIntervalSince(a.t)
        return span > 0 ? a.fraction + (b.fraction - a.fraction) * t.timeIntervalSince(a.t) / span : b.fraction
    }
}

/// 照最近的速度往后推：到重置时大约用到多少，会不会提前用完。这是推算，不是官方数字
public struct LimitForecast: Sendable, Equatable {
    /// 到重置时用到多少，最多 1
    public var atReset: Double
    /// 提前用完的时刻；用不完时为 nil
    public var runsOut: Date?
    private var from: LimitTrend.Point
    private var perSecond: Double

    /// 每周看近 24 小时，白天和夜里都算在内；5 小时看近 1 小时
    public static let weeklyLookback: TimeInterval = 86_400
    public static let fiveHourLookback: TimeInterval = 3600

    /// 窗口开始还不到 `lookback` 时也按这么久算：刚开始几分钟的消耗不会被放大
    public init?(points: [LimitTrend.Point], end: Date, lookback: TimeInterval) {
        guard let last = points.last, last.t < end, lookback > 0 else { return nil }
        let before = LimitTrend.fraction(at: last.t.addingTimeInterval(-lookback), in: points) ?? points.first?.fraction ?? 0
        from = last
        perSecond = max(0, last.fraction - before) / lookback
        let total = last.fraction + perSecond * end.timeIntervalSince(last.t)
        atReset = min(1, total)
        runsOut = total >= 1 && perSecond > 0 ? last.t.addingTimeInterval(max(0, 1 - last.fraction) / perSecond) : nil
        // 正好在重置那一刻用完不算提前
        if let at = runsOut, at >= end { runsOut = nil }
    }

    /// 之后某一刻大约用到多少
    public func fraction(at t: Date) -> Double {
        min(1, from.fraction + perSecond * max(0, t.timeIntervalSince(from.t)))
    }
}
