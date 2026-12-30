import Foundation
import UsageCore

/// 一行限额（弹窗、菜单栏与通知共用），数值全部来自官方接口。
struct LimitRow: Identifiable, Equatable {
    enum Reset: Equatable {
        /// 5 小时：倒计时
        case countdown(Date)
        /// 每周：星期与时刻
        case weekday(Date)
        /// 已到重置时间，正在等待同步新窗口的数据
        case elapsed
        /// 当前没有进行中的 5 小时窗口
        case idle
        case none
    }

    let id: String
    let title: String
    /// 简洁显示和收起后的摘要里用的短名字：5 小时、本周、Fable
    let shortTitle: String
    /// 与官方显示一致的整数百分比
    let percent: Int
    let reset: Reset
    /// 精确的重置时间（悬停提示用）
    var resetsAt: Date?

    var fraction: Double { Double(percent) / 100 }

    /// 安全线：5 小时按时间连续推进，每周按天。窗口已经过去或没有进行中的窗口时为 nil。
    func paceLine(now: Date) -> LimitPace.Line? {
        switch reset {
        case .countdown(let resetsAt): LimitPace.fiveHour(resetsAt: resetsAt, now: now)
        case .weekday(let resetsAt): LimitPace.weekly(resetsAt: resetsAt, now: now)
        case .elapsed, .idle, .none: nil
        }
    }
}

extension LimitRow {
    /// 颜色档：离安全线多远、还剩多少
    func tone(now: Date = Date()) -> UsageTone {
        UsageTone.tone(for: fraction, line: paceLine(now: now))
    }
}

/// 一个限额在当前窗口里的走势
struct LimitTrace: Equatable {
    /// 图从哪里开始：窗口的开头；官方中途重置过时是重置的那一刻，之前用的已经不算，图上不留断口
    var start: Date
    var end: Date
    /// 官方中途重置过
    var restarted = false
    /// 每周按天走安全线，5 小时随时间走
    var isWeekly: Bool
    var points: [LimitTrend.Point]
    /// 这个窗口里的官方读数，按时间排好
    var samples: [LimitSample]
    /// 这个限额管着的本机消耗
    var curve: SpendCurve?

    /// 照最近的速度推到重置
    var forecast: LimitForecast? {
        LimitForecast(points: points, end: end, lookback: isWeekly ? LimitForecast.weeklyLookback : LimitForecast.fiveHourLookback)
    }

    /// 某一刻用了多少。前后两次官方读数一样时就是那个数，不一样时按走势取，不算准确
    func reading(at t: Date) -> (percent: Int, exact: Bool)? {
        let before = samples.last { $0.at <= t }
        let after = samples.first { $0.at >= t }
        if let before, before.percent == (after ?? before).percent { return (before.percent, true) }
        if t <= start { return (0, true) }
        return LimitTrend.fraction(at: t, in: points).map { (Int(($0 * 100 + 1e-6).rounded(.down)), false) }
    }

    /// 每周的七天，一天从重置的那个时刻算到第二天的同一时刻。图从中途开始时，第一天只有剩下的半截
    struct Day: Equatable {
        var start: Date
        var end: Date
        /// 这一整天的正中，落在哪天就写星期几
        var middle: Date
        var isToday: Bool
    }

    func days(now: Date) -> [Day] {
        guard isWeekly else { return [] }
        let open = end.addingTimeInterval(-LimitPace.weekWindow)
        return (0..<7).compactMap { k in
            let from = open.addingTimeInterval(Double(k) * 86_400), to = from.addingTimeInterval(86_400)
            guard to > start.addingTimeInterval(60) else { return nil }
            return Day(start: max(from, start), end: to, middle: from.addingTimeInterval(43_200), isToday: from <= now && now < to)
        }
    }

    /// 某一刻在图上的位置（0…1）
    func share(_ t: Date) -> Double {
        min(1, max(0, t.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }

    /// 某一刻的安全线。每周每 24 小时上一级，和 `LimitPace` 同一个算法
    func safeLine(at t: Date) -> Double {
        let line = isWeekly ? LimitPace.weekly(resetsAt: end, now: t) : LimitPace.fiveHour(resetsAt: end, now: t)
        return line?.fraction ?? 1
    }
}

extension UsageStore {
    /// 画走势要的数据。窗口已经过去或还没开始时为 nil
    func limitTrace(_ row: LimitRow, now: Date) -> LimitTrace? {
        guard let end = row.resetsAt, end > now, let usage = official.usage else { return nil }
        let isWeekly = row.id != "five"
        let start = end.addingTimeInterval(-(isWeekly ? LimitPace.weekWindow : LimitPace.fiveHourWindow))
        guard start < now else { return nil }
        var samples = prefs.limitHistory.samples(row.id, windowEnding: end).filter { $0.at < usage.fetchedAt }
        // 右端总是面板上的那个数字
        samples.append(LimitSample(at: usage.fetchedAt, percent: row.percent))
        let curves = snapshot?.curves
        let curve: SpendCurve? = switch row.id {
        case "five": curves?.fiveHour
        case "week": curves?.week
        default: curves?.week(model: row.shortTitle)
        }
        let points = LimitTrend.points(start: start, end: end, now: now, samples: samples, curve: curve,
                                       restartedAt: snapshot?.weeklyAllowance?.restartedAt)
        // 只画现在这份额度：重置之前的那段不要
        let segments = LimitTrend.segments(points)
        let own = segments.last ?? []
        let from = own.first?.t ?? start
        return LimitTrace(start: from, end: end, restarted: segments.count > 1, isWeekly: isWeekly, points: own,
                          samples: samples.filter { $0.at >= from }, curve: curve)
    }

    /// 当前应展示的限额行：接口提供的 5 小时、本周全部模型与按模型划分的周额度
    var limitRows: [LimitRow] {
        // 依赖 resetEpoch：到了重置时间，界面会重新取一遍，那一行归零
        _ = resetEpoch
        return official.usage.map { Self.rows(from: $0, now: Date()) } ?? []
    }

    /// 菜单栏上某一项的当前数值；还没有数据时为 nil
    func menuBarValue(_ item: MenuBarItem, money: MoneyFormat) -> StatusIconRenderer.Value? {
        let rows = limitRows
        func limit(_ row: LimitRow?) -> StatusIconRenderer.Value? {
            row.map { .init(label: item.shortLabel, text: "\($0.percent)%", fraction: $0.fraction, tone: $0.tone()) }
        }
        func cost(_ amount: Double?) -> StatusIconRenderer.Value? {
            amount.map { .init(label: item.shortLabel, text: money.compact($0), fraction: nil) }
        }
        switch item {
        case .fiveHour: return limit(rows.first { $0.id == "five" })
        case .weekly: return limit(rows.first { $0.id == "week" })
        case .model(let name): return limit(rows.first { $0.id == "scoped-\(name)" || $0.id == "family-\(name)" })
        case .todayCost: return cost(snapshot?.day.cost)
        case .weekCost: return cost(snapshot?.week?.cost)
        case .monthCost: return cost(snapshot?.billing.cost)
        case .speed:
            // 和面板上的大数字是同一个：同一个模型近 5 分钟的加权均速
            let now = Date().timeIntervalSince1970
            guard let model = speedModel(in: speedLog.models(now: now)),
                  let rate = OutputSpeed.rate(model.requests, from: now - OutputSpeed.recent, to: now)
            else { return nil }
            return .init(label: item.shortLabel, text: String(Int(rate.tokensPerSecond.rounded())), fraction: nil)
        }
    }

    /// 有单独周额度的模型（例如 Fable），可以放到菜单栏上
    var limitModels: [String] {
        limitRows.compactMap { row in
            for prefix in ["scoped-", "family-"] where row.id.hasPrefix(prefix) { return String(row.id.dropFirst(prefix.count)) }
            return nil
        }
    }

    static func rows(from usage: OfficialUsage, now: Date) -> [LimitRow] {
        var rows: [LimitRow] = []

        // 已验证的 Ultra 账号没有 5 小时限额；只展示接口实际提供的窗口。
        // 仍有窗口但尚未使用时，官方返回 0% 且没有重置时间。
        if let five = usage.fiveHour {
            let fiveTitle = L10n.tNow("5 小时", "5-hour")
            if let reset = five.resetsAt {
                rows.append(reset > now
                    ? LimitRow(id: "five", title: fiveTitle, shortTitle: fiveTitle, percent: five.percent, reset: .countdown(reset), resetsAt: reset)
                    : LimitRow(id: "five", title: fiveTitle, shortTitle: fiveTitle, percent: 0, reset: .elapsed, resetsAt: reset))
            } else {
                rows.append(LimitRow(id: "five", title: fiveTitle, shortTitle: fiveTitle, percent: five.percent, reset: .idle))
            }
        }

        if let week = usage.sevenDay {
            rows.append(weekly(id: "week", title: L10n.tNow("本周 · 全部模型", "Week · all models"), short: L10n.tNow("本周", "Week"), week, now: now))
        }
        for scoped in usage.scoped {
            let name = scoped.modelName
            rows.append(weekly(id: "scoped-\(name)", title: L10n.tNow("本周 · \(name)", "Week · \(name)"), short: name, scoped.limit, now: now))
        }
        for (name, limit) in [("Sonnet", usage.sevenDaySonnet), ("Opus", usage.sevenDayOpus)] {
            guard let limit, limit.percent > 0, !usage.scoped.contains(where: { $0.modelName.hasPrefix(name) }) else { continue }
            rows.append(weekly(id: "family-\(name)", title: L10n.tNow("本周 · \(name)", "Week · \(name)"), short: name, limit, now: now))
        }
        return rows
    }

    private static func weekly(id: String, title: String, short: String, _ limit: OfficialLimit, now: Date) -> LimitRow {
        guard let reset = limit.resetsAt else { return LimitRow(id: id, title: title, shortTitle: short, percent: limit.percent, reset: .none) }
        if reset <= now { return LimitRow(id: id, title: title, shortTitle: short, percent: 0, reset: .elapsed, resetsAt: reset) }
        return LimitRow(id: id, title: title, shortTitle: short, percent: limit.percent, reset: .weekday(reset), resetsAt: reset)
    }
}
