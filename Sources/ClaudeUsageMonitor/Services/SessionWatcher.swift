import CoreServices
import Foundation

/// 基于 FSEvents 监听会话目录的变更（递归、合并事件），只关心 `.jsonl` 文件，并告诉外面是哪几个变了。
final class SessionWatcher {
    private var stream: FSEventStreamRef?
    private let paths: [String]
    /// 参数是变过的文件（系统给的真实路径）；系统说有事件丢了、说不清是哪些时为 nil
    private let onChange: (Set<String>?) -> Void

    /// 有事件被合并或丢掉，或者目录本身换了：这时不能只看报上来的那几个
    private static let vague = UInt32(
        kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
            | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged
    )

    init(paths: [String], onChange: @escaping (Set<String>?) -> Void) {
        self.paths = paths
        self.onChange = onChange
    }

    deinit { stop() }

    func start() {
        guard stream == nil, !paths.isEmpty else { return }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            let watcher = Unmanaged<SessionWatcher>.fromOpaque(info).takeUnretainedValue()
            let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            if paths.isEmpty || (0..<count).contains(where: { eventFlags[$0] & SessionWatcher.vague != 0 }) {
                watcher.onChange(nil)
                return
            }
            let changed = paths.filter { $0.hasSuffix(".jsonl") }
            if !changed.isEmpty { watcher.onChange(Set(changed)) }
        }
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context, paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags
        ) else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
