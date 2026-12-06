import Foundation

/// 執行外部程式（upscayl-bin、使用者的腳本…）：逐行回報輸出、可以取消，失敗時帶著最後幾行輸出。
enum ChildProcess {
    enum Failure: LocalizedError {
        /// 程式結束碼不是 0（或被訊號中止）
        case exited(status: Int32, log: String)

        var errorDescription: String? {
            switch self {
            case .exited(let status, let log):
                "程式結束碼 \(status)" + (log.isEmpty ? "" : "\n\n\(log)")
            }
        }
    }

    /// 執行並等它結束，回傳最後幾行輸出。`onLine` 在背景執行緒被呼叫。
    /// 取消時終止程式並丟出 CancellationError。
    @discardableResult
    static func run(
        _ executable: URL,
        arguments: [String],
        environment: [String: String] = [:],
        currentDirectory: URL? = nil,
        onLine: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws -> String {
        let box = ProcessBox()
        let process = box.process
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectory
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let log = OutputLog()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            // 進度常用 \r 覆寫同一行，所以 \r 和 \n 都當分隔
            for line in String(decoding: data, as: UTF8.self).split(whereSeparator: { $0 == "\r" || $0 == "\n" }) {
                onLine(String(line))
                log.append(String(line))
            }
        }

        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    process.terminationHandler = { finished in
                        pipe.fileHandleForReading.readabilityHandler = nil
                        if finished.terminationReason == .exit, finished.terminationStatus == 0 {
                            continuation.resume()
                        } else {
                            continuation.resume(throwing: Failure.exited(status: finished.terminationStatus, log: log.tail))
                        }
                    }
                    do {
                        try box.start()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            } onCancel: {
                box.terminate()
            }
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
        try Task.checkCancellation()
        return log.tail
    }
}

/// Process 不是 Sendable；包起來讓取消的回呼能安全地終止它，也避開「還沒啟動就被取消」的情況
private final class ProcessBox: @unchecked Sendable {
    let process = Process()
    private let lock = NSLock()
    private var cancelled = false

    func start() throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw CancellationError() }
        try process.run()
    }

    func terminate() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if process.isRunning { process.terminate() }
    }
}

/// 留最後幾行輸出，失敗時放進錯誤訊息
private final class OutputLog: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        lines.append(line)
        if lines.count > 12 { lines.removeFirst(lines.count - 12) }
        lock.unlock()
    }

    var tail: String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}
