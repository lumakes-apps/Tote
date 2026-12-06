import Foundation

/// 盯著一個檔案，內容被改過就通知。
///
/// 很多 App（Shottr、預覽程式）存檔是「先寫到暫存檔，再換掉原檔」，原本盯著的那個檔案
/// 會被刪掉或改名；遇到這種情況就重新打開同一個路徑繼續盯。
enum FileWatcher {
    static func changes(of url: URL) -> AsyncStream<Void> {
        AsyncStream { continuation in
            let watcher = Watcher(path: url.resolvingSymlinksInPath().path) { continuation.yield() }
            watcher.start()
            continuation.onTermination = { _ in watcher.stop() }
        }
    }

    private final class Watcher: @unchecked Sendable {
        private let path: String
        private let onChange: @Sendable () -> Void
        private let queue = DispatchQueue(label: "com.lumakes.tote.file-watcher")
        // 只在 queue 上讀寫
        private var source: DispatchSourceFileSystemObject?
        private var stopped = false

        init(path: String, onChange: @escaping @Sendable () -> Void) {
            self.path = path
            self.onChange = onChange
        }

        func start() {
            queue.async { self.open(retries: 0, notify: false) }
        }

        func stop() {
            queue.async {
                self.stopped = true
                self.source?.cancel()
                self.source = nil
            }
        }

        /// notify：重新打開成功後通知一次（原檔被換掉的情況）
        private func open(retries: Int, notify: Bool) {
            guard !stopped else { return }
            let fd = Darwin.open(path, O_EVTONLY)
            guard fd >= 0 else {
                // 換檔的瞬間原路徑可能還沒有新檔案，稍等再試（最多約 5 秒）
                if retries < 25 {
                    queue.asyncAfter(deadline: .now() + 0.2) { self.open(retries: retries + 1, notify: notify) }
                }
                return
            }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .attrib], queue: queue
            )
            source.setEventHandler { [unowned self, unowned source] in
                let event = source.data
                if event.contains(.delete) || event.contains(.rename) {
                    // 原檔被換掉了：改盯同一個路徑上的新檔案
                    source.cancel()
                    self.source = nil
                    queue.asyncAfter(deadline: .now() + 0.1) { self.open(retries: 0, notify: true) }
                } else {
                    onChange()
                }
            }
            source.setCancelHandler { close(fd) }
            self.source = source
            source.resume()
            if notify { onChange() }
        }
    }
}
