import SwiftUI
import UsageCore

// MARK: - 输出速度

/// 输出速度和并发。大数字是近 5 分钟的加权均速，跟着正在输出的模型走。
/// 简洁时右边是最近 1 小时里它的变化，和本期消耗的头部同一个格局；
/// 详细时右边换成近 1 分钟的并发，下面两张图共用一条时间轴：每次回复的速度、每分钟的并发。
/// 会话记录要等整条回复结束才写，所以每次回复结束数字才变；生成中只知道发出了多久
struct SpeedSection: View {
    let store: UsageStore
    let prefs: Preferences

    @Environment(\.panelVisible) private var visible
    @State private var hover = SpeedHover()

    var body: some View {
        let detailed = prefs.speedDisplay == .detailed
        // 每秒走一格：生成中的秒数、时间轴左移、滑出近 5 分钟的回复。面板收起时停下
        TimelineView(.animation(minimumInterval: 1, paused: !visible)) { context in
            SpeedContent(
                store: store, prefs: prefs, now: context.date.timeIntervalSince1970, detailed: detailed, hover: $hover
            )
        }
        .onChange(of: visible) { _, visible in
            guard !visible else { return }
            // 面板收起时指针离开的事件不会来：下次打开不能还停在上次指着的那一点
            hover = SpeedHover()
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

    /// 指针所在的时刻：「23:42 前 5 分钟 · 96 tok/s」
    static func moment(_ t: Double, requests: [TimedRequest]) -> String {
        let time = clock(t)
        guard let rate = OutputSpeed.rate(requests, from: t - OutputSpeed.recent, to: t) else {
            return L10n.t("\(time) 前 5 分钟没有回复", "No replies in the 5 min to \(time)")
        }
        return L10n.t("\(time) 前 5 分钟 · \(whole(rate.tokensPerSecond)) tok/s", "5 min to \(time) · \(whole(rate.tokensPerSecond)) tok/s")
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
            "速度 = 输出 ÷ 生成耗时，按 token 加权。耗时从请求发出算到回复写完，包含排队和等第一个字，所以短回复显得慢。思考的 token 也算输出。",
            "Speed = output ÷ time, weighted by tokens. Time runs from sending the request to the end of the reply, including the queue and the wait for the first token, so short replies look slow. Thinking counts as output."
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
            title: model.map { "\(title) · \($0.title)" } ?? title, rows: rows,
            note: notes.isEmpty ? nil : notes.joined(separator: L10n.t("", " "))
        )
    }

    /// 并发的说明
    static func loadTip(_ load: Concurrency, generating: Int) -> Tip {
        var rows: [Tip.Row] = [
            .init(L10n.t("现在", "Now"), "\(generating)"),
            .init(L10n.t("近 1 分钟最多", "Most in the last 1 min"), "\(load.recent)"),
        ]
        if let peak = load.peak {
            rows.append(.init(
                L10n.t("最近 1 小时最多", "Most in the last hour"),
                L10n.t("\(peak.peak)（\(clock(peak.start))）", "\(peak.peak) at \(clock(peak.start))")
            ))
        }
        return Tip(rows: rows, note: L10n.t(
            "并发 = 同时在等回复的请求，所有模型、会话和子代理合计。工具在运行时没有请求，不算。",
            "Requests waiting for a reply at the same moment, across all models, sessions, and subagents. Running tools don't count."
        ))
    }
}

/// 指针停在哪里
struct SpeedHover: Equatable {
    /// 简洁的折线：离现在多少秒。存距离而不是时刻：折线每秒左移，指针不动时，指着的是它下面现在那个点
    var age: Double?
    /// 详细的速度图：哪一次回复
    var reply: UInt64?
    /// 详细的并发图：第几根柱子
    var minute: Int?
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
    @Binding var hover: SpeedHover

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
                SpeedFigures(store: store, log: log, models: models, model: model, now: now, detailed: detailed, hover: $hover)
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

/// 最近 1 小时有回复时：左边速度的大数字和模型，右边折线（详细时是并发的大数字），详细时下面再画两张图
private struct SpeedFigures: View {
    let store: UsageStore
    let log: SpeedLog
    let models: [ModelSpeed]
    let model: ModelSpeed?
    let now: Double
    let detailed: Bool
    @Binding var hover: SpeedHover

    var body: some View {
        let requests = model?.requests ?? []
        let latest = OutputSpeed.latest(requests, now: now)

        VStack(alignment: .leading, spacing: 10) {
            if detailed {
                let load = log.concurrency(now: now)
                HStack(alignment: .bottom, spacing: 12) {
                    speed(latest, requests: requests, load: nil, pointed: nil)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 4) {
                        Headline(value: load.recent, unit: L10n.t("并发", "parallel"), dimmed: load.recent == 0)
                        Text(L10n.t("近 1 分钟", "Last 1 min"))
                            .font(.caption)
                            .foregroundStyle(Palette.tertiary)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                    .tip("speed.load") { SpeedSection.loadTip(load, generating: log.generating(now: now).count) }
                }
                SpeedCharts(models: models, model: model, load: load, now: now, hover: $hover)
            } else {
                // 右边的折线和指着它时左下那一行用同一组点
                let trend = OutputSpeed.trend(requests, from: now - OutputSpeed.span, to: now)
                let pointed = hover.age.flatMap { SpeedLine.nearest(trend, to: now - $0) }.map { trend[$0] }
                HStack(alignment: .bottom, spacing: 12) {
                    speed(latest, requests: requests, load: log, pointed: pointed)
                    Spacer(minLength: 8)
                    // 指着折线时左下那一行换成那一刻的速度，不另外浮起说明，免得挡住折线
                    SpeedSparkline(trend: trend, now: now, hoveredAge: $hover.age)
                        .frame(width: 104, height: 30)
                        .padding(.bottom, 3)
                }
            }
        }
        // 换成说明或收起时，指针离开的事件不会再来，悬停留下的时刻要清掉
        .onDisappear { hover = SpeedHover() }
    }

    /// 速度的大数字，下面一行是时间和模型；指着折线时这一行换成那一刻的速度
    private func speed(_ latest: OutputSpeed.Latest?, requests: [TimedRequest], load: SpeedLog?, pointed: OutputSpeed.TrendPoint?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Headline(
                value: latest.map { Int($0.rate.tokensPerSecond.rounded()) }, unit: "tok/s",
                dimmed: latest.map { $0.at < now } ?? false
            )
            .tip("speed.recent") {
                SpeedSection.speedTip(
                    latest, now: now, hour: OutputSpeed.rate(requests, from: now - OutputSpeed.span, to: now),
                    load: load?.concurrency(now: now), model: model
                )
            }
            ZStack(alignment: .leading) {
                ModelSwitch(store: store, models: models, current: model, at: latest?.at ?? now, now: now)
                    .opacity(pointed == nil ? 1 : 0)
                if let pointed {
                    Text(SpeedSection.moment(pointed.t, requests: requests))
                        .font(.caption)
                        .foregroundStyle(Palette.tertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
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
            rows: rows, note: L10n.t("写完后速度才会更新。", "The speed updates when a reply is finished.")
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

/// 「近 5 分钟 · Opus 5.6」，近 5 分钟没有回复时是「12 分钟前 · Opus 5.6」。最近 1 小时用了几个模型时，点一下换下一个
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
        let when = at < now ? L10n.t("\(ago) 分钟前", "\(ago) min ago") : L10n.t("近 5 分钟", "Last 5 min")
        HStack(spacing: 4) {
            Text(current.map { "\(when) · \($0.title)" } ?? when)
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
        return Tip(title: L10n.t("最近 1 小时用了 \(models.count) 个模型", "\(models.count) models in the last hour"), rows: rows, note: L10n.t("自动跟着正在输出的模型，点击看下一个。", "Follows the model in use. Click to look at the next one."))
    }
}

// MARK: - 简洁

/// 最近 1 小时里近 5 分钟均速的变化，右端是现在、也就是左边的大数字。和本期消耗的柱状图一样大，没有坐标轴。
/// 纵轴按这一小时的高低缩放，只看变化；范围至少是最高值的三成，几 tok/s 的抖动不会被放大成大起伏
private struct SpeedSparkline: View {
    let trend: [OutputSpeed.TrendPoint]
    let now: Double
    @Binding var hoveredAge: Double?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let scale = Scale(size: size, now: now, values: trend.map(\.rate))
            let points = trend.map(scale.point)
            let pointed = hoveredAge.flatMap { SpeedLine.nearest(trend, to: now - $0) }

            Canvas { context, _ in
                guard !points.isEmpty else {
                    // 最近 1 小时没有回复：只留一条淡淡的底线
                    context.fill(Path(CGRect(x: 0, y: size.height - 1.5, width: size.width, height: 1.5)), with: .color(Color.white.opacity(0.12)))
                    return
                }
                context.stroke(SpeedLine.path(points), with: .color(Color.white.opacity(0.55)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .overlay(alignment: .topLeading) {
                // 现在：和柱状图里的今天一样用强调色，新回复写进来时滑到新的高度。近 5 分钟没有回复时线停在最后一次回复，不画这个点
                if let last = trend.last, last.t == now, let point = points.last {
                    Circle()
                        .fill(Palette.accent)
                        .frame(width: 5, height: 5)
                        .position(point)
                        .animation(.smooth(duration: 0.5), value: last.rate)
                }
                if let i = pointed {
                    Circle()
                        .fill(Palette.text)
                        .frame(width: 4, height: 4)
                        .position(points[i])
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    // 吸附到最近的那次回复，记下它离现在多久；换到另一个点时才更新
                    let t = now - OutputSpeed.span * Double(1 - min(max(p.x / max(size.width, 1), 0), 1))
                    let age = SpeedLine.nearest(trend, to: t).map { now - trend[$0].t }
                    if hoveredAge != age { hoveredAge = age }
                case .ended:
                    hoveredAge = nil
                }
            }
            .accessibilityElement()
            .accessibilityLabel(L10n.t("最近 1 小时的输出速度变化", "Output speed over the last hour"))
        }
    }

    /// 每个点画在哪：横向按时间，最右边是现在
    private struct Scale {
        let size: CGSize
        let now: Double
        let bottom: Double
        let range: Double

        init(size: CGSize, now: Double, values: [Double]) {
            self.size = size
            self.now = now
            let low = values.min() ?? 0
            let high = values.max() ?? 1
            let span = max(high - low, high * 0.3, 1)
            // 上下各留一成
            bottom = max(0, (low + high) / 2 - span * 0.6)
            range = span * 1.2
        }

        func point(_ p: OutputSpeed.TrendPoint) -> CGPoint {
            let x = size.width * CGFloat(1 - (now - p.t) / OutputSpeed.span)
            let rise = (size.height - 2) * CGFloat(min(max((p.rate - bottom) / range, 0), 1))
            return CGPoint(x: x, y: size.height - 1 - rise)
        }
    }
}

/// 均速线的画法和取点，详细的图和简洁的折线共用
private enum SpeedLine {
    /// 横向挨得比这个近的点只留后一个：一小时几百次回复时，线不会在一个像素里来回折
    private static let minimumGap: CGFloat = 1.5

    /// 经过每个点的平滑曲线。两点之间用单调三次曲线（Steffen 方法，和 d3 的 monotoneX 一样），
    /// 只会在这两个点的高低之间，不会冲出去画出比实际更高或更低的弯
    static func path(_ points: [CGPoint]) -> Path {
        let p = thinned(points)
        var path = Path()
        guard let first = p.first else { return path }
        path.move(to: first)
        guard p.count > 2 else {
            // 只有一个点时画成一个圆点（圆头的零长度线段）
            path.addLine(to: p.count == 2 ? p[1] : first)
            return path
        }
        let n = p.count
        var h = [CGFloat](repeating: 0, count: n - 1)
        var slope = [CGFloat](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            h[i] = p[i + 1].x - p[i].x
            slope[i] = h[i] > 0 ? (p[i + 1].y - p[i].y) / h[i] : 0
        }
        var tangent = [CGFloat](repeating: 0, count: n)
        for i in 1..<(n - 1) {
            let s0 = slope[i - 1], s1 = slope[i]
            let mean = (s0 * h[i] + s1 * h[i - 1]) / (h[i - 1] + h[i])
            let limit = min(abs(s0), abs(s1), abs(mean) / 2)
            tangent[i] = (sign(s0) + sign(s1)) * limit
        }
        tangent[0] = endTangent(slope[0], neighbor: tangent[1])
        tangent[n - 1] = endTangent(slope[n - 2], neighbor: tangent[n - 2])
        for i in 0..<(n - 1) {
            let dx = h[i] / 3
            path.addCurve(
                to: p[i + 1],
                control1: CGPoint(x: p[i].x + dx, y: p[i].y + dx * tangent[i]),
                control2: CGPoint(x: p[i + 1].x - dx, y: p[i + 1].y - dx * tangent[i + 1])
            )
        }
        return path
    }

    /// 离 t 最近的点（点按时间排好）
    static func nearest(_ trend: [OutputSpeed.TrendPoint], to t: Double) -> Int? {
        guard !trend.isEmpty else { return nil }
        var lo = 0, hi = trend.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if trend[mid].t < t { lo = mid + 1 } else { hi = mid }
        }
        if lo == 0 { return 0 }
        if lo == trend.count { return trend.count - 1 }
        return t - trend[lo - 1].t <= trend[lo].t - t ? lo - 1 : lo
    }

    private static func thinned(_ points: [CGPoint]) -> [CGPoint] {
        var kept: [CGPoint] = []
        kept.reserveCapacity(points.count)
        for point in points {
            if kept.count > 1, let last = kept.last, point.x - last.x < minimumGap {
                kept[kept.count - 1] = point
            } else {
                kept.append(point)
            }
        }
        return kept
    }

    private static func sign(_ v: CGFloat) -> CGFloat {
        v > 0 ? 1 : (v < 0 ? -1 : 0)
    }

    /// 两端的切线：照着旁边那段推，再限住大小、方向和那一段一致，第一段和最后一段也不会冲出去
    private static func endTangent(_ slope: CGFloat, neighbor: CGFloat) -> CGFloat {
        let t = (3 * slope - neighbor) / 2
        if sign(t) != sign(slope) { return 0 }
        return abs(t) > 3 * abs(slope) ? 3 * slope : t
    }
}

// MARK: - 详细

/// 上面每次回复的速度，下面每分钟的并发，最下面一行是两张图共用的时间刻度；指针停在图上时，这一行换成那一处的数字
private struct SpeedCharts: View {
    let models: [ModelSpeed]
    let model: ModelSpeed?
    let load: Concurrency
    let now: Double
    @Binding var hover: SpeedHover

    var body: some View {
        let from = now - OutputSpeed.span
        let own = (model?.requests ?? []).filter { $0.end > from }
        let others = models.filter { $0.id != model?.id }.flatMap(\.requests).filter { $0.end > from }
        VStack(alignment: .leading, spacing: 0) {
            ReplyChart(
                requests: own, others: others,
                trend: OutputSpeed.trend(model?.requests ?? [], from: from, to: now),
                now: now, hovered: $hover.reply
            )
            .frame(height: 46)
            // 左右各伸出去一点，贴边的点不会被裁掉一半，绘图区仍然和文字对齐
            .padding(.horizontal, -ReplyChart.bleed)
            HStack(spacing: 8) {
                Text(L10n.t("每分钟并发", "Parallel requests by minute"))
                Spacer(minLength: 0)
                if let peak = load.peak {
                    Text(L10n.t("最高 \(peak.peak)", "Peak \(peak.peak)"))
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(Palette.tertiary)
            .lineLimit(1)
            .padding(.top, 6)
            .padding(.bottom, 5)
            // 一分钟一根，和本期消耗的柱状图同一个样子。只有一两个会话时柱子不顶满，看得出并发不高
            MiniBars(values: load.minutes.map { Double($0.peak) }, highlightIndex: load.minutes.count - 1, full: 4, hovered: $hover.minute)
                .frame(height: 24)
                .accessibilityElement()
                .accessibilityLabel(L10n.t("最近 1 小时每分钟的并发", "Parallel requests in each minute of the last hour"))
            SpeedAxis(detail: detail(own, others))
                .padding(.top, 6)
        }
    }

    private func detail(_ own: [TimedRequest], _ others: [TimedRequest]) -> String? {
        if let id = hover.reply {
            if let r = own.first(where: { $0.id == id }) { return SpeedAxis.detail(r, model: nil) }
            if let r = others.first(where: { $0.id == id }) { return SpeedAxis.detail(r, model: r.model) }
        }
        guard let i = hover.minute, load.minutes.indices.contains(i) else { return nil }
        return SpeedAxis.detail(load.minutes[i])
    }
}

/// 图下方的时间刻度；指针停在图上时换成那次回复的算式，或那一分钟的并发
private struct SpeedAxis: View {
    let detail: String?

    var body: some View {
        ZStack {
            Text(L10n.t("60 分钟前", "60 min ago")).frame(maxWidth: .infinity, alignment: .leading)
            Text(L10n.t("30 分钟前", "30 min ago"))
            Text(L10n.t("现在", "Now")).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(Palette.tertiary)
        .opacity(detail == nil ? 1 : 0)
        .overlay(alignment: .leading) {
            if let detail {
                Text(detail)
                    .foregroundStyle(Palette.secondary)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .lineLimit(1)
    }

    /// 23:31:05 · 2,821 tokens ÷ 31.1 秒 = 91 tok/s。速度用显示出来的秒数算，心算对得上。
    /// 别的模型的回复带上名字，时间只写到分，一行放得下
    static func detail(_ r: TimedRequest, model: String?) -> String {
        let time = LimitsSection.formatter(model == nil ? "HH:mm:ss" : "HH:mm").string(from: Date(timeIntervalSince1970: r.end))
        let seconds = String(format: "%.1f", r.duration)
        let shown = Double(seconds) ?? r.duration
        let rate = shown > 0 ? SpeedSection.whole(Double(r.output) / shown) : "–"
        let name = model.map { "\($0) · " } ?? ""
        return L10n.t(
            "\(time) · \(name)\(Fmt.grouped(r.output)) tokens ÷ \(seconds) 秒 = \(rate) tok/s",
            "\(time) · \(name)\(Fmt.grouped(r.output)) tokens ÷ \(seconds)s = \(rate) tok/s"
        )
    }

    /// 23:31 · 并发 3 · 写完 8 次 · 2.3 万 tokens
    static func detail(_ minute: MinuteLoad) -> String {
        let time = SpeedSection.clock(minute.start)
        guard minute.peak > 0 else { return L10n.t("\(time) · 没有请求", "\(time) · No requests") }
        let load = L10n.t("\(time) · 并发 \(minute.peak)", "\(time) · \(minute.peak) parallel")
        guard minute.replies > 0 else { return load }
        let tokens = Fmt.magnitude(Int64(minute.output))
        let replies = minute.replies == 1 ? "1 reply" : "\(minute.replies) replies"
        return load + L10n.t(" · 写完 \(minute.replies) 次 · \(tokens) tokens", " · \(replies) · \(tokens) tokens")
    }
}

/// 每个点是一次回复，纵轴是这一次的速度；白线是近 5 分钟均速，右端就是上面的大数字。
/// 别的模型的回复画得更淡：换过模型以后，之前那段时间也不会看着像没在用
private struct ReplyChart: View {
    let requests: [TimedRequest]
    let others: [TimedRequest]
    let trend: [OutputSpeed.TrendPoint]
    let now: Double
    @Binding var hovered: UInt64?

    /// 画布左右比绘图区各宽出这么多
    static let bleed: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let layout = Layout(size: geo.size, now: now, ceiling: OutputSpeed.ceiling(requests))
            Canvas { context, size in
                draw(in: &context, size: size, layout: layout)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    // 12pt 以内最近的点
                    var best: UInt64?
                    var distance: CGFloat = 144
                    for r in requests + others {
                        let q = layout.point(r)
                        let d = (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)
                        if d < distance { distance = d; best = r.id }
                    }
                    if hovered != best { hovered = best }
                case .ended:
                    hovered = nil
                }
            }
            .accessibilityElement()
            .accessibilityLabel(L10n.t("最近 1 小时每次回复的输出速度", "Output speed of each reply in the last hour"))
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, layout: Layout) {
        // 唯一一条参考线，数字标在左端。均速线从上面过时标在线下，从下面过时标在线上，不压在一起
        let grid = OutputSpeed.gridline(below: layout.ceiling)
        let gy = layout.y(grid)
        context.fill(Path(CGRect(x: Self.bleed, y: gy - 0.25, width: size.width - Self.bleed * 2, height: 0.5)), with: .color(Palette.divider))
        let label = context.resolve(Text(String(Int(grid))).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.white.opacity(0.28)))
        let extent = label.measure(in: size)
        let start = trend.first.flatMap { layout.x($0.t) < Self.bleed + extent.width + 4 ? $0.rate : nil }
        let below = (start ?? 0) >= grid
        let frame = CGRect(x: Self.bleed, y: below ? gy + 1 : gy - 1 - extent.height, width: extent.width, height: extent.height)
        context.draw(label, in: frame)

        // 几个会话同时在跑时一小时有几百上千个点：越多画得越淡，不糊成一片
        let density = min(1, (150 / Double(max(1, requests.count + others.count))).squareRoot())
        for r in others { dot(r, opacity: 0.1 * density, avoiding: frame, in: &context, layout: layout) }
        for r in requests { dot(r, opacity: 0.24 * density, avoiding: frame, in: &context, layout: layout) }

        // 近 5 分钟均速：每次回复写完时取一个点，连成一条平滑的线，没有回复的时段直接连过去
        let points = trend.map { CGPoint(x: layout.x($0.t), y: layout.y($0.rate)) }
        context.stroke(SpeedLine.path(points), with: .color(Color.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        // 现在：和简洁的折线一样用强调色标出来。近 5 分钟没有回复时线停在最后一次回复，不画
        if let last = trend.last, last.t == now, let point = points.last {
            context.fill(Path(ellipseIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5)), with: .color(Palette.accent))
        }
    }

    /// 一次回复。落在刻度数字上的画得很淡，数字才看得清
    private func dot(_ r: TimedRequest, opacity: Double, avoiding label: CGRect, in context: inout GraphicsContext, layout: Layout) {
        let p = layout.point(r)
        // 输出 100 tokens 约 1.3pt，1000 约 1.8pt，最大 3pt：大小只是个提示，不让长回复变成一个个泡泡
        let radius = min(3, 1.1 + CGFloat(Double(r.output).squareRoot()) / 45)
        let box = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
        let shade = Color.white.opacity(box.intersects(label) ? min(opacity, 0.06) : opacity)
        context.fill(Path(ellipseIn: box), with: .color(r.id == hovered ? Palette.accent : shade))
    }

    private struct Layout {
        let size: CGSize
        let now: Double
        let ceiling: Double

        /// 最右边是现在
        func x(_ t: Double) -> CGFloat {
            ReplyChart.bleed + (size.width - ReplyChart.bleed * 2) * CGFloat(1 - (now - t) / OutputSpeed.span)
        }

        /// 上下留出最大的点的半径
        func y(_ rate: Double) -> CGFloat {
            let margin: CGFloat = 3.5
            return size.height - margin - (size.height - margin * 2) * CGFloat(min(rate, ceiling) / ceiling)
        }

        func point(_ r: TimedRequest) -> CGPoint { CGPoint(x: x(r.end), y: y(r.rate)) }
    }
}
