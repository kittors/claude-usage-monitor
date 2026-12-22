import Foundation
import Testing
@testable import UsageCore

// MARK: - 会话记录里的行

private func request(_ id: String, at time: String, model: String = "claude-opus-5-5") -> String {
    #"{"type":"api-request","sessionId":"s1","id":"\#(id)","timestamp":"\#(time)","version":"2.1.308","querySource":"sdk","params":{"model":"\#(model)","max_tokens":128000}}"#
}

/// 回复的一块。同一次回复的每一块各写一行，usage 都是最终值
private func block(_ msg: String, ref: String?, at time: String, output: Int, model: String = "claude-opus-5-5",
                   kind: String = "thinking", sidechain: Bool = false) -> String {
    let refField = ref.map { #""requestRef":"\#($0)","# } ?? ""
    return #"{"parentUuid":"p","isSidechain":\#(sidechain),"message":{"model":"\#(model)","id":"\#(msg)","type":"message","role":"assistant","content":[{"type":"\#(kind)"}],"stop_reason":"tool_use","usage":{"input_tokens":2,"cache_creation_input_tokens":0,"cache_read_input_tokens":1000,"output_tokens":\#(output),"speed":"standard"}},"requestId":"req_\#(msg)",\#(refField)"type":"assistant","uuid":"u","timestamp":"\#(time)","sessionId":"s1"}"#
}

private func interruption(at time: String) -> String {
    #"{"parentUuid":"p","isSidechain":false,"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]},"uuid":"u2","timestamp":"\#(time)","sessionId":"s1"}"#
}

private let interrupted = interruption(at: "2026-10-24T15:00:30.000Z")

private let synthetic = #"{"parentUuid":"p","isSidechain":false,"type":"assistant","uuid":"u3","timestamp":"2026-10-24T15:00:30.000Z","message":{"id":"x","model":"<synthetic>","role":"assistant","type":"message","usage":{"input_tokens":0,"output_tokens":0},"content":[{"type":"text","text":"API Error"}]},"isApiErrorMessage":true,"sessionId":"s1"}"#

/// 测试里的时间都放在十分钟前：索引只留最近两小时的计时，写死的日期过一阵就会被当成过期清掉
private let t0 = (Date().timeIntervalSince1970 - 600).rounded()

/// t0 之后多少秒，写成会话记录里的时间格式
private func at(_ seconds: Double) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: Date(timeIntervalSince1970: t0 + seconds))
}

// MARK: - 解析

@Test func parsesRequestStartsAndEnds() throws {
    let blob = #"{"type":"api-request-blob","hash":"h","message":{"role":"user","content":[{"type":"text","text":"hi"}]},"sessionId":"s1"}"#
    let body = [
        request("r1", at: at(0)),
        blob,
        block("m1", ref: "r1", at: at(12.5), output: 900),
        interrupted,
        synthetic,
    ].joined(separator: "\n") + "\n"

    let events = TokenParser.parse(data: Data(body.utf8), from: 0).events
    #expect(events.count == 4)
    guard case .requestStarted(let start) = events[0] else { Issue.record("expected request"); return }
    #expect(start == RequestStart(id: "r1", time: t0, model: "claude-opus-5-5"))
    guard case .usage(let usage) = events[1] else { Issue.record("expected usage"); return }
    #expect(usage.requestRef == "r1")
    #expect(usage.tokens.output == 900)
    guard case .requestEnded(let stopped) = events[2], case .requestEnded(let failed) = events[3] else { Issue.record("expected ends"); return }
    // 两行都带着时刻：并发要算到这里为止
    let expected = TokenParser.parseTimestamp("2026-10-24T15:00:30.000Z")
    #expect(stopped == expected)
    #expect(failed == expected)
}

@Test func quotedInterruptionInsideToolOutputIsNotAnEnd() {
    // 工具结果里引用到这句话时在字符串里，引号是转义过的
    let quoted = #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"{\"text\":\"[Request interrupted by user]\"}"}]},"sessionId":"s1"}"#
    #expect(TokenParser.parse(data: Data((quoted + "\n").utf8), from: 0).events.isEmpty)
}

// MARK: - 索引

private func tempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cum-speed-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func append(_ lines: [String], to url: URL) throws {
    let text = lines.joined(separator: "\n") + "\n"
    if FileManager.default.fileExists(atPath: url.path) {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    } else {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}

@Test func timesEachRequestFromSendToLastBlock() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("s1.jsonl")
    let index = UsageIndex(sourceSignature: "test")

    // 请求发出，回复还没写进来：算作生成中
    try append([request("r1", at: at(0))], to: file)
    var stats = index.scan(roots: [dir])
    #expect(stats.timingsChanged)
    #expect(index.pending.values.map(\.id) == ["r1"])
    #expect(index.timings.isEmpty)

    // 整条回复一起写进来：思考、两次工具调用各一行
    try append([
        block("m1", ref: "r1", at: at(8), output: 1200),
        block("m1", ref: "r1", at: at(9), output: 1200, kind: "tool_use"),
        block("m1", ref: "r1", at: at(10), output: 1200, kind: "tool_use"),
    ], to: file)
    stats = index.scan(roots: [dir])
    #expect(stats.timingsChanged)
    #expect(index.pending.isEmpty)
    let timing = try #require(index.timings.values.first)
    #expect(index.timings.count == 1)
    #expect(timing.start == t0)
    #expect(timing.end == t0 + 10)
    #expect(timing.output == 1200)

    let log = index.speedLog()
    #expect(log.requests.count == 1)
    #expect(log.requests[0].model == "Opus 5.5")
    #expect(log.requests[0].rate == 120)
}

@Test func interruptedOrFailedRequestsStopGenerating() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("s1.jsonl")
    let index = UsageIndex(sourceSignature: "test")

    try append([request("r1", at: at(0)), interrupted], to: file)
    index.scan(roots: [dir])
    #expect(index.pending.isEmpty)

    try append([request("r2", at: at(60)), synthetic], to: file)
    index.scan(roots: [dir])
    #expect(index.pending.isEmpty)

    // 出错重试：同一个文件里新发的请求替换掉旧的
    try append([request("r3", at: at(120)), request("r4", at: at(125))], to: file)
    index.scan(roots: [dir])
    #expect(index.pending.values.map(\.id) == ["r4"])
    #expect(index.timings.isEmpty)
}

@Test func requestsWithoutRepliesStillTakeUpParallelism() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let index = UsageIndex(sourceSignature: "test")
    // r1 出错后重试成 r2，r2 被用户中断：各自等着的那段时间都记下来
    try append([
        request("r1", at: at(0)), request("r2", at: at(20)), interruption(at: at(50)),
    ], to: dir.appendingPathComponent("s1.jsonl"))
    index.scan(roots: [dir])
    #expect(index.pending.isEmpty)
    #expect(index.unanswered["r1"] == RequestSpan(start: t0, end: t0 + 20))
    #expect(index.unanswered["r2"] == RequestSpan(start: t0 + 20, end: t0 + 50))
    #expect(index.speedLog().unanswered.count == 2)
}

@Test func copiedSessionsCountARequestOnce() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let original = dir.appendingPathComponent("s1.jsonl")
    let copy = dir.appendingPathComponent("s2.jsonl")
    let index = UsageIndex(sourceSignature: "test")

    // 会话在等回复时被复制，两个文件里是同一个请求
    try append([request("r1", at: at(0))], to: original)
    try append([request("r1", at: at(0))], to: copy)
    index.scan(roots: [dir])
    #expect(index.speedLog().pending.map(\.id) == ["r1"])

    // 回复只写进原来那个，复制的那份不能一直显示生成中
    try append([block("m1", ref: "r1", at: at(10), output: 800)], to: original)
    index.scan(roots: [dir])
    #expect(index.pending.isEmpty)

    // 复制的会话接着跑：r1 是有回复的，不算没等到
    try append([request("r2", at: at(20))], to: copy)
    index.scan(roots: [dir])
    #expect(index.speedLog().pending.map(\.id) == ["r2"])
    #expect(index.unanswered.isEmpty)
}

@Test func repliesWithoutRequestLinesAreUntimed() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try append([block("m1", ref: nil, at: at(8), output: 500)], to: dir.appendingPathComponent("s1.jsonl"))
    let index = UsageIndex(sourceSignature: "test")
    index.scan(roots: [dir])
    #expect(index.records.count == 1)
    #expect(index.timings.isEmpty)
    #expect(index.lastUntimed == t0 + 8)
}

@Test func timingsComeBackAfterLoadingTheCache() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    // 计时只留最近两小时：用现在的时间写记录
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let now = Date()
    try append([
        request("r1", at: f.string(from: now.addingTimeInterval(-60))),
        block("m1", ref: "r1", at: f.string(from: now.addingTimeInterval(-50)), output: 800),
        request("r2", at: f.string(from: now.addingTimeInterval(-5))),
    ], to: dir.appendingPathComponent("s1.jsonl"))

    let first = UsageIndex(sourceSignature: "test")
    first.scan(roots: [dir])
    #expect(first.timings.count == 1)
    let cache = dir.appendingPathComponent("index.bin")
    try first.write(to: cache)

    // 磁盘缓存里没有计时；游标已经在文件末尾，第一次扫描仍要从头读一遍补上
    let loaded = try UsageIndex.read(from: cache)
    #expect(loaded.timings.isEmpty)
    let stats = loaded.scan(roots: [dir])
    #expect(stats.timingsChanged)
    #expect(loaded.timings.count == 1)
    #expect(loaded.pending.values.map(\.id) == ["r2"])
    #expect(loaded.records.count == 1)
}

// MARK: - 计算

private func sample(_ id: UInt64, end: Double, duration: Double, output: Int, model: String = "Opus 5.5") -> TimedRequest {
    TimedRequest(id: id, model: model, start: end - duration, end: end, output: output)
}

/// 一串请求：第 i 个在 i × gap 秒写完。用循环拼：写成一行 map，CI 上的编译器推断不出类型
private func series(_ count: Int, gap: Double, duration: (Int) -> Double, output: (Int) -> Int) -> [TimedRequest] {
    var requests: [TimedRequest] = []
    for i in 0..<count {
        let end = Double(i) * gap
        requests.append(sample(UInt64(i), end: end, duration: duration(i), output: output(i)))
    }
    return requests
}

@Test func rateWeighsByTokens() throws {
    // 一次长回复 2000 tokens / 20 秒，一次短回复 100 tokens / 10 秒（大部分时间在等第一个字）
    let requests = [sample(1, end: 100, duration: 20, output: 2000), sample(2, end: 200, duration: 10, output: 100)]
    let rate = try #require(OutputSpeed.rate(requests, from: 0, to: 200))
    #expect(rate.count == 2)
    #expect(rate.output == 2100)
    #expect(rate.duration == 30)
    #expect(rate.tokensPerSecond == 70)
    // 窗口是左开右闭
    #expect(OutputSpeed.rate(requests, from: 100, to: 200)?.count == 1)
    #expect(OutputSpeed.rate(requests, from: 200, to: 300) == nil)
}

@Test func trendEndsAtTheHeadlineNumber() throws {
    let requests = series(40, gap: 45, duration: { 10 + Double($0 % 7) }, output: { 300 + $0 * 37 })
    let now = 40.0 * 45
    let trend = OutputSpeed.trend(requests, from: now - OutputSpeed.span, to: now)
    let headline = try #require(OutputSpeed.rate(requests, from: now - OutputSpeed.recent, to: now))
    let last = try #require(trend.last)
    #expect(last.t == now)
    #expect(last.rate == headline.tokensPerSecond)
    // 一开始没有请求：第一个点是第一次回复写完的时刻，之后每次回复一个点，再加上现在
    #expect(trend.first?.t == 0)
    #expect(trend.count == 41)
}

@Test func trendSkipsQuietStretchesInsteadOfBreaking() throws {
    // 两段回复中间隔了 20 分钟：中间不取点，线从第一段最后一次直接连到第二段第一次
    let requests = [
        sample(1, end: 100, duration: 10, output: 900),
        sample(2, end: 160, duration: 20, output: 400),
        sample(3, end: 1400, duration: 10, output: 800),
        sample(4, end: 1430, duration: 10, output: 1000),
    ]
    let trend = OutputSpeed.trend(requests, from: 0, to: 1500)
    let times: [Double] = trend.map(\.t)
    #expect(times == [100, 160, 1400, 1430, 1500])
    // 每个点都是那一刻往前 5 分钟的均速：160 那一刻窗口里有前两次，(900 + 400) ÷ (10 + 20)
    let second = try #require(trend.dropFirst().first)
    let expected: Double = 1300.0 / 30
    let error: Double = abs(second.rate - expected)
    #expect(error < 1e-9)
    // 同一时刻写完的两次只取一个点
    let twins = [sample(1, end: 50, duration: 10, output: 500), sample(2, end: 50, duration: 10, output: 700)]
    let twinTimes: [Double] = OutputSpeed.trend(twins, from: 0, to: 60).map(\.t)
    #expect(twinTimes == [50, 60])
}

@Test func trendStopsAtTheLastReplyWhenTheLastFiveMinutesAreQuiet() {
    // 现在往前 5 分钟没有回复：没有「现在」这个点，主数字是「–」，线停在最后一次回复
    let requests = [sample(1, end: 100, duration: 10, output: 900)]
    let quiet: [Double] = OutputSpeed.trend(requests, from: 0, to: 1000).map(\.t)
    #expect(quiet == [100])
    // 开头那一刻窗口里已经有回复时，从开头画起
    let early = [sample(1, end: -60, duration: 10, output: 900), sample(2, end: 30, duration: 10, output: 600)]
    let earlyTimes: [Double] = OutputSpeed.trend(early, from: 0, to: 60).map(\.t)
    #expect(earlyTimes == [0, 30, 60])
}

@Test func ceilingKeepsMostPointsInside() {
    #expect(OutputSpeed.ceiling([]) == 150)
    let opus = series(20, gap: 1, duration: { _ in 10 }, output: { 600 + $0 * 20 })
    #expect(OutputSpeed.ceiling(opus) == 150)
    let haiku = series(20, gap: 1, duration: { _ in 10 }, output: { 2000 + $0 * 30 })
    #expect(OutputSpeed.ceiling(haiku) == 300)
    #expect(OutputSpeed.gridline(below: 150) == 100)
    #expect(OutputSpeed.gridline(below: 300) == 200)
}

@Test func modelsAreSeparatedAndStalePendingDropped() {
    let now = 10_000.0
    let log = SpeedLog(
        requests: [
            sample(1, end: now - 4000, duration: 10, output: 9000),
            sample(2, end: now - 100, duration: 10, output: 500, model: "Haiku 5.5"),
            sample(3, end: now - 50, duration: 10, output: 800),
            sample(4, end: now - 20, duration: 10, output: 900, model: "Haiku 5.5"),
        ],
        pending: [
            PendingRequest(id: "old", model: "Opus 5.5", start: now - OutputSpeed.pendingLimit - 1),
            PendingRequest(id: "live", model: "Opus 5.5", start: now - 3),
        ]
    )
    let models = log.models(now: now)
    // 一个多小时以前的那次不算：Haiku 输出更多，排在前面
    #expect(models.map(\.model) == ["Haiku 5.5", "Opus 5.5"])
    #expect(models[1].requests.map(\.id) == [3])
    #expect(models[1].pending.map(\.id) == ["live"])
}

// MARK: - 跟着哪个模型

@Test func followsTheModelInUseAfterASwitch() throws {
    // 2026-12-22 的情形：Opus 5.5 用到 42 分钟前，换成 5.6 后一直在跑。以前要等 5.5 的回复全部过了 1 小时才换过去
    let now = 100_000.0
    var requests: [TimedRequest] = []
    for i in 0..<36 {
        requests.append(sample(UInt64(i), end: now - 3500 + Double(i) * 28, duration: 14, output: 1400))
    }
    for i in 0..<80 {
        requests.append(sample(UInt64(100 + i), end: now - 2400 + Double(i) * 30, duration: 20, output: 2200, model: "Opus 5.6"))
    }
    let models = SpeedLog(requests: requests, pending: []).models(now: now)
    #expect(OutputSpeed.followed(models, current: "Opus 5.5", now: now) == "Opus 5.6")
    #expect(OutputSpeed.followed(models, current: nil, now: now) == "Opus 5.6")
}

@Test func keepsTheShownModelUntilAnotherClearlyLeads() {
    let now = 10_000.0
    func followed(opus: Int, haiku: Int, current: String?) -> String? {
        var requests: [TimedRequest] = []
        if opus > 0 { requests.append(sample(1, end: now - 60, duration: 10, output: opus)) }
        if haiku > 0 { requests.append(sample(2, end: now - 30, duration: 10, output: haiku, model: "Haiku 5.5")) }
        // 两个模型半小时前都用过，近 5 分钟安静了也还在列表里
        requests.insert(sample(3, end: now - 1900, duration: 10, output: 500), at: 0)
        requests.insert(sample(4, end: now - 1800, duration: 10, output: 500, model: "Haiku 5.5"), at: 1)
        return OutputSpeed.followed(SpeedLog(requests: requests, pending: []).models(now: now), current: current, now: now)
    }
    // 多一点不换，多出一倍才换
    #expect(followed(opus: 1000, haiku: 1900, current: "Opus 5.5") == "Opus 5.5")
    #expect(followed(opus: 1000, haiku: 2000, current: "Opus 5.5") == "Haiku 5.5")
    // 正在显示的停了，别的只写了一点也换
    #expect(followed(opus: 0, haiku: 40, current: "Opus 5.5") == "Haiku 5.5")
    // 都安静时不动；还没选过就取最后写完回复的
    #expect(followed(opus: 0, haiku: 0, current: "Opus 5.5") == "Opus 5.5")
    #expect(followed(opus: 0, haiku: 0, current: nil) == "Haiku 5.5")
    // 记着的模型已经不在最近 1 小时里
    #expect(followed(opus: 300, haiku: 0, current: "Sonnet 5.5") == "Opus 5.5")
    #expect(OutputSpeed.followed([], current: "Opus 5.5", now: now) == nil)
}

@Test func headlineStopsAtTheLastReplyAfterAQuietSpell() throws {
    let requests = [sample(1, end: 1000, duration: 10, output: 900), sample(2, end: 1100, duration: 20, output: 1200)]
    // 近 5 分钟有回复：现在的均速
    let live = try #require(OutputSpeed.latest(requests, now: 1200))
    #expect(live.at == 1200)
    #expect(live.rate.tokensPerSecond == 70)
    // 安静了 10 分钟：停在最后一次回复，和均速线的右端是同一个数
    let quiet = try #require(OutputSpeed.latest(requests, now: 1700))
    #expect(quiet.at == 1100)
    let trend = OutputSpeed.trend(requests, from: 0, to: 1700)
    #expect(trend.last?.t == quiet.at)
    #expect(trend.last?.rate == quiet.rate.tokensPerSecond)
    // 超过 1 小时没有回复
    #expect(OutputSpeed.latest(requests, now: 1100 + OutputSpeed.span) == nil)
    #expect(OutputSpeed.latest([], now: 0) == nil)
}

// MARK: - 并发

@Test func parallelRequestsAreCountedByMinute() throws {
    let top = 1_200_000.0 // 整分
    let now = top + 30
    let log = SpeedLog(
        requests: [
            sample(1, end: top - 110, duration: 30, output: 900), // 跨过两分钟
            sample(2, end: top - 20, duration: 20, output: 1000),
            sample(3, end: top - 10, duration: 20, output: 2000, model: "Haiku 5.5"), // 和上一个重叠 10 秒
            sample(4, end: top - 5, duration: 5, output: 300), // 上一个写完的那一刻才发出，不算同时
        ],
        pending: [
            PendingRequest(id: "a", model: "Opus 5.6", start: top + 5),
            PendingRequest(id: "b", model: nil, start: top + 10),
        ],
        unanswered: [RequestSpan(start: top + 1, end: top + 20)]
    )
    let load = log.concurrency(now: now)
    #expect(load.minutes.count == 60)
    #expect(load.minutes.first?.start == top - 59 * 60)
    let last = Array(load.minutes.suffix(4))
    #expect(last.map(\.start) == [top - 180, top - 120, top - 60, top])
    // 这一分钟：两个在等，加上中途出错的那个，最多同时 3 个
    #expect(last.map(\.peak) == [1, 1, 2, 3])
    #expect(last.map(\.replies) == [0, 1, 3, 0])
    #expect(last.map(\.output) == [0, 900, 3300, 0])
    #expect(load.recent == 3)
    #expect(load.peak?.start == top)
    #expect(log.generating(now: now).map(\.id) == ["a", "b"])
}

@Test func parallelismKeepsRunningRequestsAndDropsStaleOnes() throws {
    let now = 1_200_000.0 // 正好整分：新的一格刚开始，还在等的也要算进去
    let limit = OutputSpeed.pendingLimit
    let log = SpeedLog(requests: [], pending: [
        PendingRequest(id: "stale", model: "Opus 5.6", start: now - limit - 120),
        PendingRequest(id: "live", model: "Opus 5.6", start: now - 90),
    ])
    let load = log.concurrency(now: now)
    #expect(load.minutes.last?.start == now)
    #expect(load.minutes.last?.peak == 1)
    #expect(load.recent == 1)
    // 超时的那个只算到不再当作生成中为止，之前那一段还留在图上
    #expect(log.generating(now: now).map(\.id) == ["live"])
    #expect(load.minutes[58].peak == 1)
    #expect(load.minutes[50].peak == 1)
    #expect(load.minutes.filter { $0.peak > 0 }.count == 18)
    let quiet = SpeedLog.empty.concurrency(now: now)
    #expect(quiet.recent == 0)
    #expect(quiet.peak == nil)
}
