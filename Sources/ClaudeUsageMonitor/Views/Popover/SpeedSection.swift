import SwiftUI
import UsageCore

// MARK: - 输出速度

/// 输出速度和并发。大数字是近 5 分钟的加权均速，跟着正在输出的模型走。
/// 简洁时右边是最近 1 小时的小图，和本期消耗的头部同一个格局；
/// 详细时右边换成近 1 分钟的并发，下面是最近 1 小时的波形：一分钟一根，同时在跑的请求越多越长，越快越亮。细节都在说明里。
/// 会话记录要等整条回复结束才写，所以每次回复结束数字才变；生成中只知道发出了多久
struct SpeedSection: View {
    let store: UsageStore
    let prefs: Preferences

    @Environment(\.panelVisible) private var visible

    var body: some View {
        let detailed = prefs.speedDisplay == .detailed
        // 每秒走一格：生成中的秒数、时间轴左移、滑出近 5 分钟的回复。面板收起时停下
        TimelineView(.animation(minimumInterval: 1, paused: !visible)) { context in
            SpeedContent(store: store, prefs: prefs, now: context.date.timeIntervalSince1970, detailed: detailed)
        }
        .onChange(of: visible) { _, visible in
            guard !visible else { return }
            // 点选只管这一次打开：换了模型以后，不能还停在早就不用的那个上
            if store.speedChoice != nil { store.speedChoice = nil }
        }
    }

    static func whole(_ rate: Double) -> String { String(Int(rate.rounded())) }

    static func clock(_ t: Double) -> String {
        LimitsSection.formatter("HH:mm").string(from: Date(timeIntervalSince1970: t))
    }

    /// 请求发出多久了：「12 秒」「1 分 05 秒」
    static func elapsed(since start: Double, now: Double) -> String {
        let seconds = max(0, Int(now - start))
        if seconds < 60 { return L10n.t("\(seconds) 秒", "\(seconds)s") }
        let rest = String(format: "%02d", seconds % 60)
        return L10n.t("\(seconds / 60) 分 \(rest) 秒", "\(seconds / 60)m \(rest)s")
    }

    /// 一段时间里的回复：几次、输出多少、生成用了多久。耗时精确到 0.1 秒，拿显示出来的数心算也对得上
    static func breakdown(_ rate: OutputSpeed.Rate) -> [Tip.Row] {
        let seconds = String(format: "%.1f", rate.duration)
        return [
            .init(L10n.t("回复", "Replies"), L10n.t("\(Fmt.grouped(rate.count)) 次", Fmt.grouped(rate.count))),
            .init(L10n.t("输出", "Output"), "\(Fmt.grouped(rate.output)) tokens"),
            .init(L10n.t("生成耗时", "Time"), L10n.t("\(seconds) 秒", "\(seconds)s")),
        ]
    }

    /// 速度是怎么算的
    static var basis: String {
        L10n.t(
            "速度 = 输出 ÷ 生成耗时。耗时从请求发出算到回复写完，包含排队和思考",
            "Speed = output ÷ time, from sending the request to the end of the reply, queue and thinking included"
        )
    }

    /// 大数字的说明，带上最近 1 小时的。画面上没有并发时（简洁、收起）把并发也写上；
    /// 收起后的摘要只看个大概，不带算法说明，面板很矮时也放得下
    static func speedTip(_ latest: OutputSpeed.Latest?, now: Double, hour: OutputSpeed.Rate?, load: Concurrency?, model: ModelSpeed?, explains: Bool = true) -> Tip {
        var rows = latest.map { breakdown($0.rate) } ?? []
        if let hour {
            rows.append(.init(
                L10n.t("最近 1 小时", "Last hour"),
                L10n.t("\(whole(hour.tokensPerSecond)) tok/s · \(Fmt.grouped(hour.count)) 次", "\(whole(hour.tokensPerSecond)) tok/s · \(Fmt.grouped(hour.count)) replies"),
                separated: true
            ))
        }
        if let load, let peak = load.peak {
            rows.append(.init(
                L10n.t("并发", "Parallel"),
                L10n.t("近 1 分钟 \(load.recent) · 1 小时最高 \(peak.peak)", "\(load.recent) in the last 1 min · hour's peak \(peak.peak)")
            ))
        }
        // 近 5 分钟没有回复时，数字停在最后一次回复写完的那一刻
        let stopped = latest.flatMap { $0.at < now ? clock($0.at) : nil }
        let title = stopped.map { L10n.t("\($0) 前 5 分钟", "5 min to \($0)") } ?? L10n.t("近 5 分钟", "Last 5 min")
        var notes: [String] = []
        if stopped != nil { notes.append(L10n.t("之后还没有写完的回复。", "No reply has finished since.")) }
        if explains { notes.append(basis) }
        return Tip(
            title: model.map { "\(title) · \($0.title)" } ?? title,
            value: latest.map { "\(whole($0.rate.tokensPerSecond)) tok/s" }, rows: rows,
            note: notes.isEmpty ? nil : notes.joined(separator: L10n.t("", " "))
        )
    }

    /// 图上的一列：那时的速度、并发，和写完的回复
    static func stackTip(_ stack: SpeedStack, current: Bool) -> Tip {
        var rows: [Tip.Row] = [.init(L10n.t("并发", "Parallel"), "\(stack.peak)")]
        if let speed = stack.speed { rows.append(.init(L10n.t("速度", "Speed"), "\(whole(speed)) tok/s")) }
        if stack.replies > 0 {
            rows.append(.init(L10n.t("写完", "Finished"), L10n.t("\(stack.replies) 次", "\(stack.replies)"), separated: true))
            rows.append(.init(L10n.t("输出", "Output"), "\(Fmt.magnitude(Int64(stack.output))) tokens"))
        }
        return Tip(title: current ? L10n.t("现在", "Now") : clock(stack.start), rows: rows)
    }

    /// 并发的说明
    static func loadTip(_ load: Concurrency, generating: Int) -> Tip {
        var rows: [Tip.Row] = [
            .init(L10n.t("现在", "Now"), "\(generating)"),
        ]
        if let peak = load.peak {
            rows.append(.init(
                L10n.t("最近 1 小时最多", "Most in the last hour"),
                L10n.t("\(peak.peak)（\(clock(peak.start))）", "\(peak.peak) at \(clock(peak.start))")
            ))
        }
        return Tip(title: L10n.t("近 1 分钟最多并发", "Most parallel in the last 1 min"), value: "\(load.recent)", rows: rows, note: L10n.t(
            "同时在等回复的请求，所有会话和子代理合计",
            "Requests waiting for a reply at the same moment, across all sessions and subagents"
        ))
    }
}

extension ModelSpeed {
    /// 面板上的名字，快速模式单独一组
    @MainActor var title: String { isFast ? L10n.t("\(model) 快速", "\(model) Fast") : model }
}

/// 这一秒要画的内容
private struct SpeedContent: View {
    let store: UsageStore
    let prefs: Preferences
    let now: Double
    let detailed: Bool

    var body: some View {
        let log = store.speedLog
        let models = log.models(now: now)
        let model = store.speedModel(in: models)
        // 正在生成的不分模型：显示着的模型停了，别的会话还在跑也要看得到
        let generating = log.generating(now: now)
        // 最近 1 小时哪个模型都没有写完的回复：不画空图表，只说明一句
        let replied = models.contains { ($0.requests.last?.end ?? 0) > now - OutputSpeed.span }
        // Claude Code 太旧，回复里没有请求发出的时刻
        let untimed = !replied && (log.lastUntimed ?? 0) > now - OutputSpeed.span

        CollapsibleSection(.speed, title: L10n.t("输出速度", "Output speed"), prefs: prefs, spacing: 10) {
            SpeedStatus(generating: generating, counts: !(detailed && replied), now: now)
        } summary: {
            SpeedSummary(
                rate: OutputSpeed.rate(model?.requests ?? [], from: now - OutputSpeed.recent, to: now),
                generating: !generating.isEmpty, replied: replied, untimed: untimed
            )
            .contentShape(Rectangle())
            .tip("speed.summary") { summaryTip(log, model: model, replied: replied, untimed: untimed) }
        } content: {
            if replied {
                SpeedFigures(store: store, log: log, models: models, model: model, now: now, detailed: detailed)
            } else {
                SpeedEmpty(untimed: untimed, generating: !generating.isEmpty)
            }
        }
    }

    /// 收起后的摘要：近 5 分钟、最近 1 小时和并发的数字，不带算法说明；没有回复时不浮起，Claude Code 太旧时说明怎么办
    private func summaryTip(_ log: SpeedLog, model: ModelSpeed?, replied: Bool, untimed: Bool) -> Tip? {
        if untimed {
            return Tip(L10n.t("2.1.304 起的 Claude Code 会记下每个请求发出的时刻，更新后就能计时", "Claude Code 2.1.304 and later record when each request is sent. Update to time replies."))
        }
        guard replied else { return nil }
        let requests = model?.requests ?? []
        return SpeedSection.speedTip(
            OutputSpeed.latest(requests, now: now), now: now,
            hour: OutputSpeed.rate(requests, from: now - OutputSpeed.span, to: now),
            load: log.concurrency(now: now), model: model, explains: false
        )
    }
}

/// 最近 1 小时有回复时：左边速度的大数字和模型，右边小图（详细时是并发的大数字，图画在下面）
private struct SpeedFigures: View {
    let store: UsageStore
    let log: SpeedLog
    let models: [ModelSpeed]
    let model: ModelSpeed?
    let now: Double
    let detailed: Bool

    var body: some View {
        let requests = model?.requests ?? []
        let latest = OutputSpeed.latest(requests, now: now)
        let load = log.concurrency(now: now)
        let trend = OutputSpeed.trend(requests, from: now - OutputSpeed.span, to: now)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Headline(
                        value: latest.map { Int($0.rate.tokensPerSecond.rounded()) }, unit: "tok/s",
                        dimmed: latest.map { $0.at < now } ?? false
                    )
                    .tip("speed.recent") {
                        SpeedSection.speedTip(
                            latest, now: now, hour: OutputSpeed.rate(requests, from: now - OutputSpeed.span, to: now),
                            load: detailed ? nil : load, model: model
                        )
                    }
                    ModelSwitch(store: store, models: models, current: model, at: latest?.at ?? now, now: now)
                }
                Spacer(minLength: 8)
                if detailed {
                    VStack(alignment: .trailing, spacing: 4) {
                        Headline(value: load.recent, unit: L10n.t("并发", "parallel"), dimmed: load.recent == 0)
                            .tip("speed.load") { SpeedSection.loadTip(load, generating: log.generating(now: now).count) }
                        // 下面那张图的时间范围
                        Text(L10n.t("最近 1 小时", "Last hour"))
                            .font(.caption)
                            .foregroundStyle(Palette.tertiary)
                            .lineLimit(1)
                    }
                } else {
                    SpeedPulse(trend: trend, load: load, now: now, columns: 20)
                        .frame(width: 116, height: 34)
                        .padding(.bottom, 2)
                }
            }
            if detailed {
                SpeedPulse(trend: trend, load: load, now: now, columns: 60)
                    .frame(height: 44)
            }
        }
    }
}

/// 最近 1 小时没有回复时的说明
private struct SpeedEmpty: View {
    let untimed: Bool
    let generating: Bool

    var body: some View {
        if untimed {
            EmptyNote(
                icon: .clock,
                title: L10n.t("更新 Claude Code 后才能计时", "Update Claude Code to time replies"),
                detail: L10n.t("2.1.304 起会记下每个请求发出的时刻", "Version 2.1.304 and later record when each request is sent.")
            )
        } else if generating {
            EmptyNote(icon: .pulse, title: L10n.t("回复写完后显示速度", "The speed appears once the reply is written"))
        } else {
            EmptyNote(
                icon: .pulse,
                title: L10n.t("最近 1 小时没有回复", "No replies in the last hour"),
                detail: L10n.t("Claude Code 写完回复后，这里显示每秒输出多少 token", "Once Claude Code writes a reply, its tokens per second show here.")
            )
        }
    }
}

/// 收起后标题右侧：近 5 分钟的速度；正在生成时前面亮一个绿点
private struct SpeedSummary: View {
    let rate: OutputSpeed.Rate?
    let generating: Bool
    let replied: Bool
    let untimed: Bool

    var body: some View {
        HStack(spacing: 5) {
            if generating {
                Circle()
                    .fill(Palette.live)
                    .frame(width: 5, height: 5)
            }
            if let rate {
                let number = Text(SpeedSection.whole(rate.tokensPerSecond))
                    .fontWeight(.medium)
                    .foregroundStyle(Palette.secondary)
                Text("\(number) tok/s")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: rate.tokensPerSecond.rounded()))
            } else if generating {
                Text(L10n.t("生成中", "Generating"))
            } else if untimed {
                Text(L10n.t("更新 Claude Code 后才能计时", "Update Claude Code to time replies"))
            } else {
                Text(replied ? L10n.t("近 5 分钟没有回复", "No replies in 5 min") : L10n.t("最近 1 小时没有回复", "No replies in the last hour"))
            }
        }
    }
}

/// 标题右侧：有请求在生成时，绿点加最早那个已经等了多久。都写完了就什么也不显示
private struct SpeedStatus: View {
    let generating: [PendingRequest]
    /// 要不要写个数：下面已经有并发的大数字时不重复
    let counts: Bool
    let now: Double

    var body: some View {
        ZStack(alignment: .trailing) {
            if let first = generating.first {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Palette.live)
                        .frame(width: 5, height: 5)
                    Text(label(SpeedSection.elapsed(since: first.start, now: now)))
                        .foregroundStyle(Palette.secondary)
                        .monospacedDigit()
                }
                .transition(.opacity)
                .tip("speed.pending") { tip }
            }
        }
        .animation(.quiet, value: generating.isEmpty)
    }

    private func label(_ time: String) -> String {
        counts && generating.count > 1
            ? L10n.t("\(generating.count) 个生成中 · \(time)", "\(generating.count) generating · \(time)")
            : L10n.t("生成中 · \(time)", "Generating · \(time)")
    }

    /// 每个正在生成的请求各等了多久
    private var tip: Tip {
        let listed = 8
        var rows: [Tip.Row] = generating.prefix(listed).map { request in
            .init(request.model ?? L10n.t("未知模型", "Unknown model"), SpeedSection.elapsed(since: request.start, now: now))
        }
        if generating.count > listed {
            rows.append(.init(L10n.t("另外 \(generating.count - listed) 个", "\(generating.count - listed) more"), ""))
        }
        return Tip(
            title: L10n.t("正在生成 \(generating.count) 个回复", "Generating \(generating.count) \(generating.count == 1 ? "reply" : "replies")"),
            rows: rows, note: L10n.t("写完后速度才会更新", "The speed updates when a reply is finished")
        )
    }
}

/// 大数字加单位，和本期消耗的金额同一种字号
private struct Headline: View {
    let value: Int?
    let unit: String
    /// 现在没有在输出：停在之前某一刻的速度、并发是 0
    var dimmed = false

    var body: some View {
        let number = Text(value.map(String.init) ?? "–")
            .font(.system(size: 26, weight: .semibold))
            .tracking(-0.4)
            .foregroundStyle(value == nil ? Palette.tertiary : dimmed ? Palette.secondary : Palette.text)
        let label = Text(" \(unit)")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.tertiary)
        Text("\(number)\(label)")
            .monospacedDigit()
            .lineLimit(1)
            .contentTransition(.numericText(value: Double(value ?? 0)))
            .animation(.smooth(duration: 0.5), value: value)
    }
}

/// 「Opus 5.6」，近 5 分钟没有回复时是「12 分钟前 · Opus 5.6」。最近 1 小时用了几个模型时，点一下换下一个
private struct ModelSwitch: View {
    let store: UsageStore
    let models: [ModelSpeed]
    let current: ModelSpeed?
    /// 大数字是哪一刻的
    let at: Double
    let now: Double

    @State private var hovering = false

    var body: some View {
        let switchable = models.count > 1
        let ago = Int((now - at) / 60)
        let when = at < now ? L10n.t("\(ago) 分钟前", "\(ago) min ago") : nil
        HStack(spacing: 4) {
            Text([when, current?.title].compactMap { $0 }.joined(separator: " · "))
                .monospacedDigit()
            if switchable {
                SVGIcon(.chevronDown, size: 8, lineWidth: 2.4)
            }
        }
        .font(.caption)
        .foregroundStyle(switchable && hovering ? Palette.secondary : Palette.tertiary)
        .lineLimit(1)
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.quiet) { hovering = inside } }
        .onTapGesture {
            guard switchable, let current, let index = models.firstIndex(where: { $0.id == current.id }) else { return }
            withAnimation(.smooth(duration: 0.4)) { store.speedChoice = models[(index + 1) % models.count].id }
        }
        .tip("speed.models") { switchable ? modelsTip : nil }
    }

    /// 几个模型各自最近 1 小时的速度，圆点标出现在显示的那个
    private var modelsTip: Tip {
        let rows = models.map { m in
            let value = OutputSpeed.rate(m.requests, from: now - OutputSpeed.span, to: now).map {
                L10n.t("\(SpeedSection.whole($0.tokensPerSecond)) tok/s · \(Fmt.grouped($0.count)) 次", "\(SpeedSection.whole($0.tokensPerSecond)) tok/s · \(Fmt.grouped($0.count)) replies")
            } ?? (m.pending.isEmpty ? "–" : L10n.t("生成中", "Generating"))
            return Tip.Row(m.title, value, dot: m.id == current?.id ? Palette.accent : Palette.quaternary)
        }
        return Tip(title: L10n.t("最近 1 小时用了 \(models.count) 个模型", "\(models.count) models in the last hour"), rows: rows, note: L10n.t("自动跟着正在输出的模型，点击看下一个", "Follows the model in use. Click to look at the next one"))
    }
}

// MARK: - 图

/// 最近 1 小时，像一段语音的波形：一根圆头小柱是一分钟（简洁时三分钟），从正中往上下伸，
/// 同时在跑的请求越多越长，越快越亮；没有请求的时候是一个小圆点。最右边一根是现在，用强调色，数字变了会弹一下。
/// 没有坐标轴，指着哪一根，说明里就写那时的速度和并发
private struct SpeedPulse: View {
    let trend: [OutputSpeed.TrendPoint]
    let load: Concurrency
    let now: Double
    let columns: Int

    /// 指着第几根
    @State private var pointed: Int?

    /// 一小时里最高只有一两个时也不顶满，看得出并发不高
    private static let least = 4

    var body: some View {
        let stacks = stacks
        let peak = max(Self.least, stacks.map(\.peak).max() ?? 0)
        GeometryReader { geo in
            // 柱子占一格的六成，空隙留够
            let pitch = geo.size.width / (CGFloat(columns) - 0.4)
            let width = pitch * 0.6
            let region = pointed.map { CGRect(x: CGFloat($0) * pitch, y: 0, width: width, height: geo.size.height) }
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    for (i, stack) in stacks.enumerated().dropLast() {
                        let height = length(stack.peak, peak: peak, width: width, height: size.height)
                        let bar = CGRect(x: CGFloat(i) * pitch, y: (size.height - height) / 2, width: width, height: height)
                        let shade = stack.peak == 0 ? 0.14 : stack.shade
                        context.fill(Path(roundedRect: bar, cornerRadius: width / 2), with: .color(pointed == i ? Palette.accent : Color.white.opacity(shade)))
                    }
                }
                if let current = stacks.last {
                    Capsule()
                        .fill(Palette.accent)
                        .frame(width: width, height: length(current.peak, peak: peak, width: width, height: geo.size.height))
                        .animation(.spring(response: 0.4, dampingFraction: 0.55), value: current.peak)
                        .position(x: CGFloat(columns - 1) * pitch + width / 2, y: geo.size.height / 2)
                }
            }
            .onPointer { point in
                let i = point.map { min(columns - 1, max(0, Int(($0.x + (pitch - width) / 2) / pitch))) }
                if pointed != i { pointed = i }
            }
            .tip("speed.chart", at: region) {
                pointed.flatMap { stacks[safe: $0] }.map { SpeedSection.stackTip($0, current: pointed == columns - 1) }
            }
            // 换成说明或收起时，指针离开的事件不会再来
            .onDisappear { pointed = nil }
        }
        .accessibilityElement()
        .accessibilityLabel(L10n.t("最近 1 小时的输出速度和并发", "Output speed and parallel requests over the last hour"))
    }

    /// 没有请求时是和柱子一样宽的圆点
    private func length(_ count: Int, peak: Int, width: CGFloat, height: CGFloat) -> CGFloat {
        width + (height - width) * CGFloat(count) / CGFloat(max(1, peak))
    }

    /// 每列的并发、速度和写完的回复。亮度按这一小时的快慢分：范围至少是最高值的三成，几 tok/s 的抖动不会忽明忽暗
    private var stacks: [SpeedStack] {
        let rates = trend.map(\.rate)
        let high = rates.max() ?? 0
        let span = max(high - (rates.min() ?? 0), high * 0.3, 1)
        let size = max(1, load.minutes.count / columns)
        return (0..<columns).map { i in
            let minutes = load.minutes.dropFirst(i * size).prefix(size)
            let start = minutes.first?.start ?? now
            let speed = speed(at: min(start + Double(size) * 30, now))
            let share = speed.map { min(1, max(0, 1 - (high - $0) / span)) } ?? 0.3
            return SpeedStack(
                start: start, peak: minutes.map(\.peak).max() ?? 0, speed: speed,
                replies: minutes.reduce(0) { $0 + $1.replies }, output: minutes.reduce(0) { $0 + $1.output },
                shade: 0.26 + 0.4 * share
            )
        }
    }

    /// 那一刻的近 5 分钟均速：前后两次取点之间按时间折算。第一次回复之前、停下来之后没有
    private func speed(at t: Double) -> Double? {
        guard let first = trend.first, let last = trend.last, t >= first.t, t <= last.t else { return nil }
        guard let i = trend.lastIndex(where: { $0.t <= t }), i + 1 < trend.count else { return last.rate }
        let a = trend[i], b = trend[i + 1]
        return b.t > a.t ? a.rate + (b.rate - a.rate) * (t - a.t) / (b.t - a.t) : b.rate
    }
}

/// 图上的一列
struct SpeedStack: Equatable {
    var start: Double
    /// 同时在跑的请求，最多的时候有几个
    var peak: Int
    var speed: Double?
    var replies: Int
    var output: Int
    var shade: Double
}
