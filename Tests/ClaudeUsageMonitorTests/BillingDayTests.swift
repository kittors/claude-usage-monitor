import Foundation
import Testing
@testable import ClaudeUsageMonitor

/// 选扣费日：选的是今天就从今天算起，重新选一次同一天也算；换成别的日子就不算
@MainActor
@Test func pickingTodayStartsThePeriodToday() {
    let prefs = Preferences.shared
    let calendar = Calendar.current
    let today = calendar.component(.day, from: Date())
    // 避开今天和这个月的最后几天（没有那一天的月份会按最后一天算）
    let other = today > 10 ? 5 : 15

    prefs.billingAnchorDay = other
    #expect(prefs.billingStartedOn == nil)
    prefs.billingAnchorDay = today
    let first = prefs.billingStartedOn
    #expect(first.map { calendar.isDateInToday($0) } == true)
    #expect(prefs.usageSettings.billingStartedOn == first)
    // 上个月就是这一天，今天又续订：日子没变，重新选一次就行
    prefs.billingAnchorDay = today
    let again = prefs.billingStartedOn
    #expect(again != nil)
    prefs.billingAnchorDay = other
    #expect(prefs.billingStartedOn == nil)
}
