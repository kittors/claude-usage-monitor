import Foundation
import Testing
@testable import ClaudeUsageMonitor
@testable import UsageCore

/// 监听报上来的文件，索引要认得出是哪个，才不用走一遍整个目录。
/// 上一层目录是符号链接时（例如 `~/.claude` 放在同步盘里），系统报的是真实路径，和扫描时记下的写法不同
@MainActor
@Test func theIndexKnowsTheFilesTheWatcherReports() async throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("cum-\(UUID().uuidString)")
    let real = base.appendingPathComponent("real"), link = base.appendingPathComponent("link")
    try fm.createDirectory(at: real.appendingPathComponent("p"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: link, withDestinationURL: real)
    defer { try? fm.removeItem(at: base) }
    try "{}\n".write(to: real.appendingPathComponent("p/a.jsonl"), atomically: true, encoding: .utf8)

    for root in [real.appendingPathComponent("p"), link.appendingPathComponent("p")] {
        let index = UsageIndex(sourceSignature: "test")
        index.scan(roots: [root])
        #expect(index.fileCount == 1)
        var reported: Set<String> = []
        let watcher = SessionWatcher(paths: [root.path]) { reported.formUnion($0 ?? []) }
        watcher.start()
        defer { watcher.stop() }
        // 监听刚建好时可能还没生效，隔一会儿写一次，直到报上来
        for _ in 0..<40 where reported.isEmpty {
            let handle = try FileHandle(forWritingTo: real.appendingPathComponent("p/a.jsonl"))
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("{}\n".utf8))
            try handle.close()
            try await Task.sleep(for: .milliseconds(250))
        }
        #expect(reported.count == 1)
        #expect(!index.scan(roots: [root], changed: reported).walked, "\(root.path)：\(reported)")
    }
}
