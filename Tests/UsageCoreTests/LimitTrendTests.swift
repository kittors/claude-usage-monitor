import Foundation
import Testing
@testable import UsageCore

private let start = Date(timeIntervalSince1970: 1_798_000_000)
private let week = LimitPace.weekWindow
private let end = start.addingTimeInterval(week)
private func at(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }

@Test func toneFollowsTheSafeLineNotJustThePercentage() throws {
    // 第 5 天安全线 71.4%：26% 很宽裕
    let day5 = try #require(LimitPace.weekly(resetsAt: end, now: at(4.5 * 24)))
    #expect(UsageTone.tone(for: 0.26, line: day5) == .calm)
    #expect(UsageTone.tone(for: 0.65, line: day5) == .near)
    #expect(UsageTone.tone(for: 0.72, line: day5) == .over)
    // 第 1 天安全线 14.3%：同样的 26% 就太快了
    let day1 = try #require(LimitPace.weekly(resetsAt: end, now: at(3)))
    #expect(UsageTone.tone(for: 0.26, line: day1) == .over)
    #expect(UsageTone.tone(for: 0.05, line: day1) == .calm)
    // 最后一天安全线是 100%，快用完了还是要提醒
    let day7 = try #require(LimitPace.weekly(resetsAt: end, now: at(6.5 * 24)))
    #expect(UsageTone.tone(for: 0.75, line: day7) == .calm)
    #expect(UsageTone.tone(for: 0.84, line: day7) == .near)
    #expect(UsageTone.tone(for: 0.92, line: day7) == .over)
    #expect(UsageTone.tone(for: 0.97, line: day7) == .critical)
}

@Test func toneIgnoresPaceWhileTheFiveHourWindowSettles() throws {
    let reset = start.addingTimeInterval(LimitPace.fiveHourWindow)
    let settling = try #require(LimitPace.fiveHour(resetsAt: reset, now: start.addingTimeInterval(600)))
    #expect(UsageTone.tone(for: 0.2, line: settling) == .calm)
    // 没有安全线时只看还剩多少
    #expect(UsageTone.tone(for: 0.6) == .calm)
    #expect(UsageTone.tone(for: 0.8) == .near)
    #expect(UsageTone.tone(for: 0.95) == .critical)
}

@Test func trendPassesThroughEveryOfficialReading() throws {
    // 头 10 小时花掉九成，之后几乎没花：线也是先陡后平
    var costs = [Double](repeating: 0, count: 168)
    costs[2] = 90
    costs[20] = 10
    let curve = SpendCurve(start: start, step: 3600, costs: costs)
    let samples = [LimitSample(at: at(30), percent: 20), LimitSample(at: at(40), percent: 26)]
    let points = LimitTrend.points(start: start, end: end, now: at(50), samples: samples, curve: curve)
    let opening = LimitTrend.Point(t: start, fraction: 0), latest = LimitTrend.Point(t: at(50), fraction: 0.26)
    #expect(points.first == opening)
    #expect(points.last == latest)
    #expect(try #require(LimitTrend.fraction(at: at(30), in: points)) == 0.2)
    #expect(try #require(LimitTrend.fraction(at: at(40), in: points)) == 0.26)
    let burst = try #require(LimitTrend.fraction(at: at(10), in: points))
    #expect(abs(burst - 0.18) < 1e-9)
    // 两次读数之间本机没有消耗（别的设备用的）：匀速连过去
    let between = try #require(LimitTrend.fraction(at: at(35), in: points))
    #expect(abs(between - 0.23) < 1e-9)
    var climbs = true
    for i in points.indices.dropFirst() {
        if points[i].t < points[i - 1].t || points[i].fraction < points[i - 1].fraction - 1e-9 { climbs = false }
    }
    #expect(climbs)
    // 还没到的时刻没有数字
    #expect(LimitTrend.fraction(at: at(60), in: points) == nil)
    #expect(LimitTrend.points(start: start, end: end, now: at(50), samples: [], curve: curve).isEmpty)
}

@Test func trendDropsToZeroAtAMidweekReset() throws {
    let samples = [LimitSample(at: at(48), percent: 95), LimitSample(at: at(50), percent: 1)]
    let points = LimitTrend.points(start: start, end: end, now: at(50), samples: samples, curve: nil, restartedAt: at(49.5))
    #expect(points.contains(.init(t: at(49.5), fraction: 0.95)))
    #expect(points.contains(.init(t: at(49.5), fraction: 0)))
    #expect(points.last == .init(t: at(50), fraction: 0.01))
    let segments = LimitTrend.segments(points)
    #expect(segments.count == 2)
    #expect(segments.first?.last == .init(t: at(49.5), fraction: 0.95))
    #expect(segments.last?.first == .init(t: at(49.5), fraction: 0))
    // 官方偶尔往回修正一两个百分点，不算重置
    let nudged = LimitTrend.points(start: start, end: end, now: at(50), samples: [.init(at: at(48), percent: 30), .init(at: at(50), percent: 29)], curve: nil)
    #expect(!nudged.dropFirst().contains { $0.fraction == 0 })
    #expect(LimitTrend.segments(nudged).count == 1)
}

@Test func historyKeepsOneWindowAndDropsRepeats() {
    var history = LimitHistory()
    for minute in 0..<30 { history.note("week", .init(at: at(24 + Double(minute) / 60), percent: 10), resetsAt: end) }
    history.note("week", .init(at: at(25), percent: 11), resetsAt: end.addingTimeInterval(0.4))
    #expect(history.samples("week", windowEnding: end).map(\.percent) == [10, 10, 11])
    // 升级时补记以前存下的读数，插到前面
    history.note("week", .init(at: at(5), percent: 3), resetsAt: end)
    history.note("week", .init(at: at(5), percent: 3), resetsAt: end)
    #expect(history.samples("week", windowEnding: end).map(\.percent) == [3, 10, 10, 11])
    // 新的一周从头记
    history.note("week", .init(at: at(169), percent: 1), resetsAt: end.addingTimeInterval(week))
    #expect(history.samples("week", windowEnding: end).isEmpty)
    #expect(history.samples("week", windowEnding: end.addingTimeInterval(week)).count == 1)
    history.prune(now: end.addingTimeInterval(week * 2))
    #expect(history.windows.isEmpty)
}

@Test func spendCurveSplitsBucketsByTime() {
    let curve = SpendCurve(start: start, step: 3600, costs: [4, 8, 0, 2])
    #expect(curve.total(from: start, to: at(4)) == 14)
    #expect(curve.total(from: at(0.5), to: at(1.5)) == 6)
    #expect(curve.total(from: at(-3), to: at(0.25)) == 1)
    #expect(curve.total(from: at(2), to: at(1)) == 0)
    #expect((curve + curve).costs == [8, 16, 0, 4])
}

@Test func forecastContinuesAtTheRecentPace() throws {
    // 前两天用了 10%，最近 24 小时用了 20%：只看最近的
    let points: [LimitTrend.Point] = [.init(t: start, fraction: 0), .init(t: at(48), fraction: 0.1), .init(t: at(72), fraction: 0.3)]
    let steady = try #require(LimitForecast(points: points, end: at(120), lookback: 86_400))
    #expect(abs(steady.atReset - 0.7) < 1e-9)
    #expect(steady.runsOut == nil)
    #expect(steady.fraction(at: at(72)) == 0.3)
    #expect(abs(steady.fraction(at: at(96)) - 0.5) < 1e-9)
    // 到周末会提前用完：用完之后停在 100%
    let short = try #require(LimitForecast(points: points, end: end, lookback: 86_400))
    #expect(short.atReset == 1)
    let runsOut = try #require(short.runsOut)
    #expect(abs(runsOut.timeIntervalSince(at(156))) < 1)
    #expect(short.fraction(at: at(160)) == 1)
}

@Test func forecastDoesNotBlowUpAnEarlyBurst() throws {
    // 刚重置 2 小时用了 5%：按一整天的量算，不是每小时 2.5%
    let burst = try #require(LimitForecast(points: [.init(t: start, fraction: 0), .init(t: at(2), fraction: 0.05)], end: end, lookback: 86_400))
    #expect(abs(burst.atReset - (0.05 + 0.05 * 166 / 24)) < 1e-9)
    // 一直没用：停在原地
    let idle = try #require(LimitForecast(points: [.init(t: start, fraction: 0.2), .init(t: at(30), fraction: 0.2)], end: end, lookback: 86_400))
    #expect(idle.atReset == 0.2)
    #expect(idle.runsOut == nil)
    #expect(LimitForecast(points: [], end: end, lookback: 86_400) == nil)
}
