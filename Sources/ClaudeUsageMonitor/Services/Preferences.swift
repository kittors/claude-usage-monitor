import Foundation
import Observation
import UsageCore

/// 订阅套餐（由服务端账号资料识别，只用于展示）
enum Plan: String, CaseIterable, Identifiable, Codable {
    case pro
    // 保留已发布版本的缓存值：Max 5x 改名为 Max，Max 20x 改名为 Ultra。
    case max = "max5x"
    case ultra = "max20x"
    case team, enterprise

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pro: "Pro"
        case .max: "Max"
        case .ultra: "Ultra"
        case .team: "Team"
        case .enterprise: "Enterprise"
        }
    }
}

enum MenuBarIcon: String, CaseIterable, Identifiable, Codable {
    case mascot, logo
    var id: String { rawValue }

    var title: String {
        switch self {
        case .mascot: L10n.tNow("Clawd 吉祥物", "Clawd")
        case .logo: L10n.tNow("Claude 标志", "Claude logo")
        }
    }
}

enum MenuBarStyle: String, CaseIterable, Identifiable, Codable {
    case icon, iconPercent, ringPercent, dualBars
    var id: String { rawValue }

    var title: String {
        switch self {
        case .icon: L10n.tNow("仅图标", "Icon")
        case .iconPercent: L10n.tNow("图标 + 数值", "Icon + values")
        case .ringPercent: L10n.tNow("圆环 + 数值", "Ring + values")
        case .dualBars: L10n.tNow("图标 + 双条", "Icon + bars")
        }
    }
}

/// 菜单栏上可以显示的数值，可以多选。按模型的周额度（例如 Fable）用模型名区分。
enum MenuBarItem: Hashable, Identifiable {
    case fiveHour
    case weekly
    case model(String)
    case todayCost
    case weekCost
    case monthCost
    /// 近 5 分钟的输出速度（tok/s），和面板上的大数字相同
    case speed

    var id: String { rawValue }

    var rawValue: String {
        switch self {
        case .fiveHour: "fiveHour"
        case .weekly: "weekly"
        case .model(let name): "model:\(name)"
        case .todayCost: "today"
        case .weekCost: "week"
        case .monthCost: "cycle"
        case .speed: "speed"
        }
    }

    init?(rawValue: String) {
        switch rawValue {
        case "fiveHour": self = .fiveHour
        case "weekly": self = .weekly
        case "today": self = .todayCost
        case "week": self = .weekCost
        case "cycle": self = .monthCost
        case "speed": self = .speed
        default:
            guard rawValue.hasPrefix("model:"), rawValue.count > 6 else { return nil }
            self = .model(String(rawValue.dropFirst(6)))
        }
    }

    /// 设置里的完整名字，也用于菜单栏的悬停说明
    var title: String {
        switch self {
        case .fiveHour: L10n.tNow("5 小时", "5-hour")
        case .weekly: L10n.tNow("本周 · 全部模型", "Week · all models")
        case .model(let name): L10n.tNow("本周 · \(name)", "Week · \(name)")
        case .todayCost: L10n.tNow("今日费用", "Today's cost")
        case .weekCost: L10n.tNow("本周费用", "This week's cost")
        case .monthCost: L10n.tNow("本月费用", "This month's cost")
        case .speed: L10n.tNow("输出速度 · 近 5 分钟", "Output speed · last 5 min")
        }
    }

    /// 菜单栏上数值上方的小标签，尽量短
    var shortLabel: String {
        switch self {
        case .fiveHour: L10n.tNow("5小时", "5H")
        case .weekly: L10n.tNow("本周", "WEEK")
        case .model(let name): L10n.tNow(name, name.uppercased())
        case .todayCost: L10n.tNow("今日", "TODAY")
        case .weekCost: L10n.tNow("本周", "WEEK")
        case .monthCost: L10n.tNow("本月", "MONTH")
        case .speed: L10n.tNow("速度", "TOK/S")
        }
    }

    var isCost: Bool {
        switch self {
        case .todayCost, .weekCost, .monthCost: true
        default: false
        }
    }

    /// 按菜单栏上的顺序排列：限额在前、费用在后、速度最后；同类之间保持原来的先后
    static func ordered(_ items: [MenuBarItem]) -> [MenuBarItem] {
        items.enumerated()
            .sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }
            .map(\.element)
    }

    /// 菜单栏上的排列顺序：限额在前（5 小时、本周、各模型），费用在后，速度最后
    var order: Int {
        switch self {
        case .fiveHour: 0
        case .weekly: 1
        case .model: 2
        case .todayCost: 3
        case .weekCost: 4
        case .monthCost: 5
        case .speed: 6
        }
    }
}

/// 面板里重置时间的写法（按系统当前时区）
enum ResetTimeStyle: String, CaseIterable, Identifiable, Codable {
    /// 周六 22:00；今天、明天写作「今天」「明天」
    case weekday
    /// 2026年10月3日 22:00
    case fullDate
    var id: String { rawValue }
}

/// 面板里一个区块显示得多详细。原始值沿用 1.6 输出速度的选项，旧的设置直接读得出来
enum PanelDetail: String, CaseIterable, Identifiable, Codable {
    case detailed
    case compact
    case hidden
    var id: String { rawValue }

    var title: String {
        switch self {
        case .detailed: L10n.tNow("详细", "Detailed")
        case .compact: L10n.tNow("简洁", "Simple")
        case .hidden: L10n.tNow("不显示", "Hidden")
        }
    }
}

/// 面板顶部出口那一行什么时候显示
enum ExitDisplay: String, CaseIterable, Identifiable, Codable {
    case always
    /// 只在出口暂停、无法确认或 IPv6 直连时显示
    case issues
    var id: String { rawValue }

    var title: String {
        switch self {
        case .always: L10n.tNow("始终", "Always")
        case .issues: L10n.tNow("异常时", "On issues")
        }
    }
}

/// 面板标题旁订阅还剩几天什么时候显示
enum SubscriptionDisplay: String, CaseIterable, Identifiable, Codable {
    case always
    /// 只在还剩 3 天以内，或者官方显示扣款失败、订阅结束时显示
    case issues
    var id: String { rawValue }

    var title: String {
        switch self {
        case .always: L10n.tNow("始终", "Always")
        case .issues: L10n.tNow("异常时", "On issues")
        }
    }
}

/// 面板里可以收起的区块
enum PanelSection {
    case limits, speed, spend
}

/// 本期消耗的统计范围。Claude 的额度按周重置，默认是本周。
enum CostSpan: String, CaseIterable, Identifiable, Codable {
    case month, week, day
    var id: String { rawValue }

    var title: String {
        switch self {
        case .month: L10n.tNow("本月周期", "This month")
        case .week: L10n.tNow("本周期", "This week")
        case .day: L10n.tNow("每日", "Today")
        }
    }

    /// 本期消耗收起后，摘要里的短名字
    var shortTitle: String {
        switch self {
        case .month: L10n.tNow("本月", "Month")
        case .week: L10n.tNow("本周", "Week")
        case .day: L10n.tNow("今日", "Today")
        }
    }
}

/// 收起来的另一个账号的那几项：扣费日是用户为它选的，其余是从它的官方数据记下的
struct AccountMemory: Codable, Equatable {
    var plan: String?
    /// 没选过扣费日时为 nil
    var billingAnchorDay: Int?
    var billingAnchorHour: Int?
    var billingAnchorMinute: Int?
    var billingAnchorSecond: Int?
    var billingStartedOn: Date?
    var weeklyResetAt: Date?
    var allowanceBasis: AllowanceBasis?
    var midweekReset: MidweekReset?
    var limitHistory: LimitHistory?
    /// 收起来的时间
    var savedAt: Date

    /// 最多记几个别的账号（按最近用过的）
    static let limit = 8
}

/// 偏好设置（`UserDefaults` 持久化）。
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences()

    @ObservationIgnored private let defaults = UserDefaults.standard

    /// 下面按账号记的几项（套餐、扣费日、重置时刻、额度比例、中途重置、限额读数）属于哪个 Claude 账号（uuid）。还没认出过账号时为 nil
    private(set) var account: String? { didSet { save(account, "account") } }
    /// 本机这几天先后登录过哪些账号：每一段从 `since` 起到下一段开始为止。换过账号才有，只留最近 8 天
    private(set) var accountSpans: [AccountSpan] {
        didSet { save(accountSpans.isEmpty ? nil : try? JSONEncoder().encode(accountSpans), "accountSpans") }
    }
    /// 正在换上另一个账号的设置：这时改扣费日不算用户选的
    @ObservationIgnored private var switchingAccount = false

    /// 最近一次从服务端识别到的套餐（启动后、首次同步前用于展示）
    var plan: Plan? { didSet { save(plan?.rawValue, "plan") } }
    var billingAnchorDay: Int {
        didSet {
            guard !switchingAccount else { return }
            save(billingAnchorDay, "billingAnchorDay")
            if !billingDayChosen { billingDayChosen = true }
            // 选的就是今天：今天刚订阅（或刚续订），从今天算起。续订的日子没变时，重新选一次也算
            let now = Date()
            billingStartedOn = UsageCalculator.isBillingDay(billingAnchorDay, on: now, calendar: .current) ? now : nil
        }
    }
    /// 在扣费日当天选了这一天的时间。选的不是当天时为 nil
    private(set) var billingStartedOn: Date? { didSet { save(billingStartedOn?.timeIntervalSince1970, "billingStartedOn") } }
    /// 用户选过每月扣费日。默认的 1 日不一定是真的扣费日，没选过就不显示订阅还剩几天、也不提醒
    private(set) var billingDayChosen: Bool
    /// 上次从每周限额记下的重置时刻。还没同步过时为 nil，周期暂时按 0:00。
    var billingAnchorHour: Int? {
        didSet {
            guard let hour = billingAnchorHour else { save(nil, "billingAnchorHour"); return }
            let clamped = min(max(0, hour), 23)
            if hour != clamped { billingAnchorHour = clamped; return }
            save(clamped, "billingAnchorHour")
        }
    }
    var billingAnchorMinute: Int? {
        didSet {
            guard let minute = billingAnchorMinute else { save(nil, "billingAnchorMinute"); return }
            let clamped = min(max(0, minute), 59)
            if minute != clamped { billingAnchorMinute = clamped; return }
            save(clamped, "billingAnchorMinute")
        }
    }
    var billingAnchorSecond: Int? {
        didSet {
            guard let second = billingAnchorSecond else { save(nil, "billingAnchorSecond"); return }
            let clamped = min(max(0, second), 59)
            if second != clamped { billingAnchorSecond = clamped; return }
            save(clamped, "billingAnchorSecond")
        }
    }
    var dataDirectory: String? { didSet { save(dataDirectory, "dataDirectory") } }
    var currency: MoneyFormat.Unit { didSet { save(currency.rawValue, "currency") } }
    /// 界面语言。默认跟随系统。
    var appLanguage: AppLanguage {
        didSet {
            save(appLanguage.rawValue, "appLanguage")
            Localization.shared.apply(appLanguage)
        }
    }
    var menuBarIcon: MenuBarIcon { didSet { save(menuBarIcon.rawValue, "menuBarIcon") } }
    var menuBarStyle: MenuBarStyle { didSet { save(menuBarStyle.rawValue, "menuBarStyle") } }
    /// 菜单栏里的 Clawd 不停地活动（动作取自 Claude Code）。默认开启。
    var menuBarAnimation: Bool { didSet { save(menuBarAnimation, "menuBarAnimation") } }
    /// 菜单栏显示哪些数值（可以多选）。默认只显示 5 小时。
    var menuBarItems: [MenuBarItem] { didSet { save(menuBarItems.map(\.rawValue), "menuBarItems") } }

    /// 菜单栏上的实际顺序：限额在前、费用在后；同类之间保持选择的先后
    var orderedMenuBarItems: [MenuBarItem] { MenuBarItem.ordered(menuBarItems) }
    /// 菜单栏数值右侧显示出口安不安全。
    var showExitSafety: Bool { didSet { save(showExitSafety, "showExitSafety") } }
    /// 本期消耗看哪一段。默认本周，因为额度按周重置。
    var costSpan: CostSpan { didSet { save(costSpan.rawValue, "costSpan") } }
    /// 上次同步到的每周限额重置时间，用来在下次同步前继续对齐本周。
    var weeklyResetAt: Date? {
        didSet {
            if let weeklyResetAt { save(weeklyResetAt.timeIntervalSince1970, "weeklyResetAt") }
            else { save(nil, "weeklyResetAt") }
        }
    }
    var warningThreshold: Double { didSet { save(warningThreshold, "warningThreshold") } }
    var notificationsEnabled: Bool { didSet { save(notificationsEnabled, "notificationsEnabled") } }
    /// 订阅到期前、订阅出问题时、Claude Code 登录到期前发通知。默认开启
    var expiryReminders: Bool { didSet { save(expiryReminders, "expiryReminders") } }
    /// 面板标题旁订阅还剩几天。默认始终显示
    var subscriptionDisplay: SubscriptionDisplay { didSet { save(subscriptionDisplay.rawValue, "subscriptionDisplay") } }
    /// 使用 Claude 官方用量接口（读取 Claude Code 的登录凭据）
    var officialUsageEnabled: Bool { didSet { save(officialUsageEnabled, "officialUsageEnabled") } }
    /// 官方用量和续期的出口。空字符串表示系统代理。
    var officialProxy: String { didSet { save(officialProxy, "officialProxy") } }
    /// Claude Code 的登录快过期时自动续期。默认开启。
    var autoRenewLogin: Bool { didSet { save(autoRenewLogin, "autoRenewLogin") } }
    /// 自动查询的最短间隔（秒）：两次自动查询至少隔这么久。默认 30 秒，可以在 10 秒到 1 小时之间自定义。
    /// 什么时候查由 Token 消耗决定（见 `AutoSyncPolicy`），这里只限制最快的频率。
    var autoSyncInterval: TimeInterval {
        didSet {
            let clamped = AutoSyncPolicy.clampedInterval(autoSyncInterval)
            if autoSyncInterval != clamped { autoSyncInterval = clamped }
            save(clamped, "autoSyncInterval")
        }
    }
    /// 点开菜单栏图标时刷新一次。默认开启。
    var refreshOnOpen: Bool { didSet { save(refreshOnOpen, "refreshOnOpen") } }
    /// 面板里重置时间的写法。默认「周六 22:00」。
    var resetTimeStyle: ResetTimeStyle { didSet { save(resetTimeStyle.rawValue, "resetTimeStyle") } }
    /// 重置时间旁显示倒计时，精确到秒、每秒刷新。默认关闭。
    var showsResetCountdown: Bool { didSet { save(showsResetCountdown, "showsResetCountdown") } }
    /// 面板里的用量限额。默认详细
    var limitsDisplay: PanelDetail { didSet { save(limitsDisplay.rawValue, "limitsDisplay") } }
    /// 面板里的输出速度。默认简洁，详细（加上并发）要在设置里打开
    var speedDisplay: PanelDetail { didSet { save(speedDisplay.rawValue, "speedDisplay") } }
    /// 面板里的本期消耗。默认详细
    var spendDisplay: PanelDetail { didSet { save(spendDisplay.rawValue, "spendDisplay") } }
    /// 面板顶部的出口一行。默认一直显示；出了问题时总会显示
    var exitDisplay: ExitDisplay { didSet { save(exitDisplay.rawValue, "exitDisplay") } }
    /// 面板里的进程一行。默认显示
    var showsProcesses: Bool { didSet { save(showsProcesses, "showsProcesses") } }
    /// 在面板里收起的区块。每个区块一项：收起一个时，别的区块不用跟着重新计算
    var limitsCollapsed: Bool { didSet { save(limitsCollapsed, "limitsCollapsed") } }
    var speedCollapsed: Bool { didSet { save(speedCollapsed, "speedCollapsed") } }
    var spendCollapsed: Bool { didSet { save(spendCollapsed, "spendCollapsed") } }
    /// 最近一次能算准每周额度的同步（官方本周百分比至少 10%）。之后某一周百分比还小时，预计先借用它
    var allowanceBasis: AllowanceBasis? {
        didSet { save(allowanceBasis.flatMap { try? JSONEncoder().encode($0) }, "allowanceBasis") }
    }
    /// 官方最近一次在一周中途重置每周限额：折算这一周的额度时，重置之前的消耗不算
    var midweekReset: MidweekReset? {
        didSet { save(midweekReset.flatMap { try? JSONEncoder().encode($0) }, "midweekReset") }
    }

    /// 各限额在当前窗口里的官方读数，面板上的走势经过这些点
    var limitHistory: LimitHistory {
        didSet { save(try? JSONEncoder().encode(limitHistory), "limitHistory") }
    }
    /// 面板上画成大图的是哪个限额（`LimitRow.id`）。没点选过时是本周
    var limitFocus: String? { didSet { save(limitFocus, "limitFocus") } }

    private init() {
        let d = UserDefaults.standard
        // 1.0 用于本地估算的设置已经不再需要
        for key in ["fiveHourBudget", "weeklyBudget", "budgetsCalibrated", "weeklyResetWeekday", "weeklyResetHour",
                    "weeklyResetMinute", "weeklyStartOverride", "weeklyResetTracker", "exchangeRate"] {
            d.removeObject(forKey: key)
        }
        account = d.string(forKey: "account")
        accountSpans = d.data(forKey: "accountSpans").flatMap { try? JSONDecoder().decode([AccountSpan].self, from: $0) } ?? []
        plan = Plan(rawValue: d.string(forKey: "plan") ?? "")
        billingDayChosen = d.object(forKey: "billingAnchorDay") != nil
        billingAnchorDay = d.object(forKey: "billingAnchorDay") as? Int ?? 1
        billingStartedOn = (d.object(forKey: "billingStartedOn") as? Double).map { Date(timeIntervalSince1970: $0) }
        billingAnchorHour = d.object(forKey: "billingAnchorHour") as? Int
        billingAnchorMinute = d.object(forKey: "billingAnchorMinute") as? Int
        billingAnchorSecond = d.object(forKey: "billingAnchorSecond") as? Int
        dataDirectory = d.string(forKey: "dataDirectory")
        currency = MoneyFormat.Unit(rawValue: d.string(forKey: "currency") ?? "") ?? .usd
        let language = AppLanguage(rawValue: d.string(forKey: "appLanguage") ?? "") ?? .system
        appLanguage = language
        // 初始化时不会触发 didSet：启动时要自己套用保存的语言，否则重启后又回到系统语言
        Localization.shared.apply(language)
        menuBarIcon = MenuBarIcon(rawValue: d.string(forKey: "menuBarIcon") ?? "") ?? .mascot
        menuBarStyle = MenuBarStyle(rawValue: d.string(forKey: "menuBarStyle") ?? "") ?? .iconPercent
        menuBarAnimation = d.object(forKey: "menuBarAnimation") as? Bool ?? true
        // 以前只能选一个数值：沿用那一个
        let savedItems = (d.stringArray(forKey: "menuBarItems") ?? d.string(forKey: "menuBarMetric").map { [$0] } ?? [])
            .compactMap(MenuBarItem.init(rawValue:))
        menuBarItems = savedItems.isEmpty ? [.fiveHour] : savedItems
        showExitSafety = d.object(forKey: "showExitSafety") as? Bool ?? true
        costSpan = CostSpan(rawValue: d.string(forKey: "costSpan") ?? "") ?? .week
        weeklyResetAt = (d.object(forKey: "weeklyResetAt") as? Double).map { Date(timeIntervalSince1970: $0) }
        warningThreshold = d.object(forKey: "warningThreshold") as? Double ?? 0.8
        notificationsEnabled = d.object(forKey: "notificationsEnabled") as? Bool ?? true
        expiryReminders = d.object(forKey: "expiryReminders") as? Bool ?? true
        subscriptionDisplay = SubscriptionDisplay(rawValue: d.string(forKey: "subscriptionDisplay") ?? "") ?? .always
        officialUsageEnabled = d.object(forKey: "officialUsageEnabled") as? Bool ?? true
        officialProxy = d.string(forKey: "officialProxy") ?? ""
        // 自动续期默认开启。1.1 之后有一版出于安全考虑统一关掉过一次，这里恢复一次，之后尊重用户自己的选择。
        if d.object(forKey: "didEnableAutoRenewByDefault") == nil {
            d.set(true, forKey: "didEnableAutoRenewByDefault")
            d.set(true, forKey: "autoRenewLogin")
            d.removeObject(forKey: "didDisableAutoRenewForSafety")
            autoRenewLogin = true
        } else {
            autoRenewLogin = d.object(forKey: "autoRenewLogin") as? Bool ?? true
        }
        // 1.2.5 及以前「自动查询」选的是几档固定频率：换成同样秒数的最短间隔，之后不再需要这一项
        if let legacy = d.string(forKey: "autoSyncMode").flatMap(AutoSyncPolicy.legacyInterval), d.object(forKey: "autoSyncInterval") == nil {
            d.set(legacy, forKey: "autoSyncInterval")
        }
        d.removeObject(forKey: "autoSyncMode")
        autoSyncInterval = AutoSyncPolicy.clampedInterval(d.object(forKey: "autoSyncInterval") as? Double ?? AutoSyncPolicy.defaultInterval)
        refreshOnOpen = d.object(forKey: "refreshOnOpen") as? Bool ?? true
        resetTimeStyle = ResetTimeStyle(rawValue: d.string(forKey: "resetTimeStyle") ?? "") ?? .weekday
        showsResetCountdown = d.object(forKey: "showsResetCountdown") as? Bool ?? false
        limitsDisplay = PanelDetail(rawValue: d.string(forKey: "limitsDisplay") ?? "") ?? .detailed
        speedDisplay = PanelDetail(rawValue: d.string(forKey: "speedDisplay") ?? "") ?? .compact
        spendDisplay = PanelDetail(rawValue: d.string(forKey: "spendDisplay") ?? "") ?? .detailed
        exitDisplay = ExitDisplay(rawValue: d.string(forKey: "exitDisplay") ?? "") ?? .always
        showsProcesses = d.object(forKey: "showsProcesses") as? Bool ?? true
        limitsCollapsed = d.bool(forKey: "limitsCollapsed")
        speedCollapsed = d.bool(forKey: "speedCollapsed")
        spendCollapsed = d.bool(forKey: "spendCollapsed")
        allowanceBasis = d.data(forKey: "allowanceBasis").flatMap { try? JSONDecoder().decode(AllowanceBasis.self, from: $0) }
        midweekReset = d.data(forKey: "midweekReset").flatMap { try? JSONDecoder().decode(MidweekReset.self, from: $0) }
        limitHistory = d.data(forKey: "limitHistory").flatMap { try? JSONDecoder().decode(LimitHistory.self, from: $0) } ?? LimitHistory()
        limitFocus = d.string(forKey: "limitFocus")
    }

    private func save(_ value: Any?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    // MARK: 按账号记的项

    /// 换成某个账号。第一次认出账号时，现有的就是它的；换了账号时把现在的收起来，换上那个账号上次的（没见过的从头记），
    /// 换回来时原样恢复。`detected` 是已经知道的新账号的套餐。返回是否真的换了
    @discardableResult
    func useAccount(_ id: String, plan detected: Plan?, at now: Date = Date()) -> Bool {
        guard account != id else { return false }
        guard let previous = account else {
            account = id
            return false
        }
        var others = Self.loadAccountMemories(defaults)
        others[previous] = AccountMemory(
            plan: plan?.rawValue, billingAnchorDay: billingDayChosen ? billingAnchorDay : nil,
            billingAnchorHour: billingAnchorHour, billingAnchorMinute: billingAnchorMinute, billingAnchorSecond: billingAnchorSecond,
            billingStartedOn: billingStartedOn,
            weeklyResetAt: weeklyResetAt, allowanceBasis: allowanceBasis, midweekReset: midweekReset,
            limitHistory: limitHistory, savedAt: now
        )
        let next = others.removeValue(forKey: id)
        // 只留最近用过的几个账号
        let kept = others.sorted { $0.value.savedAt > $1.value.savedAt }.prefix(AccountMemory.limit)
        Self.saveAccountMemories(Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) }), defaults)
        account = id
        plan = detected ?? next?.plan.flatMap(Plan.init(rawValue:))
        switchingAccount = true
        billingAnchorDay = next?.billingAnchorDay ?? 1
        switchingAccount = false
        billingDayChosen = next?.billingAnchorDay != nil
        save(next?.billingAnchorDay, "billingAnchorDay")
        billingStartedOn = next?.billingStartedOn
        billingAnchorHour = next?.billingAnchorHour
        billingAnchorMinute = next?.billingAnchorMinute
        billingAnchorSecond = next?.billingAnchorSecond
        weeklyResetAt = next?.weeklyResetAt
        allowanceBasis = next?.allowanceBasis
        midweekReset = next?.midweekReset
        limitHistory = next?.limitHistory ?? LimitHistory()
        accountSpans = AccountSpan.switching(accountSpans, from: previous, to: id, at: now)
        return true
    }

    /// 本机登录别的账号（现在这个以外）的时段：那时花的不占现在这个账号的额度
    var otherAccountSpans: [DateInterval] {
        guard let account else { return [] }
        return AccountSpan.away(from: account, in: accountSpans)
    }

    private static let accountMemoriesKey = "accountMemories"

    private static func loadAccountMemories(_ d: UserDefaults) -> [String: AccountMemory] {
        guard let data = d.data(forKey: accountMemoriesKey),
              let memories = try? JSONDecoder().decode([String: AccountMemory].self, from: data) else { return [:] }
        return memories
    }

    private static func saveAccountMemories(_ memories: [String: AccountMemory], _ d: UserDefaults) {
        guard !memories.isEmpty, let data = try? JSONEncoder().encode(memories) else {
            d.removeObject(forKey: accountMemoriesKey)
            return
        }
        d.set(data, forKey: accountMemoriesKey)
    }

    // MARK: 派生值

    /// 只读这一个区块的那一项，别的区块收起、展开时不会牵连到这里
    func isCollapsed(_ section: PanelSection) -> Bool {
        switch section {
        case .limits: limitsCollapsed
        case .speed: speedCollapsed
        case .spend: spendCollapsed
        }
    }

    func setCollapsed(_ section: PanelSection, _ collapsed: Bool) {
        switch section {
        case .limits: limitsCollapsed = collapsed
        case .speed: speedCollapsed = collapsed
        case .spend: spendCollapsed = collapsed
        }
    }

    var usageSettings: UsageSettings {
        UsageSettings(
            billingAnchorDay: billingAnchorDay,
            billingAnchorHour: billingAnchorHour ?? 0,
            billingAnchorMinute: billingAnchorMinute ?? 0,
            billingAnchorSecond: billingAnchorSecond ?? 0,
            billingStartedOn: billingStartedOn,
            weeklyReset: weeklyResetAt,
            otherAccounts: otherAccountSpans,
            calendar: .current
        )
    }

    var money: MoneyFormat {
        _ = ExchangeRates.shared.fetchedAt
        return MoneyFormat(unit: currency, rate: ExchangeRates.shared.rate(for: currency))
    }

    static var defaultDataDirectories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var roots = [home.appendingPathComponent(".claude/projects")]
        if let config = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !config.isEmpty {
            for part in config.split(separator: ",") {
                roots.insert(URL(fileURLWithPath: String(part)).appendingPathComponent("projects"), at: 0)
            }
        }
        roots.append(home.appendingPathComponent(".config/claude/projects"))
        return roots
    }

    var dataRoots: [URL] {
        if let dataDirectory, !dataDirectory.isEmpty { return [URL(fileURLWithPath: dataDirectory)] }
        return Self.defaultDataDirectories.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    var dataRootsDisplay: String {
        dataRoots.map { $0.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~") }
            .joined(separator: "\n")
    }

    var sourceSignature: String { dataRoots.map(\.path).sorted().joined(separator: "|") }
}
