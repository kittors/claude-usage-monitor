import Foundation

/// 一次请求从发出到回复写完。索引里按 key 去重保存，用来算输出速度
public struct RequestTiming: Sendable, Equatable {
    public var key: UInt64
    /// 请求发出（`api-request` 行的时间）
    public var start: Double
    /// 回复最后一块写完
    public var end: Double
    /// 输出 tokens，含思考
    public var output: Int64
    /// 模型表下标
    public var model: UInt16
    public var isFast: Bool
    public var isSidechain: Bool
}

/// 一次完成的请求
public struct TimedRequest: Sendable, Equatable, Identifiable {
    public var id: UInt64
    /// 模型的显示名，例如「Opus 5.5」
    public var model: String
    public var isFast: Bool
    public var start: Double
    public var end: Double
    public var output: Int
    public var isSidechain: Bool

    public init(id: UInt64, model: String, isFast: Bool = false, start: Double, end: Double, output: Int, isSidechain: Bool = false) {
        self.id = id
        self.model = model
        self.isFast = isFast
        self.start = start
        self.end = end
        self.output = output
        self.isSidechain = isSidechain
    }

    /// 生成耗时：从请求发出到回复最后一块写完，包含排队和等第一个字的时间
    public var duration: Double { end - start }
    public var rate: Double { duration > 0 ? Double(output) / duration : 0 }
}

/// 发出了、还没有回复的请求
public struct PendingRequest: Sendable, Equatable, Identifiable {
    public var id: String
    /// 模型的显示名；请求行里没写模型时为 nil
    public var model: String?
    public var start: Double

    public init(id: String, model: String?, start: Double) {
        self.id = id
        self.model = model
        self.start = start
    }
}

/// 一次请求占着并发的那段时间
public struct RequestSpan: Sendable, Equatable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

/// 一个模型最近 1 小时的请求。速度只在同一个模型里比较：Haiku 大约是 Opus 的两三倍，混在一起平均没有意义
public struct ModelSpeed: Sendable, Equatable, Identifiable {
    public var model: String
    public var isFast: Bool
    /// 最近 1 小时零 5 分钟完成的请求，按完成时刻排序
    public var requests: [TimedRequest]
    /// 正在等回复的请求，按发出时刻排序
    public var pending: [PendingRequest]

    public var id: String { Self.id(model, fast: isFast) }

    static func id(_ model: String, fast: Bool) -> String { fast ? model + "|fast" : model }
}

/// 输出速度的原始数据：最近完成的请求（按完成时刻排序）和正在等回复的请求
public struct SpeedLog: Sendable, Equatable {
    public var requests: [TimedRequest]
    public var pending: [PendingRequest]
    /// 没等到回复就结束的请求（出错重试、被中断），只算进并发
    public var unanswered: [RequestSpan]
    /// 最近一条没有发出时刻的回复：Claude Code 版本太旧，算不出速度
    public var lastUntimed: Double?

    public init(requests: [TimedRequest], pending: [PendingRequest], unanswered: [RequestSpan] = [], lastUntimed: Double? = nil) {
        self.requests = requests
        self.pending = pending
        self.unanswered = unanswered
        self.lastUntimed = lastUntimed
    }

    public static let empty = SpeedLog(requests: [], pending: [])

    /// 现在正在生成的请求，所有模型合计，最早发出的在前。超时还没回复的不再算
    public func generating(now: Double) -> [PendingRequest] {
        pending.filter { $0.start <= now && now - $0.start < OutputSpeed.pendingLimit }
    }

    /// 按模型分开，最近 1 小时输出多的在前。超时还没回复的请求不再算作生成中。
    /// 多带上 1 小时之前的 5 分钟：图表最左边那一刻的近 5 分钟均速要用到
    public func models(now: Double) -> [ModelSpeed] {
        var groups: [String: ModelSpeed] = [:]
        let from = now - OutputSpeed.span - OutputSpeed.recent
        for r in requests[OutputSpeed.firstIndex(requests, endingAfter: from)...] where r.end <= now {
            groups[ModelSpeed.id(r.model, fast: r.isFast), default: ModelSpeed(model: r.model, isFast: r.isFast, requests: [], pending: [])]
                .requests.append(r)
        }
        // 请求行里看不出是不是快速模式，算在标准模式下
        for p in generating(now: now) {
            guard let model = p.model else { continue }
            groups[ModelSpeed.id(model, fast: false), default: ModelSpeed(model: model, isFast: false, requests: [], pending: [])]
                .pending.append(p)
        }
        var ranked: [(model: ModelSpeed, output: Int)] = []
        for group in groups.values {
            var output = 0
            for r in group.requests { output += r.output }
            ranked.append((group, output))
        }
        ranked.sort { a, b in a.output != b.output ? a.output > b.output : a.model.id < b.model.id }
        return ranked.map(\.model)
    }
}

/// 输出速度 = 输出 tokens ÷ 生成耗时。生成耗时从请求发出算到回复最后一块写完，所以包含排队和等第一个字的时间。
/// 会话记录要等整条回复结束才写，拿不到生成过程中的瞬时速度
public enum OutputSpeed {
    /// 主数字看近 5 分钟
    public static let recent: TimeInterval = 300
    /// 图表和均速看最近 1 小时
    public static let span: TimeInterval = 3600
    /// 发出这么久还没有回复，不再算作生成中。Claude Code 自己等 10 分钟才超时重试，一周里最慢的一次回复是 14 分钟多
    public static let pendingLimit: TimeInterval = 900

    public struct Rate: Sendable, Equatable {
        public var output: Int
        /// 各次生成耗时之和。几个会话同时在跑时会比时间段本身长
        public var duration: Double
        public var count: Int

        /// Σ 输出 ÷ Σ 耗时：按 token 加权，几十个 token 的短回复（大部分时间在等第一个字）拉低得少
        public var tokensPerSecond: Double { duration > 0 ? Double(output) / duration : 0 }
    }

    /// 完成时刻落在 (from, to] 的请求加起来的速度。requests 按完成时刻排序
    public static func rate(_ requests: [TimedRequest], from: Double, to: Double) -> Rate? {
        var output = 0, duration = 0.0, count = 0
        var i = firstIndex(requests, endingAfter: from)
        while i < requests.count, requests[i].end <= to {
            output += requests[i].output
            duration += requests[i].duration
            count += 1
            i += 1
        }
        guard count > 0, duration > 0 else { return nil }
        return Rate(output: output, duration: duration, count: count)
    }

    /// 大数字：近 5 分钟的均速。这 5 分钟没有写完的回复时，停在最后一次回复写完的那一刻，和均速线的右端是同一个数
    public struct Latest: Sendable, Equatable {
        public var rate: Rate
        /// 往前数 5 分钟的那一刻：现在，或者最后一次回复写完的时刻
        public var at: Double
    }

    /// 最近 1 小时没有回复时为 nil
    public static func latest(_ requests: [TimedRequest], now: Double) -> Latest? {
        if let current = rate(requests, from: now - recent, to: now) { return Latest(rate: current, at: now) }
        let done = firstIndex(requests, endingAfter: now)
        guard done > 0 else { return nil }
        let last = requests[done - 1].end
        guard last > now - span, let final = rate(requests, from: last - recent, to: last) else { return nil }
        return Latest(rate: final, at: last)
    }

    /// 面板和菜单栏自动跟着哪个模型：近 5 分钟输出最多的。
    /// 正在显示的那个还在输出时，别的模型要多出一倍才换过去，差不多时不会来回跳；它停了而别的在跑，马上就换。
    /// 近 5 分钟都没有回复时不动；还没选过时取最后写完回复的那个
    public static func followed(_ models: [ModelSpeed], current: String?, now: Double) -> String? {
        var best: (id: String, output: Int)?
        var shown: Int?
        for model in models {
            let output = rate(model.requests, from: now - recent, to: now)?.output ?? 0
            if model.id == current { shown = output }
            if output > (best?.output ?? 0) { best = (model.id, output) }
        }
        if let best, best.output >= (shown ?? 0) * 2 { return best.id }
        if shown != nil { return current }
        let latest = models.max { a, b in (a.requests.last?.end ?? 0) < (b.requests.last?.end ?? 0) }
        return latest?.id
    }

    /// 均速线上的一个点：这一刻往前 5 分钟的均速
    public struct TrendPoint: Sendable, Equatable {
        public var t: Double
        public var rate: Double

        public init(t: Double, rate: Double) {
            self.t = t
            self.rate = rate
        }
    }

    /// 近 5 分钟均速随时间的变化，只在有新数据的时刻取点：开头那一刻、每次回复写完的那一刻、现在。
    /// 没有回复的时段不取点，画出来的线从上一次直接连到下一次，不会因为某 5 分钟里没有回复而断成几截，
    /// 也不会在旧回复滑出窗口、只剩一次慢回复的那几分钟里贴着底走。
    /// 最后一个点就是 `to` 时刻的近 5 分钟均速，和主数字是同一个数；那 5 分钟里没有回复时没有这个点，线停在最后一次回复
    public static func trend(_ requests: [TimedRequest], from: Double, to: Double) -> [TrendPoint] {
        guard to > from else { return [] }
        var points: [TrendPoint] = []
        func add(_ t: Double) {
            if let r = rate(requests, from: t - recent, to: t) { points.append(TrendPoint(t: t, rate: r.tokensPerSecond)) }
        }
        add(from)
        // 同一时刻写完的几次回复只取一个点：那一刻的窗口已经把它们都算进去了
        var last = from
        var i = firstIndex(requests, endingAfter: from)
        while i < requests.count, requests[i].end < to {
            let t = requests[i].end
            if t > last {
                add(t)
                last = t
            }
            i += 1
        }
        add(to)
        return points
    }

    /// 纵轴上限：大多数点都放得下，偶尔一次特别快的贴在顶上，不把其他点压扁。取 50 的整数倍，至少 150
    public static func ceiling(_ requests: [TimedRequest]) -> Double {
        let rates = requests.map(\.rate).sorted()
        guard !rates.isEmpty else { return 150 }
        let high = rates[Int(Double(rates.count - 1) * 0.95)]
        return max(150, (high * 1.15 / 50).rounded(.up) * 50)
    }

    /// 图上唯一一条参考线：不超过上限四分之三的整数
    public static func gridline(below ceiling: Double) -> Double {
        [50.0, 100, 200, 300, 500, 1000, 2000].last { $0 <= ceiling * 0.75 } ?? 50
    }

    /// 第一个完成时刻晚于 t 的下标
    static func firstIndex(_ requests: [TimedRequest], endingAfter t: Double) -> Int {
        var lo = 0, hi = requests.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if requests[mid].end <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}

/// 一分钟里的并发，按整分划分
public struct MinuteLoad: Sendable, Equatable {
    /// 这一分钟的开头
    public var start: Double
    /// 同时在等回复的请求，最多的时候有几个
    public var peak: Int
    /// 这一分钟写完的回复，和它们一共输出了多少 tokens
    public var replies: Int
    public var output: Int
}

/// 并发：同一时刻有几个请求在等回复，所有模型、会话和子代理合计。工具在运行、没有请求时不算
public struct Concurrency: Sendable, Equatable {
    /// 近 1 分钟里最多同时几个
    public var recent: Int
    /// 最近 1 小时，一分钟一格共 60 格，最后一格是还没过完的这一分钟
    public var minutes: [MinuteLoad]

    /// 最近 1 小时最高的那一格；几格一样高时取最近的
    public var peak: MinuteLoad? {
        var highest: MinuteLoad?
        for minute in minutes where minute.peak >= (highest?.peak ?? 1) { highest = minute }
        return highest
    }
}

public extension SpeedLog {
    /// 最近 1 小时每分钟的并发
    func concurrency(now: Double) -> Concurrency {
        let minute: Double = 60
        let count = Int(OutputSpeed.span / minute)
        let first = (now / minute).rounded(.down) * minute - Double(count - 1) * minute

        // 每个请求一进一出，还在等的只进不出
        var edges: [(t: Double, step: Int)] = []
        func add(_ start: Double, _ end: Double) {
            guard start <= now, end > first, end > start else { return }
            edges.append((max(start, first), 1))
            if end <= now { edges.append((end, -1)) }
        }
        let recent = requests[OutputSpeed.firstIndex(requests, endingAfter: first)...]
        for r in recent { add(r.start, r.end) }
        for s in unanswered { add(s.start, s.end) }
        for p in pending { add(p.start, p.start + OutputSpeed.pendingLimit) }
        // 同一时刻先出后进：写完一次回复紧接着发下一个请求，不算同时两个
        edges.sort { a, b in a.t != b.t ? a.t < b.t : a.step < b.step }

        // 换成一级一级的台阶：从 t 起同时有几个
        var levels: [(t: Double, count: Int)] = []
        levels.reserveCapacity(edges.count)
        var active = 0
        for edge in edges {
            active += edge.step
            levels.append((edge.t, active))
        }
        /// 从 from 起、到 to 之前，最多同时几个。正好在 from 结束的不算
        func highest(from: Double, to: Double) -> Int {
            var lo = 0, hi = levels.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if levels[mid].t <= from { lo = mid + 1 } else { hi = mid }
            }
            var peak = lo > 0 ? levels[lo - 1].count : 0
            while lo < levels.count, levels[lo].t < to {
                peak = max(peak, levels[lo].count)
                lo += 1
            }
            return peak
        }

        var minutes: [MinuteLoad] = []
        for i in 0..<count {
            let start = first + Double(i) * minute
            minutes.append(MinuteLoad(start: start, peak: highest(from: start, to: start + minute), replies: 0, output: 0))
        }
        for r in recent where r.end <= now {
            let i = Int((r.end - first) / minute)
            minutes[i].replies += 1
            minutes[i].output += r.output
        }
        return Concurrency(recent: highest(from: now - minute, to: .infinity), minutes: minutes)
    }
}

public extension UsageIndex {
    /// 交给界面画输出速度：最近完成的请求和正在等回复的请求
    func speedLog() -> SpeedLog {
        var requests: [TimedRequest] = []
        requests.reserveCapacity(timings.count)
        for t in timings.values {
            let name = PricingCatalog.info(for: models[Int(t.model)]).displayName
            requests.append(TimedRequest(
                id: t.key, model: name, isFast: t.isFast,
                start: t.start, end: t.end, output: Int(t.output), isSidechain: t.isSidechain
            ))
        }
        // 顺序固定下来：内容没变时两次结果相等，界面不用重画
        requests.sort { a, b in a.end != b.end ? a.end < b.end : a.id < b.id }
        // 复制、分叉出来的会话里有同一个请求，只算一次
        var waiting: [PendingRequest] = []
        var seen: Set<String> = []
        for s in pending.values where seen.insert(s.id).inserted {
            waiting.append(PendingRequest(id: s.id, model: s.model.map { PricingCatalog.info(for: $0).displayName }, start: s.time))
        }
        waiting.sort { a, b in a.start != b.start ? a.start < b.start : a.id < b.id }
        let failed = unanswered.values.sorted { a, b in a.start != b.start ? a.start < b.start : a.end < b.end }
        return SpeedLog(requests: requests, pending: waiting, unanswered: failed, lastUntimed: lastUntimed)
    }
}
