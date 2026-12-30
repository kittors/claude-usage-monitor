import AppKit
import Foundation
import Observation
import SwiftUI
import UsageCore

/// 后台引擎：持有增量索引，所有操作都在私有串行队列上执行。
final class UsageEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "claude-usage-monitor.engine", qos: .userInitiated)
    private var index: UsageIndex?
    private var snapshot: IndexSnapshot?
    private var dirty = true
    private var lastWrite = Date.distantPast
    private var writeScheduled = false
    let cacheURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheURL = base.appendingPathComponent("ClaudeUsageMonitor/index-v3.bin")
    }

    /// 读取磁盘缓存；返回是否命中
    func prepare(signature: String, completion: @escaping (Bool) -> Void) {
        queue.async {
            if let loaded = try? UsageIndex.read(from: self.cacheURL), loaded.sourceSignature == signature {
                self.index = loaded
                self.dirty = true
                completion(true)
            } else {
                self.index = UsageIndex(sourceSignature: signature)
                self.dirty = true
                completion(false)
            }
        }
    }

    func reset(signature: String) {
        queue.async {
            self.index = UsageIndex(sourceSignature: signature)
            self.snapshot = nil
            self.dirty = true
            try? FileManager.default.removeItem(at: self.cacheURL)
        }
    }

    /// `changed` 是变过的文件，为 nil 时走一遍整个目录
    func scan(roots: [URL], changed: Set<String>?, progress: ((Int, Int) -> Void)?, completion: @escaping (ScanStats, SpeedLog) -> Void) {
        queue.async {
            guard let index = self.index else { return }
            let stats = index.scan(roots: roots, changed: changed, progress: progress)
            if stats.changed { self.dirty = true }
            if stats.filesParsed > 0 { self.persistSoon() }
            completion(stats, index.speedLog())
        }
    }

    func compute(settings: UsageSettings, now: Date, completion: @escaping (UsageSnapshot?, Int) -> Void) {
        queue.async {
            guard let index = self.index else {
                completion(nil, 0)
                return
            }
            if self.dirty || self.snapshot == nil {
                self.snapshot = index.makeSnapshot()
                self.dirty = false
            }
            let result = self.snapshot.map { UsageCalculator.snapshot(of: $0, settings: settings, now: now) }
            completion(result, index.fileCount)
        }
    }

    /// 缓存写入节流：活跃会话时文件每秒都在变，最多每 45 秒落盘一次
    private func persistSoon() {
        let elapsed = Date().timeIntervalSince(lastWrite)
        if elapsed > 45 {
            persist()
        } else if !writeScheduled {
            writeScheduled = true
            queue.asyncAfter(deadline: .now() + (45 - elapsed)) {
                self.writeScheduled = false
                self.persist()
            }
        }
    }

    private func persist() {
        guard let index else { return }
        try? index.write(to: cacheURL)
        lastWrite = Date()
    }

    func flush() {
        queue.sync { self.persist() }
    }

    var cacheSize: Int64 {
        (try? FileManager.default.attributesOfItem(atPath: cacheURL.path)[.size] as? Int64) ?? 0
    }
}

/// 面向 UI 的数据仓库。
@MainActor
@Observable
final class UsageStore {
    enum Phase: Equatable {
        case launching
        case indexing(Double)
        case ready
        case empty
    }

    private(set) var phase: Phase = .launching
    private(set) var snapshot: UsageSnapshot?
    private(set) var lastUpdated: Date?
    private(set) var isScanning = false
    /// 每次有新数据都会 +1，驱动 Logo 的脉冲动画
    private(set) var pulse = 0
    private(set) var lastScan: ScanStats?
    private(set) var indexedFiles = 0
    /// 用户发起的刷新（点「立即刷新」或打开面板）还在进行：官方查询回来后才结束
    private(set) var isRefreshing = false
    /// 每过一个限额的重置时间 +1：用到限额行的界面随之重算，到点的那一行归零，不用等官方同步
    private(set) var resetEpoch = 0
    /// 本期订阅：按设置里的每月扣费日算，没选过扣费日时为 nil。只在跨天、换期、改扣费日时变化
    private(set) var subscriptionTerm: SubscriptionTerm?

    @ObservationIgnored let prefs: Preferences
    @ObservationIgnored let engine = UsageEngine()
    /// 官方用量（5 小时 / 每周百分比）
    let official = OfficialUsageService()
    /// 本机数据或官方数据有更新（刷新菜单栏、检查提醒）
    @ObservationIgnored var onUpdate: (() -> Void)?
    @ObservationIgnored private var watcher: SessionWatcher?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var resetTimer: Timer?
    @ObservationIgnored private var pendingScan: DispatchWorkItem?
    @ObservationIgnored private var lastScanAt = Date.distantPast
    /// 上次走一遍整个目录的时间
    @ObservationIgnored private var lastWalkAt = Date.distantPast
    /// 上次扫描之后变过的文件
    @ObservationIgnored private var changedFiles: Set<String> = []
    /// 下一次扫描要走一遍整个目录
    @ObservationIgnored private var needsWalk = true
    @ObservationIgnored private var rescanRequested = false
    @ObservationIgnored private var lastProgressPush = Date.distantPast
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    func start() {
        official.onChange = { [weak self] in self?.officialChanged() }
        official.onAccountChange = { [weak self] previous, current, plan in
            self?.accountChanged(from: previous, to: current, plan: plan)
        }
        // 按账号记的设置跟上次显示的账号对齐：1.7.3 及以前没分账号记，现有的就是这个账号的
        if let account = official.account { prefs.useAccount(account, plan: official.detectedPlan) }
        official.autoRenew = prefs.autoRenewLogin
        official.outboundProxy = OutboundProxy.parse(prefs.officialProxy)
        lastSeenSync = official.usage?.fetchedAt
        noteWeeklyReading()
        noteLimits()
        updateSubscription()
        scheduleNextReset()
        NetworkPlace.shared.proxy = official.outboundProxy
        NetworkPlace.shared.onUpdate = { [weak self] in self?.exitChecked() }
        NetworkPlace.shared.refresh()
        NetworkPlace.shared.startWatching()
        // 启动时不主动访问 Anthropic：第一次算出本机用量后，Claude Code 正在使用才查一次
        if !prefs.officialUsageEnabled { official.setEnabled(false) }
        ExchangeRates.shared.refreshIfStale()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { AppUpdate.shared.checkIfStale() }
        observeOfficialSettings()
        // 关着 App 时 Claude Code 可能换了账号：先看一眼它现在登录的是谁（只读本机配置），不等第一次查询
        official.checkClaudeCode()

        engine.prepare(signature: prefs.sourceSignature) { hadCache in
            DispatchQueue.main.async {
                if hadCache { self.recompute() } else { self.phase = .indexing(0) }
                self.scan(initial: true)
                self.startWatching()
                self.startTimer()
                self.startAutoSync()
                self.observePreferences()
                self.observeDataDirectory()
                self.observeSystem()
            }
        }
    }

    // MARK: 扫描与计算

    func refreshNow() {
        pulse += 1
        rescanNow()
        isRefreshing = requestOfficial(.manual)
    }

    /// 弹窗打开时调用：默认刷新一次（「设置 › 用量 › 打开面板时刷新」可以关闭）
    func panelOpened() {
        NetworkPlace.shared.refreshIfStale()
        // Claude Code 查到了更新的数字就先换上（只读本机文件）
        official.checkClaudeCode()
        if prefs.refreshOnOpen {
            rescanNow()
            // 上次同步之后的消耗还不够让数字变化，再查一次没有意义；等待登录时只读本地钥匙串，照常检查
            if official.state.awaitingLogin || worthCheckingOnOpen() {
                isRefreshing = requestOfficial(.opened)
            } else {
                // 刚写进日志的消耗可能还没扫到：几秒内扫到足够的新消耗就补查一次
                openCheckUntil = Date().addingTimeInterval(5)
            }
        }
        ExchangeRates.shared.refreshIfStale()
        AppUpdate.shared.checkIfStale()
    }

    private func rescanNow() {
        pendingScan?.cancel()
        pendingScan = nil
        scan()
    }

    /// 在终端中登录 Claude Code，登录完成后自动恢复官方用量
    func signInToClaudeCode() {
        guard ClaudeLogin.openInTerminal() else { return }
        official.watchForLogin()
    }

    /// `walk`：走一遍整个目录；否则只看监听到变过的那几个文件
    private func scan(initial: Bool = false, walk: Bool = true) {
        if walk { needsWalk = true }
        guard !isScanning else {
            rescanRequested = true
            return
        }
        isScanning = true
        let changed = needsWalk ? nil : changedFiles
        needsWalk = false
        changedFiles = []
        let showProgress = phase != .ready
        var progress: ((Int, Int) -> Void)?
        if showProgress {
            progress = { [weak self] done, total in
                DispatchQueue.main.async { self?.pushProgress(done: done, total: total) }
            }
        }
        engine.scan(roots: prefs.dataRoots, changed: changed, progress: progress) { [weak self] stats, speed in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isScanning = false
                self.lastScan = stats
                self.lastScanAt = Date()
                if stats.walked { self.lastWalkAt = Date() }
                self.applySpeed(speed)
                if stats.changed || self.snapshot == nil {
                    self.recompute(pulse: !initial && stats.changed)
                } else {
                    self.lastUpdated = Date()
                }
                if self.rescanRequested {
                    self.rescanRequested = false
                    self.scheduleScan(after: 1)
                }
            }
        }
    }

    private func pushProgress(done: Int, total: Int) {
        guard phase != .ready else { return }
        let now = Date()
        guard now.timeIntervalSince(lastProgressPush) > 0.05 || done == total else { return }
        lastProgressPush = now
        phase = .indexing(total > 0 ? Double(done) / Double(total) : 1)
    }

    /// 计费周期配置。重置时刻用官方每周限额（面板上的「周六 22:00」），还没同步过时用上次记下的时刻。
    /// 另带上进行中的 5 小时窗口，用来推算数字涨一格要多少消耗（只决定查询时机）；
    /// 以及每周限额的读数，预计到额度用完为止。
    func billingSettings() -> UsageSettings {
        var settings = prefs.usageSettings
        settings.weeklyReading = weeklyReading
        settings.earlierAllowance = prefs.allowanceBasis
        settings.midweekReset = prefs.midweekReset
        if let reset = official.usage?.fiveHour?.resetsAt, reset > Date() { settings.fiveHourReset = reset }
        if let reset = official.usage?.weeklyReset() ?? prefs.weeklyResetAt {
            settings.weeklyReset = reset
            let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: reset)
            if let hour = parts.hour { settings.billingAnchorHour = hour }
            if let minute = parts.minute { settings.billingAnchorMinute = minute }
            if let second = parts.second { settings.billingAnchorSecond = second }
        }
        return settings
    }

    /// 用面板上显示的整数百分比：拿它和本机消耗心算，结果和预计一致
    private var weeklyReading: WeeklyReading? {
        guard let usage = official.usage, let week = usage.sevenDay else { return nil }
        return WeeklyReading(utilization: Double(week.percent), at: usage.fetchedAt)
    }

    /// 已确定的重置时刻：当前官方数据优先，否则用上次同步记下的时刻
    var learnedResetClock: (hour: Int, minute: Int)? {
        if let clock = official.usage?.weeklyResetClock(calendar: .current) { return clock }
        if let hour = prefs.billingAnchorHour, let minute = prefs.billingAnchorMinute { return (hour, minute) }
        return nil
    }

    /// 按现在的时间和扣费日更新本期订阅。快到扣费日、刚进入新的一期，或者官方显示订阅有问题时，
    /// 每小时读一次账号资料，续费成没成功能早点知道；平时 6 小时一次
    private func updateSubscription(now: Date = Date()) {
        var term: SubscriptionTerm?
        if prefs.billingDayChosen {
            let s = billingSettings()
            term = SubscriptionTerm(
                now: now, anchorDay: s.billingAnchorDay, hour: s.billingAnchorHour,
                minute: s.billingAnchorMinute, second: s.billingAnchorSecond, startedOn: s.billingStartedOn, calendar: .current
            )
        }
        if term != subscriptionTerm { subscriptionTerm = term }
        let nearRenewal = term.map { $0.isEnding || $0.justStarted(at: now) } ?? false
        let troubled = official.subscriptionHealth.map { $0 != .active } ?? false
        official.profileInterval = (nearRenewal || troubled) ? 3600 : 6 * 3600
    }

    func recompute(pulse: Bool = false) {
        updateSubscription()
        let settings = billingSettings()
        computedReading = settings.weeklyReading
        let epoch = accountEpoch
        engine.compute(settings: settings, now: Date()) { [weak self] snap, files in
            DispatchQueue.main.async {
                guard let self else { return }
                // 已经在显示数据时，新数字滚动、进度条缓动过去；第一次出现不做动画
                if self.snapshot != nil, snap != nil, self.phase == .ready {
                    withAnimation(.smooth(duration: 0.5)) { self.snapshot = snap }
                } else {
                    self.snapshot = snap
                }
                self.indexedFiles = files
                self.lastUpdated = Date()
                // 算的途中换了账号：这一份按上一个账号的读数算，比例不能记到新账号上（换账号后已经重算）
                if epoch == self.accountEpoch { self.rememberAllowance(snap) }
                self.phase = (snap?.hasData ?? false) ? .ready : (self.isScanning ? self.phase : .empty)
                if pulse { self.pulse += 1 }
                self.trackConsumption(snap)
                self.onUpdate?()
            }
        }
    }

    private func officialChanged() {
        if isRefreshing, !official.isFetching { isRefreshing = false }
        if let fetched = official.usage?.fetchedAt, fetched != lastSeenSync {
            if official.usageFromClaudeCode {
                // Claude Code 查到的：它查询那一刻之前的消耗都已经体现在数字里，但本机不知道那一刻的累计消耗。
                // 刚查到的按现在算；更早的不动，自动查询照常按本 App 上次同步以来的消耗判断
                if Date().timeIntervalSince(fetched) < ClaudeCodeUsageCache.freshness { syncedCost = observedCost }
            } else {
                // 新的一次成功查询：请求发出之前的消耗都已经体现在官方数字里
                syncedCost = requestCost ?? observedCost
            }
            lastSeenSync = fetched
            requestCost = nil
            noteWeeklyReading()
            noteLimits()
        }
        if let plan = official.detectedPlan, plan != prefs.plan { prefs.plan = plan }
        // 记下每周限额的重置时刻，下次启动、还没同步完时周期也不会退回 0:00
        if let reset = official.usage?.weeklyReset() {
            if prefs.weeklyResetAt != reset { prefs.weeklyResetAt = reset }
            let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: reset)
            if let hour = parts.hour, prefs.billingAnchorHour != hour { prefs.billingAnchorHour = hour }
            if let minute = parts.minute, prefs.billingAnchorMinute != minute { prefs.billingAnchorMinute = minute }
            if let second = parts.second, prefs.billingAnchorSecond != second { prefs.billingAnchorSecond = second }
        }
        // 扣费日的时刻跟着每周重置时刻；订阅状态变了，读账号资料的间隔也跟着变
        updateSubscription()
        // 预计按每周限额封顶：读数变了（新的一次同步、关掉官方用量）就重算。还没算出过本机用量时，第一次计算会带上它
        if snapshot != nil, weeklyReading != computedReading { recompute() }
        scheduleNextReset()
        onUpdate?()
    }

    /// 上次重算时用的每周限额读数
    @ObservationIgnored private var computedReading: WeeklyReading?
    /// 上一次看到的官方本周读数，和那一周的重置时间（启动时是上次存下的官方数据）
    @ObservationIgnored private var lastWeekly: (reading: WeeklyReading, weekEnd: Date)?
    /// 每换一次账号 +1：换之前开始的计算按上一个账号的设置算，结果不再记
    @ObservationIgnored private var accountEpoch = 0

    /// 认出了账号或者换了账号：按账号记的设置跟着换。换了账号时，上一个账号的读数不再拿来和新账号的比
    private func accountChanged(from previous: String?, to current: String, plan: Plan?) {
        let switched = prefs.useAccount(current, plan: plan)
        guard switched || previous != nil else { return }
        accountEpoch += 1
        lastWeekly = nil
        computedReading = nil
        recompute()
    }

    /// 新的官方读数比同一周上一次的低了一截：官方中途重置了每周限额，记下来，折算额度时重置之前的消耗不算
    private func noteWeeklyReading() {
        guard let usage = official.usage, let week = usage.sevenDay, let end = week.resetsAt else { return }
        let reading = WeeklyReading(utilization: Double(week.percent), at: usage.fetchedAt)
        if let last = lastWeekly,
           let reset = MidweekReset.between(last.reading, weekEnd: last.weekEnd, and: reading, weekEnd: end) {
            prefs.midweekReset = reset
        }
        lastWeekly = (reading, end)
    }

    /// 把这次同步的各项百分比记进走势。这个窗口里以前存下的本周读数（中途重置前后、折算额度用的那次）一起补上
    private func noteLimits(now: Date = Date()) {
        guard let usage = official.usage else { return }
        var history = prefs.limitHistory
        history.prune(now: now)
        for row in Self.rows(from: usage, now: now) {
            guard let end = row.resetsAt, end > now else { continue }
            history.note(row.id, LimitSample(at: usage.fetchedAt, percent: row.percent), resetsAt: end)
            guard row.id == "week" else { continue }
            var earlier: [WeeklyReading] = []
            if let reset = prefs.midweekReset, reset.belongs(toWeekEnding: end) { earlier += [reset.before, reset.after] }
            if let basis = prefs.allowanceBasis { earlier.append(WeeklyReading(utilization: basis.utilization, at: basis.at)) }
            for reading in earlier where reading.at > end.addingTimeInterval(-LimitPace.weekWindow) && reading.at < usage.fetchedAt {
                history.note(row.id, LimitSample(at: reading.at, percent: Int(reading.utilization)), resetsAt: end)
            }
        }
        if history != prefs.limitHistory { prefs.limitHistory = history }
    }

    /// 本周的百分比够大、额度折算准了：记下来，之后某一周开头百分比还小时，预计先借用它。
    /// 算的时候认出了中途重置（升级之前就重置了的那一周）也记下来：本周的比例之后被新的读数覆盖，也还知道之前的消耗不算
    private func rememberAllowance(_ snap: UsageSnapshot?) {
        if let reset = snap?.weeklyAllowance?.reset, prefs.midweekReset != reset { prefs.midweekReset = reset }
        guard let a = snap?.weeklyAllowance, !a.borrowed, a.utilization >= WeeklyAllowance.minimumUtilization,
              let at = a.syncedAt else { return }
        let basis = AllowanceBasis(utilization: a.utilization, syncedCost: a.syncedCost, at: at)
        if prefs.allowanceBasis != basis { prefs.allowanceBasis = basis }
    }

    // MARK: 输出速度

    /// 最近完成的请求和正在等回复的请求
    private(set) var speedLog = SpeedLog.empty
    /// 面板上点选的模型，面板收起就放开：下次打开看到的总是正在输出的那个
    var speedChoice: String?
    /// 自动跟着的模型，怎么选见 `OutputSpeed.followed`
    @ObservationIgnored private var speedFollowed: String?

    private func applySpeed(_ log: SpeedLog) {
        let now = Date().timeIntervalSince1970
        // 内容没变也重选一次：停用的模型的回复会滑出近 5 分钟
        speedFollowed = OutputSpeed.followed(log.models(now: now), current: speedFollowed, now: now)
        guard log != speedLog else { return }
        withAnimation(.smooth(duration: 0.5)) { speedLog = log }
    }

    /// 面板和菜单栏看同一个模型：点选的，否则自动跟着的，否则输出最多的
    func speedModel(in models: [ModelSpeed]) -> ModelSpeed? {
        for id in [speedChoice, speedFollowed] {
            if let id, let model = models.first(where: { $0.id == id }) { return model }
        }
        return models.first
    }

    private func observeOfficialSettings() {
        withObservationTracking {
            _ = prefs.officialUsageEnabled
            _ = prefs.autoRenewLogin
            _ = prefs.officialProxy
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                let renewTurnedOn = self.prefs.autoRenewLogin && !self.official.autoRenew
                self.official.autoRenew = self.prefs.autoRenewLogin
                self.official.outboundProxy = OutboundProxy.parse(self.prefs.officialProxy)
                NetworkPlace.shared.proxy = self.official.outboundProxy
                NetworkPlace.shared.refresh(replacing: true)
                if self.prefs.officialUsageEnabled == (self.official.state == .disabled) {
                    self.official.setEnabled(self.prefs.officialUsageEnabled)
                } else if renewTurnedOn, self.official.state == .expired {
                    self.requestOfficial(.manual)
                }
                self.observeOfficialSettings()
            }
        }
    }

    private func scheduleScan(after delay: TimeInterval) {
        guard pendingScan == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingScan = nil
            self.scan(walk: false)
        }
        pendingScan = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// 数据源变化（或手动重建）：丢弃索引后重新全量扫描
    func rebuildIndex() {
        watcher?.stop()
        snapshot = nil
        speedLog = .empty
        observedCost = nil
        syncedCost = nil
        lastCostIncrease = nil
        phase = .indexing(0)
        engine.reset(signature: prefs.sourceSignature)
        scan(initial: true)
        startWatching()
    }

    func flush() { engine.flush() }

    var cacheSize: Int64 { engine.cacheSize }

    // MARK: 监听

    private func startWatching() {
        watcher?.stop()
        let paths = prefs.dataRoots.map(\.path)
        watcher = SessionWatcher(paths: paths) { [weak self] files in
            MainActor.assumeIsolated { self?.filesChanged(files) }
        }
        watcher?.start()
    }

    private func filesChanged(_ files: Set<String>?) {
        if let files { changedFiles.formUnion(files) } else { needsWalk = true }
        // 活跃会话会持续写文件：最多每 2.5 秒扫描一次，且不会被持续的事件无限推迟
        let since = Date().timeIntervalSince(lastScanAt)
        scheduleScan(after: max(0.3, 2.5 - since))
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // 时间窗口会随时间滑动；同时作为 FSEvents 的兜底，隔一会儿走一遍整个目录
                if Date().timeIntervalSince(self.lastWalkAt) > 55 { self.scan() } else { self.recompute() }
                ExchangeRates.shared.refreshIfStale()
                // Claude Code 查到了更新的官方数字就换上：配置文件没变时只看一下修改时间
                self.official.checkClaudeCode()
            }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func observePreferences() {
        withObservationTracking {
            _ = prefs.usageSettings
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.recompute()
                self?.observePreferences()
            }
        }
    }

    private func observeDataDirectory() {
        withObservationTracking {
            _ = prefs.dataDirectory
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.rebuildIndex()
                self?.observeDataDirectory()
            }
        }
    }

    private func observeSystem() {
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        let recompute: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.recompute() }
        }
        observers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: recompute))
        observers.append(center.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main, using: recompute))
        // 系统时间被调整：重置定时器按旧的时间排的，重新判断
        observers.append(center.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyResets() }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // 睡眠期间可能已经过了重置时间，定时器也会晚到
                self?.applyResets()
                self?.needsWalk = true
                self?.scheduleScan(after: 2)
                self?.evaluateAutoSync(.resume)
            }
        })
    }

    // MARK: 重置时刻

    /// 在下一个重置时刻刷新：到点的那一项，新窗口从 0% 开始，不用等官方同步
    private func scheduleNextReset() {
        resetTimer?.invalidate()
        resetTimer = nil
        guard let next = official.usage?.nextReset(after: Date()) else { return }
        // 稍晚一点触发，到点时那几项一定已经算作重置
        let timer = Timer(fire: next.addingTimeInterval(0.05), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyResets() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        resetTimer = timer
    }

    /// 按现在的时间重新判断哪些窗口已经重置：到点的限额行归零，本周费用切到新的一周
    private func applyResets() {
        withAnimation(.smooth(duration: 0.6)) { resetEpoch += 1 }
        recompute()
        scheduleNextReset()
    }

    // MARK: 自动查询官方用量

    /// 本机累计消耗（按 API 价格折算）。增加了就说明 Claude Code 有新的 Token 消耗
    @ObservationIgnored private var observedCost: Double?
    /// 最近一次看到累计消耗增加的时间
    @ObservationIgnored private var lastCostIncrease: Date?
    /// 上次成功查询时（请求发出那一刻）的累计消耗
    @ObservationIgnored private var syncedCost: Double?
    /// 正在进行的请求发出时的累计消耗
    @ObservationIgnored private var requestCost: Double?
    /// 已经处理过的官方数据获取时间（用来发现新的一次成功查询）
    @ObservationIgnored private var lastSeenSync: Date?
    @ObservationIgnored private var autoSyncTimer: Timer?
    @ObservationIgnored private var runningCheck: (at: Date, running: Bool)?
    @ObservationIgnored private var launchSyncPending = true
    /// 展开面板时没有新消耗而没查：这个时间之前扫到新消耗就补查一次
    @ObservationIgnored private var openCheckUntil = Date.distantPast
    @ObservationIgnored private var exitWasAllowed = false

    /// 每 2 秒判断一次要不要查；没有新消耗时几乎不做事
    private func startAutoSync() {
        autoSyncTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluateAutoSync(.tick) }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        autoSyncTimer = timer
    }

    private func trackConsumption(_ snap: UsageSnapshot?) {
        guard let snap else { return }
        let cost = snap.lifetimeCost
        var increased = false
        if let observed = observedCost {
            if cost > observed + 0.000_001 {
                lastCostIncrease = Date()
                increased = true
            } else if cost < observed {
                syncedCost = cost
            }
        }
        observedCost = cost
        if syncedCost == nil { syncedCost = cost }
        if increased, Date() < openCheckUntil, worthCheckingOnOpen() {
            openCheckUntil = .distantPast
            isRefreshing = requestOfficial(.opened)
        }
        if launchSyncPending {
            launchSyncPending = false
            evaluateAutoSync(.resume)
        } else if increased {
            evaluateAutoSync(.tick)
        }
    }

    /// 上次官方同步之后，本机有没有新的 Token 消耗。
    /// 同时看两样：这次运行里累计消耗是否增加；最新一条记录是否晚于官方数据的获取时间（重启后也能判断）
    private func hasNewUsageSinceSync() -> Bool {
        guard let fetched = official.usage?.fetchedAt else { return true }
        if let cost = observedCost, let synced = syncedCost, cost > synced + 0.000_001 { return true }
        if let last = snapshot?.lastRecord, last > fetched { return true }
        return false
    }

    /// 最近一次消耗：会话记录的时间与看到累计消耗增加的时间，取较晚的一个
    private func consumptionActivity(_ now: Date) -> AutoSyncPolicy.Activity {
        let cost = observedCost ?? 0
        let unsynced = max(0, cost - (syncedCost ?? cost))
        return AutoSyncPolicy.Activity(
            claudeCodeRunning: false,
            lastConsumption: [snapshot?.lastRecord, lastCostIncrease].compactMap { $0 }.max(),
            unsyncedCost: unsynced,
            hasNewUsage: hasNewUsageSinceSync(),
            step: visibleStep(now, unsynced: unsynced)
        )
    }

    /// 官方百分比涨一格大约要多少本机消耗：分别按 5 小时窗口和本周在上次同步时的本机消耗与官方百分比推算，取小的那个。
    /// 只用来安排查询时机，显示的数字仍然只来自官方。
    private func visibleStep(_ now: Date, unsynced: Double) -> Double {
        guard let usage = official.usage, let snapshot else { return AutoSyncPolicy.minimumStep }
        // 窗口里现在的消耗减去同步之后新增的，就是上次同步时的消耗
        func atSync(_ cost: Double) -> Double { max(0, cost - unsynced) }
        var windows: [AutoSyncPolicy.Window] = []
        if let five = usage.fiveHour {
            if let reset = five.resetsAt, reset > now {
                windows.append(.init(cost: atSync(snapshot.fiveHourCost ?? 0), percent: five.percent))
            } else {
                // 没有进行中的窗口（或已经到了重置时间）：下一笔消耗会开一个新窗口，按最小的一格尽快问一次
                windows.append(.init(cost: 0, percent: 0))
            }
        }
        // 官方中途重置过时，只有重置之后的消耗对应现在的百分比
        if let week = usage.sevenDay, let cost = snapshot.weeklyAllowance?.spent ?? snapshot.week?.cost {
            // 到了重置时间、还没同步：本周已经切到新的一周，从 0% 算起
            let current = week.resetsAt.map { $0 > now } ?? true
            windows.append(.init(cost: atSync(cost), percent: current ? week.percent : 0))
        }
        return AutoSyncPolicy.step(windows)
    }

    /// 展开面板时值不值得查：攒下的消耗可能已经让数字变了，或者有新消耗、但很久没查过了
    private func worthCheckingOnOpen() -> Bool {
        let now = Date()
        return AutoSyncPolicy.shouldCheckOnOpen(activity: consumptionActivity(now), lastRequest: official.lastAttempt, now: now)
    }

    /// 自动查询：只有 Claude Code 正在使用（终端或桌面版）、出口可用时才会发出
    private func evaluateAutoSync(_ occasion: AutoSyncPolicy.Occasion) {
        guard prefs.officialUsageEnabled, official.state != .disabled else { return }
        let now = Date()
        var activity = consumptionActivity(now)
        // 最近没有消耗就不必再检查进程
        guard AutoSyncPolicy.hasRecentConsumption(activity, now: now) else { return }
        activity.claudeCodeRunning = claudeCodeRunning(now)
        guard AutoSyncPolicy.shouldSync(
            interval: prefs.autoSyncInterval, occasion: occasion, activity: activity,
            lastRequest: official.lastAttempt, now: now
        ) else { return }
        guard !NetworkPlace.shared.blocksOfficialUsage else {
            // 出口还没确认，或上次确认时不可用：重新确认，变为可用后会再判断一次
            NetworkPlace.shared.refreshIfStale(maxAge: 60)
            return
        }
        requestOfficial(.auto)
    }

    /// 返回是否真的发出了查询
    @discardableResult
    private func requestOfficial(_ trigger: OfficialUsageService.Trigger) -> Bool {
        let cost = observedCost
        guard official.refresh(trigger) else { return false }
        requestCost = cost
        return true
    }

    /// 进程检查每 10 秒最多做一次
    private func claudeCodeRunning(_ now: Date) -> Bool {
        if let check = runningCheck, now.timeIntervalSince(check.at) < 10 { return check.running }
        let running = ClaudeProcesses.isClaudeCodeRunning()
        runningCheck = (now, running)
        return running
    }

    /// 出口确认完成：从不可用变为可用时，正在使用就查一次
    private func exitChecked() {
        let allowed = !NetworkPlace.shared.blocksOfficialUsage
        defer { exitWasAllowed = allowed }
        if allowed, !exitWasAllowed { evaluateAutoSync(.resume) }
    }
}
