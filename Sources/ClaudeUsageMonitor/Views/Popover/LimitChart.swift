import SwiftUI
import UsageCore

// MARK: - 限额走势

/// 限额的内容：选中的那一项画成大图，其余每项一行小图，点一下换上去。
/// 详细时每项下面多一行重置时间
struct LimitBoard: View {
    let store: UsageStore
    let prefs: Preferences
    let rows: [LimitRow]

    var body: some View {
        let focus = rows.first { $0.id == prefs.limitFocus } ?? rows.first { $0.id == "week" } ?? rows[0]
        let others = rows.filter { $0.id != focus.id }
        // 安全线随时间前进：5 小时窗口里 1% 是 3 分钟，10 秒走一次就够
        TimelineView(.periodic(from: .now, by: 10)) { context in
            VStack(alignment: .leading, spacing: 10) {
                LimitHero(row: focus, trace: store.limitTrace(focus, now: context.date), now: context.date, prefs: prefs)
                    .id(focus.id)
                    .transition(.opacity)
                if !others.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(others) { row in
                            LimitLine(row: row, all: others, trace: store.limitTrace(row, now: context.date), now: context.date, prefs: prefs)
                        }
                    }
                    .padding(.vertical, -LimitLine.halfGap)
                }
            }
        }
    }
}

/// 大图：左边百分比，右边离安全线还有多少，下面是这个窗口的走势
private struct LimitHero: View {
    let row: LimitRow
    let trace: LimitTrace?
    let now: Date
    let prefs: Preferences

    /// 刚刚上涨了多少，几秒后淡出
    @State private var rise: Int?
    @State private var riseCount = 0

    var body: some View {
        let line = row.paceLine(now: now)
        let tone = row.tone(now: now)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                headline
                    .tip("limit.\(row.id)") { row.tip(line, now: now, forecast: trace?.forecast) }
                if let rise {
                    Text("+\(rise)%")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.tone(tone))
                        .monospacedDigit()
                        .transition(.opacity.combined(with: .offset(y: 4)))
                }
                Spacer(minLength: 8)
                if let line {
                    // 平时是灰的，快到、超过安全线才上色
                    HStack(spacing: 5) {
                        // 图上那道虚线的图例
                        SafeLineKey()
                        Text(row.safeLine(line).detail)
                            .contentTransition(.numericText())
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tone == .calm ? Palette.secondary : Palette.tone(tone))
                    .monospacedDigit()
                    .contentShape(Rectangle())
                    .tip("limit.\(row.id).left") { row.tip(line, now: now, forecast: trace?.forecast) }
                } else if let phrase = row.resetPhrase(now: now) {
                    Text(phrase)
                        .font(.caption)
                        .foregroundStyle(Palette.tertiary)
                }
            }
            .lineLimit(1)

            if let trace {
                LimitChart(row: row, trace: trace, tone: tone, now: now, namesReset: prefs.limitsDisplay == .compact)
            }
            if prefs.limitsDisplay == .detailed {
                LimitCaption(row: row, style: prefs.resetTimeStyle, countdown: prefs.showsResetCountdown)
            }
        }
        .onChange(of: row.percent) { old, new in
            guard new > old else { return }
            withAnimation(.easeOut(duration: 0.25)) { rise = new - old }
            riseCount += 1
        }
        .task(id: riseCount) {
            guard rise != nil else { return }
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.4)) { rise = nil }
        }
    }

    private var headline: some View {
        let number = Text("\(row.percent)%")
            .font(.system(size: 26, weight: .semibold))
            .tracking(-0.4)
            .foregroundStyle(Palette.text)
        let name = Text(" \(row.shortTitle)")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.tertiary)
        return Text("\(number)\(name)")
            .monospacedDigit()
            .contentTransition(.numericText(value: row.fraction))
    }
}

/// 安全线的图例：和图上一样的一小段虚线
private struct SafeLineKey: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0.5, y: 0.5))
            path.addLine(to: CGPoint(x: 11.5, y: 0.5))
        }
        .stroke(Color.white.opacity(0.5), style: LimitHill.dash)
        .frame(width: 12, height: 1)
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
    }
}

/// 其余的限额：一行名字、小图、百分比，点一下画成大图
private struct LimitLine: View {
    let row: LimitRow
    let all: [LimitRow]
    let trace: LimitTrace?
    let now: Date
    let prefs: Preferences

    /// 行距的一半。每行上下各补这么多当作悬停区域：相邻两行连在一起，从一行移到下一行时说明直接换过去
    static let halfGap: CGFloat = 5

    @State private var hovering = false

    var body: some View {
        let line = row.paceLine(now: now)
        let tone = row.tone(now: now)
        let tip = row.tip(line, now: now, forecast: trace?.forecast)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                // 名字和百分比都按这一列里最宽的那个占位
                ZStack(alignment: .leading) {
                    ForEach(all) { Text($0.shortTitle).hidden() }
                    Text(row.shortTitle)
                        .foregroundStyle(hovering ? Palette.text : Palette.secondary)
                }
                .font(.system(size: 12))
                LimitHill(trace: trace, tone: tone, now: now, small: true, head: 3)
                    .frame(height: 22)
                ZStack(alignment: .trailing) {
                    ForEach(all) { Text("\($0.percent)%").hidden() }
                    Text("\(row.percent)%")
                        .foregroundStyle(tone == .calm ? Palette.text : Palette.tone(tone))
                        .contentTransition(.numericText(value: row.fraction))
                }
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
            }
            .lineLimit(1)
            if prefs.limitsDisplay == .detailed {
                LimitCaption(row: row, style: prefs.resetTimeStyle, countdown: prefs.showsResetCountdown)
            }
        }
        .padding(.vertical, Self.halfGap)
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.quiet) { hovering = inside } }
        .onTapGesture { withAnimation(.disclosure) { prefs.limitFocus = row.id } }
        .tip("limit.\(row.id)") { tip }
        // 读屏不会悬停：一行读成一句，说明里的内容当作提示读出来
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(tip.plainText)
    }
}

/// 大图加上星期或时刻。指着哪一刻，说明里就写那时用了多少、安全线在哪
private struct LimitChart: View {
    let row: LimitRow
    let trace: LimitTrace
    let tone: UsageTone
    let now: Date
    /// 5 小时的图上要不要写「重置」：详细时下面另有一行
    let namesReset: Bool

    /// 指着第几格：每周 3 小时一格，5 小时 5 分钟一格
    @State private var pointed: Int?

    /// 图上面留给「什么时候用完」的高度
    private static let head: CGFloat = 23
    private static let height: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                plot(width: geo.size.width)
            }
            .frame(height: Self.head + Self.height)
            axis
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("\(row.title)走势", "\(row.title) trend"))
        .accessibilityValue(row.tip(row.paceLine(now: now), now: now).plainText)
    }

    private var slots: Int { trace.isWeekly ? 56 : 60 }

    private func plot(width: CGFloat) -> some View {
        let moment = pointed.map(moment)
        let region = moment.map { t in
            CGRect(x: width * trace.share(t) - 1, y: 0, width: 2, height: Self.head + Self.height)
        }
        return LimitHill(trace: trace, tone: tone, now: now, small: false, head: Self.head, pointed: moment)
            .onPointer { point in
                let i = point.map { min(slots - 1, max(0, Int($0.x / max(1, width) * CGFloat(slots)))) }
                if i != pointed { pointed = i }
            }
            .tip("limit.chart", at: region) { moment.map { details($0) } }
            .onDisappear { pointed = nil }
    }

    /// 这一格代表哪一刻：格子的末尾，正在过的这一格就是现在
    private func moment(_ i: Int) -> Date {
        let step = trace.end.timeIntervalSince(trace.start) / Double(slots)
        let start = trace.start.addingTimeInterval(Double(i) * step), end = start.addingTimeInterval(step)
        if start <= now, now < end { return now }
        // 对齐到整点（5 小时的图上是 5 分钟）
        let grid: TimeInterval = trace.isWeekly ? 3600 : 300
        let t = Date(timeIntervalSince1970: (end.timeIntervalSince1970 / grid).rounded() * grid)
        return min(max(t, trace.start), trace.end.addingTimeInterval(-1))
    }

    /// 每周：每天写在它那一级的正中，今天的写「今天」；5 小时：从几点到几点
    @ViewBuilder
    private var axis: some View {
        Group {
            if trace.isWeekly {
                GeometryReader { geo in
                    ForEach(trace.days(now: now), id: \.start) { day in
                        Text(day.isToday ? L10n.t("今天", "Today") : LimitsSection.formatter("EEE").string(from: day.middle))
                            .foregroundStyle(day.isToday ? Palette.text : Palette.tertiary)
                            .fontWeight(day.isToday ? .medium : .regular)
                            .fixedSize()
                            .position(x: geo.size.width * (trace.share(day.start) + trace.share(day.end)) / 2, y: geo.size.height / 2)
                    }
                }
                .frame(height: 12)
            } else {
                HStack(spacing: 0) {
                    let reset = clock(trace.end)
                    Text(clock(trace.start))
                    Spacer()
                    Text(namesReset ? L10n.t("\(reset) 重置", "resets \(reset)") : reset)
                }
            }
        }
        .foregroundStyle(Palette.tertiary)
        .font(.system(size: 10))
        .monospacedDigit()
        .lineLimit(1)
    }

    /// 官方时间常带亚秒误差（21:59:59.9），加半分钟再写到分
    private func clock(_ date: Date) -> String {
        LimitsSection.formatter("HH:mm").string(from: date.addingTimeInterval(30))
    }

    /// 那一刻用了多少、安全线在哪、本机花了多少
    private func details(_ t: Date) -> Tip {
        let safe = LimitRow.percent(trace.safeLine(at: t))
        let safeRow = Tip.Row(L10n.t("安全线", "Safe line"), safe)
        guard t <= now, let reading = trace.reading(at: t) else {
            guard let forecast = trace.forecast else { return Tip(title: title(t), rows: [safeRow]) }
            let expected = forecast.fraction(at: t)
            let percent = Int((expected * 100).rounded())
            return Tip(
                title: title(t),
                rows: [
                    .init(L10n.t("预计用到", "Expected"), expected >= 1 ? L10n.t("用完", "Used up") : L10n.t("约 \(percent)%", "~\(percent)%"),
                          color: expected > trace.safeLine(at: t) ? Palette.tone(.over) : nil),
                    safeRow,
                ],
                note: trace.isWeekly ? L10n.t("照近 24 小时的速度往后推", "At the pace of the last 24 hours") : L10n.t("照近 1 小时的速度往后推", "At the pace of the last hour")
            )
        }
        let over = Double(reading.percent) / 100 > trace.safeLine(at: t) + 1e-9
        // 两次官方同步之间没有官方数字，写「约」
        let used = reading.exact ? "\(reading.percent)%" : L10n.t("约 \(reading.percent)%", "~\(reading.percent)%")
        var rows = [
            Tip.Row(L10n.t("已用", "Used"), used, color: over ? Palette.tone(.over) : nil),
            safeRow,
        ]
        if let curve = trace.curve {
            // 每周写这一天（安全线的一级）到这一刻花了多少，5 小时写从窗口开始花了多少
            let from = trace.days(now: now).last { $0.start <= t }?.start ?? trace.start
            let spent = Preferences.shared.money.whole(curve.total(from: from, to: t))
            rows.append(.init(trace.isWeekly ? L10n.t("这天本机花费", "Spent here that day") : L10n.t("窗口内本机花费", "Spent here so far"), spent, separated: true))
        }
        let note = trace.restarted
            ? L10n.t("官方在 \(title(trace.start)) 前后重置过额度，图从那时画起", "Claude reset the limit around \(title(trace.start)). The chart starts there")
            : nil
        return Tip(title: title(t), rows: rows, note: note)
    }

    private func title(_ t: Date) -> String {
        if t == now { return L10n.t("现在", "Now") }
        let format = trace.isWeekly ? (Localization.shared.isChinese ? "M月d日 EEE HH:mm" : "EEE, MMM d, HH:mm") : "HH:mm"
        return LimitsSection.formatter(format).string(from: t.addingTimeInterval(trace.isWeekly ? 30 : 0))
    }
}

/// 走势本身。实线是已经用的，颜色跟着那一刻离安全线多近走：宽裕是绿，逼近转琥珀，越过变橙；下面的底色往下淡出。
/// 细虚线是安全线，不越过它就不会提前用完。圆点是现在，后面一串小点照最近的速度往后推，
/// 会提前用完时停在顶上的小圆圈，写着大约什么时候；用得到重置时写到那时大约多少
struct LimitHill: View {
    let trace: LimitTrace?
    let tone: UsageTone
    let now: Date
    /// 一行里的小图：线细一些，不写字
    let small: Bool
    /// 顶上留白的高度
    let head: CGFloat
    var pointed: Date?

    /// 安全线的虚线
    static let dash = StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2.5, 3.5])

    /// 每隔这么宽取一个点：密了会把每次同步的小台阶都画出来，不够柔和
    private static let stride: CGFloat = 9
    /// 画布左右比图各宽出这么多：贴着边的圆点不被裁掉一半，图本身仍然和文字对齐
    private static let bleed: CGFloat = 6

    var body: some View {
        Canvas { context, canvas in
            // 圆点压在底边上时不被裁掉
            let floor: CGFloat = small ? 3 : 4
            let size = CGSize(width: canvas.width - Self.bleed * 2, height: canvas.height - head - floor)
            context.translateBy(x: Self.bleed, y: head)
            guard let trace, trace.start < now else {
                context.fill(Path(roundedRect: CGRect(x: 0, y: size.height - 1, width: size.width, height: 1), cornerRadius: 0.5), with: .color(Color.white.opacity(0.12)))
                return
            }
            Plot(trace: trace, tone: tone, now: now, small: small, size: size).draw(pointed: pointed, in: &context)
        }
        .padding(.horizontal, -Self.bleed)
    }

    /// 一次绘制要用的尺寸和换算
    @MainActor
    private struct Plot {
        let trace: LimitTrace
        let tone: UsageTone
        let now: Date
        let small: Bool
        let size: CGSize

        func x(_ t: Date) -> CGFloat { size.width * CGFloat(trace.share(t)) }
        func y(_ fraction: Double) -> CGFloat { size.height * CGFloat(1 - min(1, max(0, fraction))) }

        func draw(pointed: Date?, in context: inout GraphicsContext) {
            let forecast = trace.forecast
            let here = trace.points.last.map { CGPoint(x: x($0.t), y: y($0.fraction)) } ?? CGPoint(x: 0, y: size.height)
            let used = usedEdge
            let ahead = [here] + aheadEdge(forecast)

            // 往后推的那一段：只铺一层很淡的底色
            fade(SoftHill.path(ahead, bottom: size.height), shading: colors(from: now, to: trace.end), strength: small ? 0.14 : 0.24, fadesAhead: true, in: &context)
            fade(SoftHill.path(used, bottom: size.height), shading: colors(from: trace.start, to: now), strength: small ? 0.3 : 0.42, in: &context)

            context.stroke(safeEdge, with: .color(Color.white.opacity(small ? 0.26 : 0.4)), style: LimitHill.dash)

            if let pointed {
                let line = CGRect(x: x(pointed) - 0.5, y: 0, width: 1, height: size.height)
                context.fill(Path(line), with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.4)]),
                    startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)
                ))
            }

            // 小圆点一颗颗排过去；零长度的虚线段配圆头就是圆点
            context.stroke(
                SoftHill.edge(ahead), with: colors(from: now, to: trace.end),
                style: StrokeStyle(lineWidth: small ? 1.4 : 2, lineCap: .round, dash: [0.01, small ? 4 : 5.5])
            )
            context.stroke(
                SoftHill.edge(used), with: colors(from: trace.start, to: now),
                style: StrokeStyle(lineWidth: small ? 1.75 : 2.5, lineCap: .round, lineJoin: .round)
            )

            if let pointed, let value = pointed <= now ? LimitTrend.fraction(at: pointed, in: trace.points) : forecast?.fraction(at: pointed) {
                dot(at: CGPoint(x: x(pointed), y: y(value)), radius: 3, color: Palette.text, in: &context)
            }
            if !small, let forecast { ending(forecast, here: here, in: &context) }
            // 现在：白芯外面一圈颜色
            dot(at: here, radius: small ? 2.75 : 4.5, color: Palette.tone(tone), in: &context)
            if !small { context.fill(circle(at: here, radius: 1.9), with: .color(.white)) }
        }

        // MARK: 曲线

        /// 每隔一段取一个点，首尾原样留着：右端就是面板上的数字
        private var usedEdge: [CGPoint] {
            var points: [CGPoint] = []
            for (i, p) in trace.points.enumerated() {
                let point = CGPoint(x: x(p.t), y: y(p.fraction))
                if i == trace.points.count - 1 {
                    if points.count > 1, let last = points.last, point.x - last.x < LimitHill.stride / 2 { points.removeLast() }
                    points.append(point)
                } else if points.last.map({ point.x - $0.x >= LimitHill.stride }) ?? true {
                    points.append(point)
                }
            }
            return points
        }

        /// 往后推的那一段按同样的间隔取点，用完就停在顶上，不再往后画
        private func aheadEdge(_ forecast: LimitForecast?) -> [CGPoint] {
            guard let forecast else { return [] }
            let end = forecast.runsOut ?? trace.end
            let from = x(now), to = x(end)
            let count = max(1, Int((to - from) / LimitHill.stride))
            return (1...count).map { i in
                let t = now.addingTimeInterval(end.timeIntervalSince(now) * Double(i) / Double(count))
                return CGPoint(x: x(t), y: y(forecast.fraction(at: t)))
            }
        }

        /// 每周的安全线其实一天一级，磨成一道连续的缓坡：经过每天正中的那一级，今天的经过此刻的那一级
        private var safeEdge: Path {
            guard trace.isWeekly else { return SoftHill.edge([CGPoint(x: 0, y: y(0)), CGPoint(x: size.width, y: y(1))]) }
            let current = CGPoint(x: x(now), y: y(trace.safeLine(at: now)))
            var points = trace.days(now: now).filter { !$0.isToday }.map { day in
                CGPoint(x: (x(day.start) + x(day.end)) / 2, y: y(trace.safeLine(at: day.middle)))
            }
            // 两头往外顺半级
            points.append(CGPoint(x: 0, y: y(trace.safeLine(at: trace.start) - 0.5 / 7)))
            points.append(CGPoint(x: size.width, y: y(1)))
            // 离此刻太近的让开，不然线会在那里折一下
            points.removeAll { abs($0.x - current.x) < 14 }
            points.append(current)
            points.sort { $0.x < $1.x }
            if let first = points.first, first.x > 0 { points.insert(CGPoint(x: 0, y: first.y), at: 0) }
            if let last = points.last, last.x < size.width { points.append(CGPoint(x: size.width, y: last.y)) }
            return SoftHill.edge(points)
        }

        // MARK: 颜色

        /// 从左到右的颜色：每一处是那一刻离安全线多近的颜色，中间自然过渡
        private func colors(from: Date, to: Date) -> GraphicsContext.Shading {
            let forecast = trace.forecast
            let count = 16
            let stops = (0...count).map { i in
                let share = Double(i) / Double(count)
                let t = min(from.addingTimeInterval(to.timeIntervalSince(from) * share), trace.end.addingTimeInterval(-1))
                let value = t <= now ? LimitTrend.fraction(at: t, in: trace.points) : forecast?.fraction(at: t)
                let line = trace.isWeekly ? LimitPace.weekly(resetsAt: trace.end, now: t) : LimitPace.fiveHour(resetsAt: trace.end, now: t)
                // 右端和面板上的数字同一个颜色
                let tone = t == now ? tone : value.map { UsageTone.tone(for: $0, line: line) } ?? tone
                return Gradient.Stop(color: Palette.tone(tone), location: share)
            }
            return .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x(from), y: 0), endPoint: CGPoint(x: max(x(to), x(from) + 1), y: 0))
        }

        /// 上沿最浓，往下淡到没有。往后推的那一段同时往右淡出，尽头不留切口
        private func fade(_ area: Path, shading: GraphicsContext.Shading, strength: Double, fadesAhead: Bool = false, in context: inout GraphicsContext) {
            guard !area.isEmpty else { return }
            context.drawLayer { layer in
                layer.fill(area, with: shading)
                layer.blendMode = .destinationIn
                layer.fill(Path(CGRect(x: -10, y: -20, width: size.width + 20, height: size.height + 20)), with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(strength), Color.black.opacity(strength * 0.08)]),
                    startPoint: CGPoint(x: 0, y: area.boundingRect.minY), endPoint: CGPoint(x: 0, y: size.height)
                ))
                if fadesAhead {
                    layer.fill(Path(CGRect(x: -10, y: -20, width: size.width + 20, height: size.height + 20)), with: .linearGradient(
                        Gradient(colors: [.black, .black.opacity(0)]),
                        startPoint: CGPoint(x: area.boundingRect.minX, y: 0), endPoint: CGPoint(x: area.boundingRect.maxX, y: 0)
                    ))
                }
            }
        }

        // MARK: 标记

        private func circle(at p: CGPoint, radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        }

        /// 圆点外面空出一圈，和下面的线分开
        private func dot(at p: CGPoint, radius: CGFloat, color: Color, in context: inout GraphicsContext) {
            context.blendMode = .destinationOut
            context.fill(circle(at: p, radius: radius + 1.5), with: .color(.black))
            context.blendMode = .normal
            context.fill(circle(at: p, radius: radius), with: .color(color))
        }

        /// 推到头的地方。提前用完：顶上一个小圆圈，上面写什么时候；用得到重置：右端写到那时大约多少
        private func ending(_ forecast: LimitForecast, here: CGPoint, in context: inout GraphicsContext) {
            func resolve(_ text: String, _ color: Color) -> GraphicsContext.ResolvedText {
                context.resolve(Text(text).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(color))
            }
            guard let runsOut = forecast.runsOut else {
                let text = resolve(L10n.t("预计约 \(Int((forecast.atReset * 100).rounded()))%", "about \(Int((forecast.atReset * 100).rounded()))%"), Color.white.opacity(0.6))
                let box = text.measure(in: size)
                let end = y(forecast.atReset)
                // 写在线的上方；离安全线太近时写到下方，按文字左端那里的线让开，不压在圆点上
                if end - 6 - box.height > y(1) + 10 {
                    context.draw(text, at: CGPoint(x: size.width, y: end - 6), anchor: .bottomTrailing)
                } else {
                    let share = Double(max(0, size.width - box.width) / size.width)
                    let left = trace.start.addingTimeInterval(trace.end.timeIntervalSince(trace.start) * share)
                    context.draw(text, at: CGPoint(x: size.width, y: y(forecast.fraction(at: left)) + 5), anchor: .topTrailing)
                }
                return
            }
            // 已经用完：现在就在顶上，不用再写
            guard x(runsOut) > here.x + 1 else { return }
            let color = Palette.tone(.over)
            let at = CGPoint(x: x(runsOut), y: y(1))
            // 马上就用完时和现在的圆点挤在一起，只留文字
            if at.x - here.x > 11 {
                context.blendMode = .destinationOut
                context.fill(circle(at: at, radius: 5), with: .color(.black))
                context.blendMode = .normal
                context.stroke(circle(at: at, radius: 3), with: .color(color), lineWidth: 1.5)
            }
            let text = resolve(L10n.t("\(LimitsSection.dayTime(LimitRow.rough(runsOut, weekly: trace.isWeekly))) 左右用完",
                                      "runs out ~\(LimitsSection.dayTime(LimitRow.rough(runsOut, weekly: trace.isWeekly)))"), color)
            let half = text.measure(in: size).width / 2
            context.draw(text, at: CGPoint(x: min(size.width - half, max(half, at.x)), y: at.y - 7), anchor: .bottom)
        }
    }
}

/// 详细时每项下面一行：左边什么时候重置，右边（打开倒计时时）还剩多久，精确到秒
private struct LimitCaption: View {
    let row: LimitRow
    let style: ResetTimeStyle
    let countdown: Bool

    var body: some View {
        if row.reset != .none {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let caption = text(now: context.date)
                HStack(spacing: 8) {
                    Text(caption.reset)
                    Spacer(minLength: 8)
                    if let remaining = caption.remaining {
                        Text(remaining).foregroundStyle(Palette.secondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(Palette.tertiary)
                .monospacedDigit()
                .lineLimit(1)
            }
        }
    }

    private func text(now: Date) -> (reset: String, remaining: String?) {
        let date: Date
        switch row.reset {
        case .countdown(let reset):
            guard reset > now else { return (L10n.t("已重置", "Reset"), nil) }
            // 默认写法下，5 小时窗口本来就显示「还剩多久」
            if style == .weekday && !countdown {
                let left = Fmt.countdown(reset.timeIntervalSince(now))
                return (L10n.t("\(left)后重置", "Resets in \(left)"), nil)
            }
            date = reset
        case .weekday(let reset):
            guard reset > now else { return (L10n.t("已重置", "Reset"), nil) }
            date = reset
        case .elapsed: return (L10n.t("已重置", "Reset"), nil)
        case .idle: return (L10n.t("空闲中", "Idle"), nil)
        case .none: return ("", nil)
        }
        let moment = LimitsSection.resetMoment(date, style: style)
        return (L10n.t("\(moment) 重置", "Resets \(moment)"), countdown ? LimitsSection.clock(date.timeIntervalSince(now)) : nil)
    }
}
