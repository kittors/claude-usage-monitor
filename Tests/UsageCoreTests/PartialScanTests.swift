import Foundation
import Testing
@testable import UsageCore

/// 一次回复的一行会话记录
private func reply(_ id: String, output: Int) -> String {
    let usage = #"{"input_tokens":1,"output_tokens":\#(output),"cache_creation_input_tokens":0,"cache_read_input_tokens":0}"#
    let message = #"{"id":"\#(id)","model":"claude-opus-5-6","role":"assistant","usage":\#(usage)}"#
    return #"{"type":"assistant","timestamp":"2026-09-28T14:00:00Z","sessionId":"s","requestId":"r-\#(id)","message":\#(message)}"# + "\n"
}

private func append(_ text: String, to url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(text.utf8))
    try handle.close()
}

/// 一个临时会话目录，里面有 a、b 两个会话，已经扫描过一次
private func scanned() throws -> (dir: URL, a: URL, b: URL, index: UsageIndex) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cum-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("p"), withIntermediateDirectories: true)
    let a = dir.appendingPathComponent("p/a.jsonl"), b = dir.appendingPathComponent("p/b.jsonl")
    try reply("a1", output: 10).write(to: a, atomically: true, encoding: .utf8)
    try reply("b1", output: 20).write(to: b, atomically: true, encoding: .utf8)
    let index = UsageIndex(sourceSignature: "test")
    index.scan(roots: [dir])
    return (dir, a, b, index)
}

/// 这个会话文件的路径，和扫描目录时得到的写法一样（临时目录是符号链接，两种写法不同）
private func path(_ url: URL, in dir: URL) throws -> String {
    let paths = UsageIndex.enumerate(roots: [dir]).map(\.url.path)
    return try #require(paths.first { $0.hasSuffix(url.lastPathComponent) })
}

@Test func onlyTheChangedFileIsRead() throws {
    let (dir, a, b, index) = try scanned()
    defer { try? FileManager.default.removeItem(at: dir) }
    try append(reply("a2", output: 30), to: a)
    try append(reply("b2", output: 40), to: b)

    let stats = index.scan(roots: [dir], changed: [try path(a, in: dir)])
    #expect(!stats.walked)
    #expect(stats.filesParsed == 1)
    #expect(stats.recordsAdded == 1)
    #expect(stats.filesTotal == 2)
    #expect(index.fileCount == 2)
    // 没报上来的那个，下一次走目录时补上
    let walk = index.scan(roots: [dir])
    #expect(walk.walked)
    #expect(walk.recordsAdded == 1)
    #expect(index.records.map(\.output).sorted() == [10, 20, 30, 40])
}

@Test func nothingChangedReadsNothing() throws {
    let (dir, a, _, index) = try scanned()
    defer { try? FileManager.default.removeItem(at: dir) }
    let stats = index.scan(roots: [dir], changed: [try path(a, in: dir)])
    #expect(!stats.walked)
    #expect(stats.filesParsed == 0)
    #expect(!stats.changed)
    #expect(!index.scan(roots: [dir], changed: []).walked)
}

@Test func newAndDeletedFilesFallBackToAWalk() throws {
    let (dir, a, b, index) = try scanned()
    defer { try? FileManager.default.removeItem(at: dir) }
    let known = try path(a, in: dir), gone = try path(b, in: dir)
    // 新会话：监听到的路径还没扫描过
    let fresh = dir.appendingPathComponent("p/c.jsonl")
    try reply("c1", output: 50).write(to: fresh, atomically: true, encoding: .utf8)
    let added = index.scan(roots: [dir], changed: [known, fresh.path])
    #expect(added.walked)
    #expect(added.recordsAdded == 1)
    #expect(index.fileCount == 3)
    // 删掉的会话：游标拿掉，花过的钱还在
    try FileManager.default.removeItem(at: b)
    #expect(index.scan(roots: [dir], changed: [gone]).walked)
    #expect(index.fileCount == 2)
    #expect(index.records.count == 3)
}

@Test func theFirstScanAlwaysWalks() throws {
    let (dir, a, _, index) = try scanned()
    defer { try? FileManager.default.removeItem(at: dir) }
    let known = try path(a, in: dir)
    let cache = dir.appendingPathComponent("index.bin")
    try index.write(to: cache)
    let loaded = try UsageIndex.read(from: cache)
    #expect(loaded.scan(roots: [dir], changed: [known]).walked)
    #expect(!loaded.scan(roots: [dir], changed: [known]).walked)
}
