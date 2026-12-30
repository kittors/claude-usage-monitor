import AppKit
import Testing
import UsageCore
@testable import ClaudeUsageMonitor

private let open = Date(timeIntervalSince1970: 1_798_000_000)
private let end = open.addingTimeInterval(LimitPace.weekWindow)
private func at(_ days: Double) -> Date { open.addingTimeInterval(days * 86_400) }

@Test func aWholeWeekHasSevenDaysAndMarksToday() {
    let trace = LimitTrace(start: open, end: end, isWeekly: true, points: [], samples: [])
    let days = trace.days(now: at(4.2))
    #expect(days.count == 7)
    #expect(days.firstIndex { $0.isToday } == 4)
    #expect(days.first?.start == open)
    #expect(days.last?.end == end)
    #expect(abs(trace.safeLine(at: at(4.2)) - 5.0 / 7) < 1e-9)
}

@Test func aChartThatStartsMidweekKeepsOnlyTheDaysLeft() {
    // 官方在第 4 天中午重置：图从那时画起，第一天只有半截，安全线仍然按整周算
    let trace = LimitTrace(start: at(3.5), end: end, restarted: true, isWeekly: true, points: [], samples: [])
    let days = trace.days(now: at(4.1))
    #expect(days.count == 4)
    #expect(days.first?.start == at(3.5))
    #expect(days.first?.middle == at(3.5))
    #expect(days.firstIndex { $0.isToday } == 1)
    #expect(trace.share(at(3.5)) == 0)
    #expect(abs(trace.safeLine(at: at(3.6)) - 4.0 / 7) < 1e-9)
    // 5 小时没有「天」
    #expect(LimitTrace(start: open, end: at(5.0 / 24), isWeekly: false, points: [], samples: []).days(now: open).isEmpty)
}

@Test func readingsAreExactOnlyBetweenEqualOfficialNumbers() {
    let samples = [LimitSample(at: at(1), percent: 10), LimitSample(at: at(2), percent: 10), LimitSample(at: at(3), percent: 20)]
    let points = LimitTrend.points(start: open, end: end, now: at(3.5), samples: samples, curve: nil)
    let trace = LimitTrace(start: open, end: end, isWeekly: true, points: points, samples: samples)
    #expect(trace.reading(at: at(1.5))?.percent == 10)
    #expect(trace.reading(at: at(1.5))?.exact == true)
    #expect(trace.reading(at: at(2.5))?.percent == 15)
    #expect(trace.reading(at: at(2.5))?.exact == false)
    #expect(trace.reading(at: at(3.4))?.percent == 20)
    #expect(trace.reading(at: at(3.4))?.exact == true)
    #expect(trace.reading(at: at(4)) == nil || trace.reading(at: at(4))?.percent == 20)
}

@MainActor
@Test func theMenuBarIconFollowsTheMenuBarUntilSomethingNeedsAttention() {
    func input(_ tone: UsageTone, exit: StatusIconRenderer.ExitAlert? = nil) -> StatusIconRenderer.Input {
        .init(icon: .mascot, style: .iconPercent, values: [.init(label: "", text: "26%", fraction: 0.26, tone: tone)],
              primary: .init(fraction: 0.26, tone: tone), secondary: .init(fraction: 0), tone: tone, exit: exit)
    }
    #expect(StatusIconRenderer.image(input(.calm)).isTemplate)
    #expect(!StatusIconRenderer.image(input(.near)).isTemplate)
    #expect(!StatusIconRenderer.image(input(.calm, exit: .risk)).isTemplate)
    // 盾牌只占危险时的位置
    #expect(StatusIconRenderer.image(input(.calm)).size.width < StatusIconRenderer.image(input(.calm, exit: .risk)).size.width)
}

@MainActor
@Test func onlyADangerousExitShowsTheShield() {
    typealias Alert = StatusIconRenderer.ExitAlert
    for shield in [MenuShield.none, .safe, .loading] { #expect(Alert(shield, enabled: true) == nil) }
    #expect(Alert(.risk, enabled: true) == .risk)
    #expect(Alert(.risk, enabled: false) == nil)
    // IPv6 直连关了「出口安全」也要警告
    #expect(Alert(.severe, enabled: false) == .severe)
}
