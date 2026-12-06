import AppKit

/// 從拖曳剪貼簿讀出可以放進暫存框的東西，並把它們變成本機檔案。
///
/// 優先順序：真實檔案 → 檔案承諾（瀏覽器拖圖片常用）→ 圖片資料 → 網址。
/// 前一種失敗才試下一種，所以剪貼簿內容要在放下的當下先讀出來保存。
@MainActor
struct DropPayload {
    static let acceptedTypes: Set<NSPasteboard.PasteboardType> = {
        var types: Set<NSPasteboard.PasteboardType> = [.fileURL, .URL, .png, .tiff]
        types.formUnion(NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) })
        types.formUnion(NSImage.imageTypes.map { .init($0) })
        return types
    }()

    /// 搖晃偵測與放下時都用這個判斷：純文字之類的拖曳不算
    static func canAccept(_ pasteboard: NSPasteboard) -> Bool {
        guard let types = pasteboard.types else { return false }
        return !acceptedTypes.isDisjoint(with: types)
    }

    let fileURLs: [URL]
    private let promises: [NSFilePromiseReceiver]
    private let image: (data: Data, type: NSPasteboard.PasteboardType)?
    private let webURL: URL?

    init(_ pasteboard: NSPasteboard) {
        fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard fileURLs.isEmpty else {
            promises = []; image = nil; webURL = nil
            return
        }
        promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        if let data = pasteboard.data(forType: .png) {
            image = (data, .png)
        } else if let data = pasteboard.data(forType: .tiff) {
            image = (data, .tiff)
        } else {
            image = nil
        }
        webURL = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first { !$0.isFileURL }
    }

    var isEmpty: Bool {
        fileURLs.isEmpty && promises.isEmpty && image == nil && webURL == nil
    }

    func resolve() async -> [URL] {
        if !fileURLs.isEmpty { return fileURLs }
        if !promises.isEmpty, let urls = try? await Self.receive(promises), !urls.isEmpty { return urls }
        if let image, let url = try? Inbox.saveImage(image.data, type: image.type) { return [url] }
        if let webURL, let url = try? await Inbox.fetch(webURL) { return [url] }
        return []
    }

    // MARK: 檔案承諾

    private static let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// 請拖曳來源（例如瀏覽器）把檔案寫進 Inbox。最多等 30 秒。
    private static func receive(_ receivers: [NSFilePromiseReceiver]) async throws -> [URL] {
        let folder = try Inbox.newFolder()
        let expected = receivers.reduce(0) { $0 + max($1.fileNames.count, 1) }
        return await withCheckedContinuation { continuation in
            let collector = PromiseCollector(expected: expected, continuation: continuation)
            for receiver in receivers {
                // 回呼在背景佇列執行：一定要標 @Sendable，否則 Swift 6 會把它當成 MainActor 閉包，
                // 在背景執行時觸發隔離檢查直接崩潰
                receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promiseQueue) { @Sendable url, error in
                    collector.add(error == nil ? url : nil)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { collector.finish() }
        }
    }
}

/// 收集檔案承諾的回呼（在背景佇列上），全部到齊或逾時時只回傳一次
private final class PromiseCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: Int
    private var urls: [URL] = []
    private var continuation: CheckedContinuation<[URL], Never>?

    init(expected: Int, continuation: CheckedContinuation<[URL], Never>) {
        self.remaining = expected
        self.continuation = continuation
    }

    func add(_ url: URL?) {
        lock.lock()
        if let url { urls.append(url) }
        remaining -= 1
        let done = remaining <= 0
        lock.unlock()
        if done { finish() }
    }

    func finish() {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let result = urls
        lock.unlock()
        continuation?.resume(returning: result)
    }
}
